begin;

-- Keep the original cash movement and append exactly one linked reversal when
-- a payment or expense first transitions to its soft-deleted state.
alter table public.cash_transactions
  drop constraint cash_transactions_source_type_check;
alter table public.cash_transactions
  add constraint cash_transactions_source_type_check
  check (source_type in (
    'sale','purchase','payment','expense','adjustment','sale_return',
    'purchase_return','payment_reversal','expense_reversal'
  ));

alter table public.cash_transactions add column reversal_of_id bigint;
alter table public.cash_transactions
  add constraint cash_transactions_id_scope_account_key
  unique(id,store_id,branch_id,account_id);
alter table public.cash_transactions
  add constraint cash_transactions_reversal_same_account_fk
  foreign key(reversal_of_id,store_id,branch_id,account_id)
  references public.cash_transactions(id,store_id,branch_id,account_id)
  on delete restrict;
alter table public.cash_transactions
  add constraint cash_transactions_reversal_not_self
  check(reversal_of_id is null or reversal_of_id<>id);
create unique index cash_transactions_one_reversal_idx
  on public.cash_transactions(reversal_of_id) where reversal_of_id is not null;
create unique index cash_transactions_one_payment_or_expense_source_idx
  on public.cash_transactions(store_id,branch_id,source_type,source_id)
  where source_type in ('payment','expense');

create or replace function public._apply_cash_entry(
  p_store_id uuid,p_branch_id uuid,p_source_type text,p_source_id text,
  p_operation_id text,p_direction smallint,p_amount bigint,p_notes text,p_actor_id uuid
)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_account_id uuid; v_balance bigint;
begin
  if p_source_type is null
     or p_source_type not in (
       'sale','purchase','payment','expense','adjustment','sale_return',
       'purchase_return','payment_reversal','expense_reversal'
     )
     or p_direction not in (-1,1) or p_amount not between 1 and 1000000000000
     or nullif(pg_catalog.btrim(p_operation_id),'') is null then
    raise exception 'Invalid cash ledger entry' using errcode='22023';
  end if;
  select a.id,a.balance into v_account_id,v_balance
    from public.store_cash_accounts a
    where a.store_id=p_store_id and a.branch_id=p_branch_id and a.is_active
    for update;
  if not found then
    raise exception 'Cash account is unavailable for this branch' using errcode='23503';
  end if;
  if exists(select 1 from public.cash_transactions t where t.operation_id=p_operation_id) then
    return;
  end if;
  v_balance:=v_balance+(p_direction::bigint*p_amount);
  if v_balance<0 then
    raise exception 'Insufficient cash balance at this branch' using errcode='22023';
  end if;
  update public.store_cash_accounts set balance=v_balance,updated_at=pg_catalog.now()
    where store_id=p_store_id and branch_id=p_branch_id and id=v_account_id;
  insert into public.cash_transactions(store_id,branch_id,account_id,operation_id,
    source_type,source_id,direction,amount,balance_after,actor_id,notes)
    values(p_store_id,p_branch_id,v_account_id,p_operation_id,p_source_type,p_source_id,
      p_direction,p_amount,v_balance,p_actor_id,nullif(p_notes,''));
end;
$function$;

create or replace function public.reverse_deleted_cash_source()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare
  v_source_type text;
  v_reversal_type text;
  v_original public.cash_transactions%rowtype;
  v_reversal public.cash_transactions%rowtype;
  v_operation_id text;
  v_invoice_paid bigint;
  v_remaining_collected numeric;
  v_refunded numeric;
begin
  -- UPDATE retries and concurrent duplicate tombstones do not create another
  -- reversal: only the first NULL -> non-NULL transition reaches this path.
  if old.deleted_at is not null or new.deleted_at is null then
    return new;
  end if;

  if tg_table_name='payments' then
    v_source_type:='payment';
    v_reversal_type:='payment_reversal';
  elsif tg_table_name='expenses' then
    v_source_type:='expense';
    v_reversal_type:='expense_reversal';
  else
    raise exception 'Unsupported cash reversal source';
  end if;

  -- Do not remove invoice-linked collections after a return has consumed them.
  -- Lock the invoice in the same order used by the return RPCs so concurrent
  -- payment deletions and returns cannot both pass on a stale collected amount.
  if tg_table_name='payments' then
    if new.sale_id is not null then
      select s.paid into v_invoice_paid from public.sales s
        where s.store_id=new.store_id and s.branch_id=new.branch_id and s.id=new.sale_id
        for update;
      if not found then
        raise exception 'Payment sale is missing at this branch' using errcode='23503';
      end if;
      select v_invoice_paid::numeric+coalesce(pg_catalog.sum(p.amount),0)
        into v_remaining_collected
        from public.payments p
        where p.store_id=new.store_id and p.branch_id=new.branch_id and p.sale_id=new.sale_id
          and p.party_type=0 and p.id<>new.id and p.deleted_at is null;
      select coalesce(pg_catalog.sum(r.refund_amount),0) into v_refunded
        from public.sale_returns r
        where r.store_id=new.store_id and r.branch_id=new.branch_id and r.sale_id=new.sale_id;
      if v_refunded>v_remaining_collected then
        raise exception 'Cannot remove a payment already used by a sale return'
          using errcode='22023';
      end if;
    elsif new.purchase_id is not null then
      select p.paid into v_invoice_paid from public.purchases p
        where p.store_id=new.store_id and p.branch_id=new.branch_id and p.id=new.purchase_id
        for update;
      if not found then
        raise exception 'Payment purchase is missing at this branch' using errcode='23503';
      end if;
      select v_invoice_paid::numeric+coalesce(pg_catalog.sum(p.amount),0)
        into v_remaining_collected
        from public.payments p
        where p.store_id=new.store_id and p.branch_id=new.branch_id and p.purchase_id=new.purchase_id
          and p.party_type=1 and p.id<>new.id and p.deleted_at is null;
      select coalesce(pg_catalog.sum(r.refund_amount),0) into v_refunded
        from public.purchase_returns r
        where r.store_id=new.store_id and r.branch_id=new.branch_id and r.purchase_id=new.purchase_id;
      if v_refunded>v_remaining_collected then
        raise exception 'Cannot remove a payment already used by a supplier return'
          using errcode='22023';
      end if;
    end if;
  end if;

  select t.* into v_original
    from public.cash_transactions t
    where t.store_id=new.store_id and t.branch_id=new.branch_id
      and t.source_type=v_source_type and t.source_id=new.id
    for update;
  if not found then
    -- Zero-amount records have no original cash entry to reverse.
    return new;
  end if;

  v_operation_id:='cash-reversal:'||v_original.id::text;
  perform public._apply_cash_entry(
    v_original.store_id,v_original.branch_id,v_reversal_type,v_original.source_id,
    v_operation_id,(-v_original.direction)::smallint,v_original.amount,
    'Reversal of '||v_source_type||' '||v_original.source_id,(select auth.uid())
  );

  select t.* into v_reversal from public.cash_transactions t
    where t.operation_id=v_operation_id for update;
  if not found or v_reversal.store_id is distinct from v_original.store_id
     or v_reversal.branch_id is distinct from v_original.branch_id
     or v_reversal.account_id is distinct from v_original.account_id
     or v_reversal.source_type is distinct from v_reversal_type
     or v_reversal.source_id is distinct from v_original.source_id
     or v_reversal.direction is distinct from (-v_original.direction)::smallint
     or v_reversal.amount is distinct from v_original.amount
     or (v_reversal.reversal_of_id is not null
         and v_reversal.reversal_of_id is distinct from v_original.id) then
    raise exception 'Cash reversal operation ID conflicts with another ledger entry'
      using errcode='23505';
  end if;

  if v_reversal.reversal_of_id is null then
    update public.cash_transactions set reversal_of_id=v_original.id
      where id=v_reversal.id and reversal_of_id is null;
    if not found then
      select t.* into v_reversal from public.cash_transactions t
        where t.id=v_reversal.id for update;
      if v_reversal.reversal_of_id is distinct from v_original.id then
        raise exception 'Cash movement has already been reversed'
          using errcode='23505';
      end if;
    end if;
  end if;

  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(new.store_id,(select auth.uid()),v_source_type||'.reversed',v_source_type,
      new.id,pg_catalog.jsonb_build_object(
        'branch_id',new.branch_id,'original_cash_transaction_id',v_original.id,
        'reversal_cash_transaction_id',v_reversal.id
      ));
  return new;
end;
$function$;

create trigger payments_cash_reversal
  after update of deleted_at on public.payments
  for each row execute function public.reverse_deleted_cash_source();
create trigger expenses_cash_reversal
  after update of deleted_at on public.expenses
  for each row execute function public.reverse_deleted_cash_source();

revoke all on function public.reverse_deleted_cash_source() from public,anon,authenticated;
revoke all on function public._apply_cash_entry(
  uuid,uuid,text,text,text,smallint,bigint,text,uuid
) from public,anon,authenticated;

-- Reuse this scope predicate in checked RPCs and direct table-read policies.
create or replace function public.member_scope_within_actor(
  p_store_id uuid,p_user_id uuid
)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists(
    select 1 from public.store_memberships actor
    join public.store_memberships target on target.store_id=actor.store_id
    where actor.store_id=p_store_id and actor.user_id=(select auth.uid())
      and actor.status='active' and target.user_id=p_user_id
      and (
        public.has_store_permission(p_store_id,'staff.read')
        or public.has_store_permission(p_store_id,'staff.manage')
      )
      and (
        actor.all_branches
        or (
          not target.all_branches
          and not exists(
            select 1 from public.member_branch_access target_branch
            where target_branch.store_id=target.store_id
              and target_branch.user_id=target.user_id
              and not public.has_branch_access(p_store_id,target_branch.branch_id)
          )
        )
      )
  );
$function$;
revoke all on function public.member_scope_within_actor(uuid,uuid) from public,anon,authenticated;
grant execute on function public.member_scope_within_actor(uuid,uuid) to authenticated;

create or replace function public.can_read_store_invitation(
  p_store_id uuid,p_invitation_id uuid
)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists(
    select 1 from public.store_invitations i
    join public.store_memberships actor on actor.store_id=i.store_id
      and actor.user_id=(select auth.uid()) and actor.status='active'
    where i.store_id=p_store_id and i.id=p_invitation_id
      and public.has_store_permission(p_store_id,'staff.read')
      and (
        actor.all_branches
        or (
          not i.all_branches
          and not exists(
            select 1 from public.store_invitation_branches ib
            where ib.store_id=i.store_id and ib.invitation_id=i.id
              and not public.has_branch_access(p_store_id,ib.branch_id)
          )
        )
      )
  );
$function$;
revoke all on function public.can_read_store_invitation(uuid,uuid) from public,anon,authenticated;
grant execute on function public.can_read_store_invitation(uuid,uuid) to authenticated;

drop policy branches_member_read on public.store_branches;
create policy branches_member_read on public.store_branches for select to authenticated
  using(public.is_store_member(store_id)
    and public.has_store_permission(store_id,'branches.read')
    and public.has_branch_access(store_id,id));
drop policy memberships_scoped_read on public.store_memberships;
create policy memberships_scoped_read on public.store_memberships for select to authenticated
  using(user_id=(select auth.uid())
    or (public.has_store_permission(store_id,'staff.read')
      and public.member_scope_within_actor(store_id,user_id)));
drop policy branch_access_scoped_read on public.member_branch_access;
create policy branch_access_scoped_read on public.member_branch_access for select to authenticated
  using(user_id=(select auth.uid())
    or (public.has_store_permission(store_id,'staff.read')
      and public.member_scope_within_actor(store_id,user_id)));
drop policy member_overrides_scoped_read on public.member_permission_overrides;
create policy member_overrides_scoped_read on public.member_permission_overrides for select to authenticated
  using(user_id=(select auth.uid())
    or (public.has_store_permission(store_id,'staff.read')
      and public.member_scope_within_actor(store_id,user_id)));
drop policy invitations_staff_read on public.store_invitations;
create policy invitations_staff_read on public.store_invitations for select to authenticated
  using(public.can_read_store_invitation(store_id,id));
drop policy invitation_branches_staff_read on public.store_invitation_branches;
create policy invitation_branches_staff_read on public.store_invitation_branches for select to authenticated
  using(public.can_read_store_invitation(store_id,invitation_id)
    and public.has_branch_access(store_id,branch_id));
-- Audit rows currently have no branch key, so only full-store members may read
-- the store-wide log. A branch-scoped audit permission must not reveal other
-- branches' staff, invitation, cash, or return activity.
drop policy store_audit_read on public.store_audit_log;
create policy store_audit_read on public.store_audit_log for select to authenticated
  using(public.has_store_permission(store_id,'audit.read')
    and exists(
      select 1 from public.store_memberships m
      where m.store_id=store_audit_log.store_id and m.user_id=(select auth.uid())
        and m.status='active' and m.all_branches
    ));

-- A member can manage only targets whose complete effective permission set and
-- branch assignment fit inside the acting member's current scope.
create or replace function public._can_manage_member(p_store_id uuid,p_user_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists(
    select 1
    from public.store_memberships target
    join public.store_memberships actor
      on actor.store_id=target.store_id and actor.user_id=(select auth.uid())
    where target.store_id=p_store_id and target.user_id=p_user_id
      and target.status='active' and target.role<>'owner'
      and actor.status='active'
      and public._can_delegate_role(p_store_id,target.role)
      and not exists(
        select 1 from public.member_permission_overrides o
        where o.store_id=target.store_id and o.user_id=target.user_id and o.allowed
          and not public.has_store_permission(p_store_id,o.permission_key)
      )
      and public.member_scope_within_actor(p_store_id,target.user_id)
  );
$function$;
revoke all on function public._can_manage_member(uuid,uuid) from public,anon,authenticated;

-- Creating a branch changes store-wide structure, so a branch-scoped manager
-- cannot use it to create a branch outside their assigned scope.
create or replace function public.create_store_branch(p_store_id uuid,p_name text)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare v_branch_id uuid; v_name text;
begin
  perform public.assert_store_access(p_store_id,null,'branches.manage');
  if not exists(select 1 from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=(select auth.uid())
      and m.status='active' and m.all_branches) then
    raise exception 'Store-wide branch scope is required to create branches'
      using errcode='42501';
  end if;
  v_name:=nullif(pg_catalog.btrim(p_name),'');
  if v_name is null or pg_catalog.length(v_name)>120 then
    raise exception 'Branch name must contain 1 to 120 characters' using errcode='22023';
  end if;
  insert into public.store_branches(store_id,name) values(p_store_id,v_name)
    returning id into v_branch_id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(p_store_id,(select auth.uid()),'branch.created','branch',v_branch_id::text);
  return v_branch_id;
end;
$function$;

create or replace function public.archive_store_branch(p_store_id uuid,p_branch_id uuid)
returns void language plpgsql security definer set search_path = ''
as $function$
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'branches.manage');
  perform 1 from public.stores s where s.id=p_store_id for update;
  if not found then raise exception 'Store not found' using errcode='P0002'; end if;
  perform 1 from public.store_branches b
    where b.store_id=p_store_id and b.id=p_branch_id and b.is_active for update;
  if not found then raise exception 'Branch not found' using errcode='P0002'; end if;
  if (select count(*) from public.store_branches b
      where b.store_id=p_store_id and b.is_active)<=1 then
    raise exception 'A store must keep at least one active branch' using errcode='22023';
  end if;
  update public.store_branches set is_active=false
    where store_id=p_store_id and id=p_branch_id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(p_store_id,(select auth.uid()),'branch.archived','branch',p_branch_id::text);
end;
$function$;

-- The directory exposes only members fully contained by a scoped manager's
-- branches and includes the branch IDs consumed by the Flutter editor.
drop function public.staff_list_members(uuid);
create function public.staff_list_members(p_store_id uuid)
returns table(
  user_id uuid,email text,role text,status text,all_branches boolean,
  created_at timestamptz,branch_ids uuid[]
)
language plpgsql stable security definer set search_path = ''
as $function$
declare v_actor_all boolean;
begin
  perform public.assert_store_access(p_store_id,null,'staff.read');
  select m.all_branches into v_actor_all from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=(select auth.uid()) and m.status='active';
  return query
    select m.user_id,pg_catalog.lower(u.email)::text,m.role,m.status,
      m.all_branches,m.created_at,
      array(select a.branch_id from public.member_branch_access a
        where a.store_id=m.store_id and a.user_id=m.user_id order by a.branch_id)
    from public.store_memberships m
    join auth.users u on u.id=m.user_id
    where m.store_id=p_store_id
      and (
        coalesce(v_actor_all,false)
        or m.user_id=(select auth.uid())
        or (
          not m.all_branches
          and not exists(
            select 1 from public.member_branch_access a
            where a.store_id=m.store_id and a.user_id=m.user_id
              and not public.has_branch_access(p_store_id,a.branch_id)
          )
        )
      )
    order by case when m.role='owner' then 0 else 1 end,m.created_at,m.user_id;
end;
$function$;
revoke all on function public.staff_list_members(uuid) from public,anon,authenticated;
grant execute on function public.staff_list_members(uuid) to authenticated;

-- The legacy column stays readable for compatibility, but only the checked
-- stock movement RPCs may change inventory. Catalog metadata remains writable.
revoke insert,update on public.products from public,anon,authenticated;
grant insert (
  id,name,barcode,sku,unit,category_id,unit_cost,sale_price,reorder_level,
  is_active,store_id
) on public.products to authenticated;
grant update (
  name,barcode,sku,unit,category_id,unit_cost,sale_price,reorder_level,is_active
) on public.products to authenticated;

commit;

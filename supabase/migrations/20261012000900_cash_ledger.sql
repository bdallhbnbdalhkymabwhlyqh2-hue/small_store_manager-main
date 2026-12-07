begin;

create table public.store_cash_accounts (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  store_id uuid not null,
  branch_id uuid not null,
  name text not null default 'الصندوق الرئيسي',
  balance bigint not null default 0 check(balance>=0),
  is_active boolean not null default true,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  unique(store_id,branch_id),
  unique(store_id,branch_id,id),
  foreign key(store_id,branch_id)
    references public.store_branches(store_id,id) on delete restrict
);

create table public.cash_transactions (
  id bigint generated always as identity primary key,
  store_id uuid not null,
  branch_id uuid not null,
  account_id uuid not null,
  operation_id text not null unique,
  source_type text not null check(source_type in ('sale','purchase','payment','expense','adjustment')),
  source_id text not null,
  direction smallint not null check(direction in (-1,1)),
  amount bigint not null check(amount>0),
  balance_after bigint not null check(balance_after>=0),
  actor_id uuid references auth.users(id) on delete set null,
  notes text,
  created_at timestamptz not null default pg_catalog.now(),
  foreign key(store_id,branch_id,account_id)
    references public.store_cash_accounts(store_id,branch_id,id) on delete restrict
);
create index cash_transactions_branch_recent_idx
  on public.cash_transactions(store_id,branch_id,created_at desc,id desc);

insert into public.store_cash_accounts(store_id,branch_id)
  select b.store_id,b.id from public.store_branches b
  on conflict(store_id,branch_id) do nothing;

create or replace function public.create_branch_cash_account()
returns trigger language plpgsql security definer set search_path = ''
as $function$
begin
  insert into public.store_cash_accounts(store_id,branch_id)
    values(new.store_id,new.id) on conflict(store_id,branch_id) do nothing;
  return new;
end;
$function$;
create trigger branch_cash_account_create after insert on public.store_branches
  for each row execute function public.create_branch_cash_account();

create or replace function public._apply_cash_entry(
  p_store_id uuid,p_branch_id uuid,p_source_type text,p_source_id text,
  p_operation_id text,p_direction smallint,p_amount bigint,p_notes text,p_actor_id uuid
)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_account_id uuid; v_balance bigint;
begin
  if p_source_type not in ('sale','purchase','payment','expense','adjustment','sale_return')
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

create or replace function public.record_business_cash_flow()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare v_type text; v_amount bigint; v_direction smallint; v_id text; v_notes text;
begin
  if tg_table_name='sales' then
    if new.status<>1 then return new; end if;
    v_type:='sale'; v_amount:=new.paid; v_direction:=1; v_id:=new.id;
  elsif tg_table_name='purchases' then
    if new.status<>1 then return new; end if;
    v_type:='purchase'; v_amount:=new.paid; v_direction:=-1; v_id:=new.id;
  elsif tg_table_name='payments' then
    if new.deleted_at is not null then return new; end if;
    v_type:='payment'; v_amount:=new.amount;
    v_direction:=case when new.party_type=0 then 1 else -1 end; v_id:=new.id;
  elsif tg_table_name='expenses' then
    if new.deleted_at is not null then return new; end if;
    v_type:='expense'; v_amount:=new.amount; v_direction:=-1; v_id:=new.id;
    v_notes:=new.description;
  else
    raise exception 'Unsupported cash flow source';
  end if;
  if coalesce(v_amount,0)<=0 then return new; end if;
  perform public._apply_cash_entry(new.store_id,new.branch_id,v_type,v_id,
    v_type||':'||new.store_id::text||':'||new.branch_id::text||':'||v_id,
    v_direction,v_amount,v_notes,(select auth.uid()));
  return new;
end;
$function$;

create trigger sales_cash_ledger after insert on public.sales
  for each row execute function public.record_business_cash_flow();
create trigger purchases_cash_ledger after insert on public.purchases
  for each row execute function public.record_business_cash_flow();
create trigger payments_cash_ledger after insert on public.payments
  for each row execute function public.record_business_cash_flow();
create trigger expenses_cash_ledger after insert on public.expenses
  for each row execute function public.record_business_cash_flow();

alter table public.store_cash_accounts enable row level security;
alter table public.cash_transactions enable row level security;
revoke all on public.store_cash_accounts,public.cash_transactions from public,anon,authenticated;
grant select on public.store_cash_accounts,public.cash_transactions to authenticated;
create policy cash_accounts_read on public.store_cash_accounts for select to authenticated
  using(public.has_store_permission(store_id,'cash.manage')
    and public.has_branch_access(store_id,branch_id));
create policy cash_transactions_read on public.cash_transactions for select to authenticated
  using(public.has_store_permission(store_id,'cash.manage')
    and public.has_branch_access(store_id,branch_id));

create or replace function public.tenant_cash_adjustment(
  p_store_id uuid,p_branch_id uuid,p_operation_id text,p_amount_change bigint,p_notes text default null
)
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare v_hash text; v_old_hash text; v_old_store uuid; v_old_branch uuid;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'cash.manage');
  if nullif(pg_catalog.btrim(p_operation_id),'') is null or p_amount_change=0
     or p_amount_change not between -1000000000000 and 1000000000000 then
    raise exception 'Invalid cash adjustment' using errcode='22023';
  end if;
  v_hash:=pg_catalog.md5(pg_catalog.jsonb_build_object('store',p_store_id,'branch',p_branch_id,
    'amount_change',p_amount_change,'notes',p_notes)::text);
  perform pg_catalog.set_config('app.current_store_id',p_store_id::text,true);
  perform pg_catalog.set_config('app.current_branch_id',p_branch_id::text,true);
  insert into public.sync_operation_receipts(operation_id,payload_hash,store_id,branch_id)
    values(p_operation_id,v_hash,p_store_id,p_branch_id) on conflict(operation_id) do nothing;
  if not found then
    select r.payload_hash,r.store_id,r.branch_id into v_old_hash,v_old_store,v_old_branch
      from public.sync_operation_receipts r where r.operation_id=p_operation_id;
    if v_old_store is distinct from p_store_id or v_old_branch is distinct from p_branch_id
       or v_old_hash is distinct from v_hash then
      raise exception 'Operation ID reused with different cash data or tenant' using errcode='22023';
    end if;
    return true;
  end if;
  perform public._apply_cash_entry(p_store_id,p_branch_id,'adjustment',p_operation_id,p_operation_id,
    (case when p_amount_change>0 then 1 else -1 end)::smallint,pg_catalog.abs(p_amount_change),
    p_notes,(select auth.uid()));
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'cash.adjusted','cash_transaction',p_operation_id,
      pg_catalog.jsonb_build_object('branch_id',p_branch_id,'amount_change',p_amount_change));
  return true;
end;
$function$;

revoke all on function public.create_branch_cash_account(),public.record_business_cash_flow(),
  public._apply_cash_entry(uuid,uuid,text,text,text,smallint,bigint,text,uuid) from public,anon,authenticated;
revoke all on function public.tenant_cash_adjustment(uuid,uuid,text,bigint,text) from public,anon;
grant execute on function public.tenant_cash_adjustment(uuid,uuid,text,bigint,text) to authenticated;

commit;

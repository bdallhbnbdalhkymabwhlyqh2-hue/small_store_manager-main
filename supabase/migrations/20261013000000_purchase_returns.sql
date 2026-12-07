begin;

alter table public.purchase_items
  add constraint purchase_items_store_branch_id_key unique(store_id,branch_id,id);
alter table public.purchase_items
  add constraint purchase_items_store_branch_purchase_item_product_key
  unique(store_id,branch_id,purchase_id,id,product_id);

alter table public.stock_movements drop constraint stock_movements_source_type_check;
alter table public.stock_movements add constraint stock_movements_source_type_check
  check(source_type in ('adjustment','sale','purchase','return','transfer','purchase_return'));

alter table public.cash_transactions drop constraint cash_transactions_source_type_check;
alter table public.cash_transactions add constraint cash_transactions_source_type_check
  check(source_type in ('sale','purchase','payment','expense','adjustment','sale_return','purchase_return'));

create or replace function public._apply_cash_entry(
  p_store_id uuid,p_branch_id uuid,p_source_type text,p_source_id text,
  p_operation_id text,p_direction smallint,p_amount bigint,p_notes text,p_actor_id uuid
)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_account_id uuid; v_balance bigint;
begin
  if p_source_type is null
     or p_source_type not in ('sale','purchase','payment','expense','adjustment','sale_return','purchase_return')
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

insert into public.permission_catalog(permission_key,domain,action,description)
values('purchases.return','purchases','return','Accept supplier returns and record refunds')
on conflict(permission_key) do nothing;
insert into public.role_permissions(role,permission_key) values
  ('admin','purchases.return'),('manager','purchases.return'),('accountant','purchases.return')
on conflict do nothing;

create table public.purchase_returns (
  id text primary key,
  store_id uuid not null,
  branch_id uuid not null,
  purchase_id text not null,
  refund_amount bigint not null default 0 check(refund_amount>=0),
  notes text,
  sync_hash text not null check(sync_hash ~ '^[0-9a-f]{32}$'),
  actor_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default pg_catalog.now(),
  unique(store_id,branch_id,id),
  unique(store_id,branch_id,id,purchase_id),
  foreign key(store_id,branch_id,purchase_id)
    references public.purchases(store_id,branch_id,id) on delete restrict
);
create index purchase_returns_purchase_history_idx
  on public.purchase_returns(store_id,branch_id,purchase_id,created_at desc);

create table public.purchase_return_items (
  id bigint generated always as identity primary key,
  store_id uuid not null,
  branch_id uuid not null,
  purchase_return_id text not null,
  purchase_id text not null,
  purchase_item_id bigint not null,
  product_id text not null,
  product_name text not null,
  quantity integer not null check(quantity between 1 and 100000000),
  refund_amount bigint not null check(refund_amount>=0),
  created_at timestamptz not null default pg_catalog.now(),
  foreign key(store_id,branch_id,purchase_return_id,purchase_id)
    references public.purchase_returns(store_id,branch_id,id,purchase_id) on delete restrict,
  foreign key(store_id,branch_id,purchase_id,purchase_item_id,product_id)
    references public.purchase_items(store_id,branch_id,purchase_id,id,product_id) on delete restrict,
  foreign key(store_id,product_id)
    references public.products(store_id,id) on delete restrict
);
create index purchase_return_items_source_idx
  on public.purchase_return_items(store_id,branch_id,purchase_item_id);

alter table public.purchase_returns enable row level security;
alter table public.purchase_return_items enable row level security;
revoke all on public.purchase_returns,public.purchase_return_items from public,anon,authenticated;
grant select on public.purchase_returns,public.purchase_return_items to authenticated;
create policy purchase_returns_branch_read on public.purchase_returns for select to authenticated
  using(public.has_store_permission(store_id,'purchases.read')
    and public.has_branch_access(store_id,branch_id));
create policy purchase_return_items_branch_read on public.purchase_return_items for select to authenticated
  using(public.has_store_permission(store_id,'purchases.read')
    and public.has_branch_access(store_id,branch_id));

create or replace function public.tenant_sync_purchase_return(
  p_store_id uuid,p_branch_id uuid,p_purchase_return jsonb
)
returns text language plpgsql security definer set search_path = ''
as $function$
declare
  v_id text; v_purchase_id text; v_notes text; v_hash text; v_existing_hash text;
  v_purchase public.purchases%rowtype; v_item jsonb; v_purchase_item_id bigint;
  v_quantity integer; v_original_qty integer; v_prior_qty bigint;
  v_product_id text; v_product_name text; v_unit_cost bigint;
  v_line_discount bigint; v_line_pct boolean; v_line_subtotal numeric;
  v_line_net numeric; v_invoice_subtotal numeric; v_invoice_discount numeric;
  v_discount_floor_total numeric; v_last_item_id bigint; v_discount_for_line numeric;
  v_line_after_invoice numeric; v_refund numeric; v_total_refund numeric:=0;
  v_collected numeric; v_refunded numeric; v_inserted text; v_created timestamptz;
  v_line integer:=0;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'purchases.return');
  if p_purchase_return is null or pg_catalog.jsonb_typeof(p_purchase_return) is distinct from 'object'
     or pg_catalog.jsonb_typeof(p_purchase_return->'items') is distinct from 'array'
     or pg_catalog.jsonb_array_length(p_purchase_return->'items')=0 then
    raise exception 'A purchase return ID and at least one line are required' using errcode='22023';
  end if;
  v_id:=nullif(pg_catalog.btrim(p_purchase_return->>'id'),'');
  v_purchase_id:=nullif(pg_catalog.btrim(p_purchase_return->>'purchaseId'),'');
  v_notes:=nullif(pg_catalog.btrim(p_purchase_return->>'notes'),'');
  v_created:=coalesce(nullif(p_purchase_return->>'createdAt','')::timestamptz,pg_catalog.now());
  if v_id is null or v_purchase_id is null then
    raise exception 'Return and purchase IDs are required' using errcode='22023';
  end if;
  select p.* into v_purchase from public.purchases p
    where p.store_id=p_store_id and p.branch_id=p_branch_id and p.id=v_purchase_id
    for update;
  if not found or v_purchase.status<>1 then
    raise exception 'Only a received purchase at this branch can be returned' using errcode='22023';
  end if;
  v_hash:=pg_catalog.md5(pg_catalog.jsonb_build_object('store',p_store_id,'branch',p_branch_id,
    'payload',p_purchase_return)::text);
  insert into public.purchase_returns(id,store_id,branch_id,purchase_id,notes,sync_hash,actor_id,created_at)
    values(v_id,p_store_id,p_branch_id,v_purchase_id,v_notes,v_hash,(select auth.uid()),v_created)
    on conflict(id) do nothing returning id into v_inserted;
  if v_inserted is null then
    select r.sync_hash into v_existing_hash from public.purchase_returns r where r.id=v_id
      and r.store_id=p_store_id and r.branch_id=p_branch_id for update;
    if v_existing_hash is distinct from v_hash then
      raise exception 'Return ID reused with different data or tenant' using errcode='22023';
    end if;
    return v_id;
  end if;

  select coalesce(pg_catalog.sum(x.net_value),0),
      coalesce(pg_catalog.sum(x.floor_allocation),0),
      coalesce(pg_catalog.max(x.id) filter(where x.net_value>0),0)
    into v_invoice_subtotal,v_discount_floor_total,v_last_item_id
    from (
      with line_values as (
        select pi.id,
          (pi.unit_cost::numeric*pi.quantity)-least(
            pi.unit_cost::numeric*pi.quantity,
            case when pi.discount_is_percentage
              then pg_catalog.round(pi.unit_cost::numeric*pi.quantity*pi.discount/100)
              else pi.discount::numeric end
          ) as net_value
        from public.purchase_items pi
        where pi.store_id=p_store_id and pi.branch_id=p_branch_id and pi.purchase_id=v_purchase_id
      ), totals as (
        select lv.id,lv.net_value,pg_catalog.sum(lv.net_value) over() as invoice_subtotal
        from line_values lv
      )
      select t.id,t.net_value,
        case when t.invoice_subtotal<=0 then 0::numeric else pg_catalog.floor(
          (case when v_purchase.discount_is_percentage
            then least(t.invoice_subtotal,pg_catalog.round(t.invoice_subtotal*v_purchase.discount/100))
            else least(t.invoice_subtotal,v_purchase.discount::numeric) end)
          *t.net_value/t.invoice_subtotal
        ) end as floor_allocation
      from totals t
    ) x;
  if v_invoice_subtotal<=0 then
    v_invoice_discount:=0;
  elsif v_purchase.discount_is_percentage then
    v_invoice_discount:=least(v_invoice_subtotal,pg_catalog.round(v_invoice_subtotal*v_purchase.discount/100));
  else
    v_invoice_discount:=least(v_invoice_subtotal,v_purchase.discount::numeric);
  end if;
  v_collected:=v_purchase.paid::numeric+coalesce((
    select pg_catalog.sum(p.amount) from public.payments p
    where p.store_id=p_store_id and p.branch_id=p_branch_id and p.purchase_id=v_purchase_id
      and p.party_type=1 and p.deleted_at is null
  ),0);
  v_refunded:=coalesce((select pg_catalog.sum(r.refund_amount) from public.purchase_returns r
    where r.store_id=p_store_id and r.branch_id=p_branch_id and r.purchase_id=v_purchase_id),0);

  for v_item in select e.value from pg_catalog.jsonb_array_elements(p_purchase_return->'items') e(value) loop
    v_line:=v_line+1;
    if pg_catalog.jsonb_typeof(v_item)<>'object' then
      raise exception 'Return line must be an object' using errcode='22023';
    end if;
    v_purchase_item_id:=(v_item->>'purchaseItemId')::bigint;
    v_quantity:=(v_item->>'quantity')::integer;
    select pi.quantity,pi.product_id,pi.product_name,pi.unit_cost,pi.discount,pi.discount_is_percentage
      into v_original_qty,v_product_id,v_product_name,v_unit_cost,v_line_discount,v_line_pct
      from public.purchase_items pi
      where pi.store_id=p_store_id and pi.branch_id=p_branch_id and pi.purchase_id=v_purchase_id
        and pi.id=v_purchase_item_id for update;
    if not found or v_quantity not between 1 and 100000000 then
      raise exception 'Return line is invalid or does not belong to this purchase' using errcode='22023';
    end if;
    select coalesce(pg_catalog.sum(ri.quantity),0) into v_prior_qty
      from public.purchase_return_items ri
      where ri.store_id=p_store_id and ri.branch_id=p_branch_id and ri.purchase_item_id=v_purchase_item_id;
    if v_prior_qty+v_quantity>v_original_qty then
      raise exception 'Returned quantity exceeds the purchased quantity' using errcode='22023';
    end if;
    v_line_subtotal:=v_unit_cost::numeric*v_original_qty;
    v_line_net:=v_line_subtotal-least(v_line_subtotal,
      case when v_line_pct then pg_catalog.round(v_line_subtotal*v_line_discount/100)
        else v_line_discount::numeric end);
    if v_invoice_subtotal<=0 then
      v_discount_for_line:=0;
    else
      v_discount_for_line:=pg_catalog.floor(v_invoice_discount*v_line_net/v_invoice_subtotal);
      if v_purchase_item_id=v_last_item_id then
        v_discount_for_line:=v_invoice_discount-(v_discount_floor_total-v_discount_for_line);
      end if;
    end if;
    v_line_after_invoice:=v_line_net-v_discount_for_line;
    v_refund:=pg_catalog.floor(v_line_after_invoice*(v_prior_qty+v_quantity)/v_original_qty)
      -pg_catalog.floor(v_line_after_invoice*v_prior_qty/v_original_qty);
    if v_refund>9223372036854775807 or v_refund<0 then
      raise exception 'Return amount is outside the supported range' using errcode='22003';
    end if;
    v_total_refund:=v_total_refund+v_refund;
    insert into public.purchase_return_items(store_id,branch_id,purchase_return_id,purchase_id,
      purchase_item_id,product_id,product_name,quantity,refund_amount)
      values(p_store_id,p_branch_id,v_id,v_purchase_id,v_purchase_item_id,v_product_id,
        v_product_name,v_quantity,v_refund);
    update public.branch_inventory set quantity=quantity-v_quantity,updated_at=pg_catalog.now()
      where store_id=p_store_id and branch_id=p_branch_id and product_id=v_product_id
        and quantity>=v_quantity;
    if not found then
      raise exception 'Insufficient branch stock to return these goods' using errcode='22023';
    end if;
    insert into public.stock_movements(store_id,branch_id,product_id,source_type,source_id,
      source_line,quantity_change,actor_id)
      values(p_store_id,p_branch_id,v_product_id,'purchase_return',v_id,v_line,-v_quantity,(select auth.uid()));
  end loop;

  if v_total_refund>v_collected-v_refunded then
    raise exception 'Supplier refund exceeds the cash paid and not yet refunded' using errcode='22023';
  end if;
  update public.purchase_returns set refund_amount=v_total_refund where id=v_id;
  if v_total_refund>0 then
    perform public._apply_cash_entry(p_store_id,p_branch_id,'purchase_return',v_id,
      'purchase_return:'||p_store_id::text||':'||p_branch_id::text||':'||v_id,
      1::smallint,v_total_refund::bigint,'Supplier return '||v_purchase.invoice_number,(select auth.uid()));
  end if;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'purchase.returned','purchase_return',v_id,
      pg_catalog.jsonb_build_object('purchase_id',v_purchase_id,'refund_amount',v_total_refund,'line_count',v_line));
  return v_id;
end;
$function$;

revoke all on function public.tenant_sync_purchase_return(uuid,uuid,jsonb) from public,anon;
grant execute on function public.tenant_sync_purchase_return(uuid,uuid,jsonb) to authenticated;

commit;

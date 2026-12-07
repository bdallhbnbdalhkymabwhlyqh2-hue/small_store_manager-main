begin;

alter table public.sales add constraint sales_store_branch_id_key unique(store_id,branch_id,id);
alter table public.sale_items add constraint sale_items_store_branch_id_key unique(store_id,branch_id,id);
alter table public.sale_items add constraint sale_items_store_branch_sale_item_product_key
  unique(store_id,branch_id,sale_id,id,product_id);

alter table public.cash_transactions drop constraint cash_transactions_source_type_check;
alter table public.cash_transactions add constraint cash_transactions_source_type_check
  check(source_type in ('sale','purchase','payment','expense','adjustment','sale_return'));

insert into public.permission_catalog(permission_key,domain,action,description)
values('sales.return','sales','return','Accept sale returns and refund collected cash')
on conflict(permission_key) do nothing;
insert into public.role_permissions(role,permission_key) values
  ('admin','sales.return'),('manager','sales.return'),('cashier','sales.return')
on conflict do nothing;

create table public.sale_returns (
  id text primary key,
  store_id uuid not null,
  branch_id uuid not null,
  sale_id text not null,
  refund_amount bigint not null default 0 check(refund_amount>=0),
  notes text,
  sync_hash text not null check(sync_hash ~ '^[0-9a-f]{32}$'),
  actor_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default pg_catalog.now(),
  unique(store_id,branch_id,id),
  unique(store_id,branch_id,id,sale_id),
  foreign key(store_id,branch_id,sale_id)
    references public.sales(store_id,branch_id,id) on delete restrict
);
create index sale_returns_sale_history_idx
  on public.sale_returns(store_id,branch_id,sale_id,created_at desc);

create table public.sale_return_items (
  id bigint generated always as identity primary key,
  store_id uuid not null,
  branch_id uuid not null,
  sale_return_id text not null,
  sale_id text not null,
  sale_item_id bigint not null,
  product_id text not null,
  product_name text not null,
  quantity integer not null check(quantity between 1 and 100000000),
  refund_amount bigint not null check(refund_amount>=0),
  created_at timestamptz not null default pg_catalog.now(),
  foreign key(store_id,branch_id,sale_return_id,sale_id)
    references public.sale_returns(store_id,branch_id,id,sale_id) on delete restrict,
  foreign key(store_id,branch_id,sale_id,sale_item_id,product_id)
    references public.sale_items(store_id,branch_id,sale_id,id,product_id) on delete restrict,
  foreign key(store_id,product_id)
    references public.products(store_id,id) on delete restrict
);
create index sale_return_items_source_idx
  on public.sale_return_items(store_id,branch_id,sale_item_id);

alter table public.sale_returns enable row level security;
alter table public.sale_return_items enable row level security;
revoke all on public.sale_returns,public.sale_return_items from public,anon,authenticated;
grant select on public.sale_returns,public.sale_return_items to authenticated;
create policy sale_returns_branch_read on public.sale_returns for select to authenticated
  using(public.has_store_permission(store_id,'sales.read')
    and public.has_branch_access(store_id,branch_id));
create policy sale_return_items_branch_read on public.sale_return_items for select to authenticated
  using(public.has_store_permission(store_id,'sales.read')
    and public.has_branch_access(store_id,branch_id));

create or replace function public.guard_payment_after_return()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare v_sale_status smallint; v_collected numeric; v_refunded numeric;
begin
  if new.sale_id is null then return new; end if;
  if exists(select 1 from public.payments p where p.id=new.id) then return new; end if;
  select s.status into v_sale_status from public.sales s
    where s.store_id=new.store_id and s.branch_id=new.branch_id and s.id=new.sale_id
    for update;
  if not found or v_sale_status<>1 then
    raise exception 'Payment sale is missing or not completed at this branch' using errcode='22023';
  end if;
  select s.paid::numeric+coalesce((
    select pg_catalog.sum(p.amount) from public.payments p
    where p.store_id=new.store_id and p.branch_id=new.branch_id and p.sale_id=new.sale_id
      and p.party_type=0 and p.deleted_at is null
  ),0) into v_collected from public.sales s
    where s.store_id=new.store_id and s.branch_id=new.branch_id and s.id=new.sale_id;
  select coalesce(pg_catalog.sum(r.refund_amount),0) into v_refunded
    from public.sale_returns r
    where r.store_id=new.store_id and r.branch_id=new.branch_id and r.sale_id=new.sale_id;
  if v_refunded>0 and v_refunded>=v_collected then
    raise exception 'A fully refunded sale cannot receive another payment' using errcode='22023';
  end if;
  return new;
end;
$function$;
create trigger payments_z_sale_return_boundary before insert on public.payments
  for each row execute function public.guard_payment_after_return();

create or replace function public.tenant_sync_sale_return(p_store_id uuid,p_branch_id uuid,p_sale_return jsonb)
returns text language plpgsql security definer set search_path = ''
as $function$
declare
  v_id text; v_sale_id text; v_notes text; v_hash text; v_existing_hash text;
  v_sale public.sales%rowtype; v_item jsonb; v_sale_item_id bigint; v_quantity integer;
  v_original_qty integer; v_prior_qty bigint; v_product_id text; v_product_name text;
  v_unit_price bigint; v_line_discount bigint; v_line_pct boolean;
  v_line_subtotal numeric; v_line_net numeric; v_invoice_subtotal numeric;
  v_invoice_discount numeric; v_discount_for_line numeric; v_discount_floor_total numeric;
  v_last_item_id bigint; v_line_after_invoice numeric; v_refund numeric;
  v_total_refund numeric:=0; v_collected numeric; v_refunded numeric;
  v_inserted text; v_created timestamptz; v_line integer:=0;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'sales.return');
  if p_sale_return is null or pg_catalog.jsonb_typeof(p_sale_return)<>'object'
     or pg_catalog.jsonb_typeof(p_sale_return->'items')<>'array'
     or pg_catalog.jsonb_array_length(p_sale_return->'items')=0 then
    raise exception 'A return ID and at least one line are required' using errcode='22023';
  end if;
  v_id:=nullif(pg_catalog.btrim(p_sale_return->>'id'),'');
  v_sale_id:=nullif(pg_catalog.btrim(p_sale_return->>'saleId'),'');
  v_notes:=nullif(pg_catalog.btrim(p_sale_return->>'notes'),'');
  v_created:=coalesce(nullif(p_sale_return->>'createdAt','')::timestamptz,pg_catalog.now());
  if v_id is null or v_sale_id is null then
    raise exception 'Return and sale IDs are required' using errcode='22023';
  end if;
  select s.* into v_sale from public.sales s
    where s.store_id=p_store_id and s.branch_id=p_branch_id and s.id=v_sale_id
    for update;
  if not found or v_sale.status<>1 then
    raise exception 'Only a completed sale at this branch can be returned' using errcode='22023';
  end if;
  v_hash:=pg_catalog.md5(pg_catalog.jsonb_build_object('store',p_store_id,'branch',p_branch_id,
    'payload',p_sale_return)::text);
  insert into public.sale_returns(id,store_id,branch_id,sale_id,notes,sync_hash,actor_id,created_at)
    values(v_id,p_store_id,p_branch_id,v_sale_id,v_notes,v_hash,(select auth.uid()),v_created)
    on conflict(id) do nothing returning id into v_inserted;
  if v_inserted is null then
    select r.sync_hash into v_existing_hash from public.sale_returns r where r.id=v_id
      and r.store_id=p_store_id and r.branch_id=p_branch_id for update;
    if v_existing_hash is distinct from v_hash then
      raise exception 'Return ID reused with different data or tenant' using errcode='22023';
    end if;
    return v_id;
  end if;

  select coalesce(pg_catalog.sum(x.net_value),0),
      coalesce(pg_catalog.sum(x.floor_allocation),0),coalesce(pg_catalog.max(x.id) filter(where x.net_value>0),0)
    into v_invoice_subtotal,v_discount_floor_total,v_last_item_id
    from (
      with line_values as (
        select si.id,
          (si.unit_price::numeric*si.quantity)-least(
            si.unit_price::numeric*si.quantity,
            case when si.discount_is_percentage
              then pg_catalog.round(si.unit_price::numeric*si.quantity*si.discount/100)
              else si.discount::numeric end
          ) as net_value
        from public.sale_items si
        where si.store_id=p_store_id and si.branch_id=p_branch_id and si.sale_id=v_sale_id
      ), totals as (
        select lv.id,lv.net_value,pg_catalog.sum(lv.net_value) over() as invoice_subtotal
        from line_values lv
      )
      select t.id,t.net_value,
        case when t.invoice_subtotal<=0 then 0::numeric else pg_catalog.floor(
          (case when v_sale.discount_is_percentage
            then least(t.invoice_subtotal,pg_catalog.round(t.invoice_subtotal*v_sale.discount/100))
            else least(t.invoice_subtotal,v_sale.discount::numeric) end)
          *t.net_value/t.invoice_subtotal
        ) end as floor_allocation
      from totals t
    ) x;
  if v_invoice_subtotal<=0 then
    v_invoice_discount:=0;
  elsif v_sale.discount_is_percentage then
    v_invoice_discount:=least(v_invoice_subtotal,pg_catalog.round(v_invoice_subtotal*v_sale.discount/100));
  else
    v_invoice_discount:=least(v_invoice_subtotal,v_sale.discount::numeric);
  end if;
  v_collected:=v_sale.paid::numeric+coalesce((
    select pg_catalog.sum(p.amount) from public.payments p
    where p.store_id=p_store_id and p.branch_id=p_branch_id and p.sale_id=v_sale_id
      and p.party_type=0 and p.deleted_at is null
  ),0);
  v_refunded:=coalesce((select pg_catalog.sum(r.refund_amount) from public.sale_returns r
    where r.store_id=p_store_id and r.branch_id=p_branch_id and r.sale_id=v_sale_id),0);
  if v_collected<v_invoice_subtotal-v_invoice_discount-v_refunded then
    raise exception 'The remaining invoice balance must be collected before issuing a cash return' using errcode='22023';
  end if;

  for v_item in select e.value from pg_catalog.jsonb_array_elements(p_sale_return->'items') e(value) loop
    v_line:=v_line+1;
    if pg_catalog.jsonb_typeof(v_item)<>'object' then
      raise exception 'Return line must be an object' using errcode='22023';
    end if;
    v_sale_item_id:=(v_item->>'saleItemId')::bigint;
    v_quantity:=(v_item->>'quantity')::integer;
    select si.quantity,si.product_id,si.product_name,si.unit_price,si.discount,si.discount_is_percentage
      into v_original_qty,v_product_id,v_product_name,v_unit_price,v_line_discount,v_line_pct
      from public.sale_items si
      where si.store_id=p_store_id and si.branch_id=p_branch_id and si.sale_id=v_sale_id
        and si.id=v_sale_item_id for update;
    if not found or v_quantity not between 1 and 100000000 then
      raise exception 'Return line is invalid or does not belong to this sale' using errcode='22023';
    end if;
    select coalesce(pg_catalog.sum(ri.quantity),0) into v_prior_qty
      from public.sale_return_items ri
      where ri.store_id=p_store_id and ri.branch_id=p_branch_id and ri.sale_item_id=v_sale_item_id;
    if v_prior_qty+v_quantity>v_original_qty then
      raise exception 'Returned quantity exceeds the sold quantity' using errcode='22023';
    end if;
    v_line_subtotal:=v_unit_price::numeric*v_original_qty;
    v_line_net:=v_line_subtotal-least(v_line_subtotal,
      case when v_line_pct then pg_catalog.round(v_line_subtotal*v_line_discount/100)
        else v_line_discount::numeric end);
    if v_invoice_subtotal<=0 then
      v_discount_for_line:=0;
    else
      v_discount_for_line:=pg_catalog.floor(v_invoice_discount*v_line_net/v_invoice_subtotal);
      if v_sale_item_id=v_last_item_id then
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
    insert into public.sale_return_items(store_id,branch_id,sale_return_id,sale_id,
      sale_item_id,product_id,product_name,quantity,refund_amount)
      values(p_store_id,p_branch_id,v_id,v_sale_id,v_sale_item_id,v_product_id,
        v_product_name,v_quantity,v_refund);
    insert into public.branch_inventory(store_id,branch_id,product_id,quantity)
      values(p_store_id,p_branch_id,v_product_id,0) on conflict do nothing;
    update public.branch_inventory set quantity=quantity+v_quantity,updated_at=pg_catalog.now()
      where store_id=p_store_id and branch_id=p_branch_id and product_id=v_product_id;
    insert into public.stock_movements(store_id,branch_id,product_id,source_type,source_id,
      source_line,quantity_change,actor_id)
      values(p_store_id,p_branch_id,v_product_id,'return',v_id,v_line,v_quantity,(select auth.uid()));
  end loop;

  if v_total_refund>v_collected-v_refunded then
    raise exception 'Return value exceeds collected and not-yet-refunded sale payments' using errcode='22023';
  end if;
  update public.sale_returns set refund_amount=v_total_refund where id=v_id;
  if v_total_refund>0 then
    perform public._apply_cash_entry(p_store_id,p_branch_id,'sale_return',v_id,
      'sale_return:'||p_store_id::text||':'||p_branch_id::text||':'||v_id,
      (-1)::smallint,v_total_refund::bigint,'Sale return '||v_sale.invoice_number,(select auth.uid()));
  end if;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'sale.returned','sale_return',v_id,
      pg_catalog.jsonb_build_object('sale_id',v_sale_id,'refund_amount',v_total_refund,'line_count',v_line));
  return v_id;
end;
$function$;

revoke all on function public.tenant_sync_sale_return(uuid,uuid,jsonb) from public,anon;
grant execute on function public.tenant_sync_sale_return(uuid,uuid,jsonb) to authenticated;
revoke all on function public.guard_payment_after_return() from public,anon,authenticated;

commit;

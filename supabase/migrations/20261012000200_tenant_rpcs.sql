begin;

create or replace function public.tenant_sync_product(p_store_id uuid,p_product jsonb)
returns text language plpgsql security definer set search_path = ''
as $function$
begin
  perform public.assert_store_access(p_store_id,null,'catalog.write');
  perform pg_catalog.set_config('app.current_store_id',p_store_id::text,true);
  return public.sync_product(p_product);
end;
$function$;

create or replace function public.tenant_stock_adjustment(
  p_store_id uuid,p_branch_id uuid,p_operation_id text,p_product_id text,p_quantity_change integer
)
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare v_hash text; v_old_hash text; v_old_store uuid;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'inventory.adjust');
  if nullif(pg_catalog.btrim(p_operation_id),'') is null or nullif(pg_catalog.btrim(p_product_id),'') is null
    or p_quantity_change=0 or p_quantity_change not between -100000000 and 100000000 then
    raise exception 'Invalid stock adjustment' using errcode='22023';
  end if;
  v_hash:=pg_catalog.md5(pg_catalog.jsonb_build_object('store',p_store_id,'branch',p_branch_id,
    'product',p_product_id,'change',p_quantity_change)::text);
  perform pg_catalog.set_config('app.current_store_id',p_store_id::text,true);
  perform pg_catalog.set_config('app.current_branch_id',p_branch_id::text,true);
  insert into public.sync_operation_receipts(operation_id,payload_hash,store_id,branch_id)
    values(p_operation_id,v_hash,p_store_id,p_branch_id) on conflict(operation_id) do nothing;
  if not found then
    select r.payload_hash,r.store_id into v_old_hash,v_old_store
      from public.sync_operation_receipts r where r.operation_id=p_operation_id;
    if v_old_store is distinct from p_store_id or v_old_hash is distinct from v_hash then
      raise exception 'Operation ID reused with different data or tenant' using errcode='22023';
    end if;
    return true;
  end if;
  if not exists(select 1 from public.products p where p.store_id=p_store_id and p.id=p_product_id
    and p.is_active and p.deleted_at is null) then
    raise exception 'Product missing, inactive, or deleted' using errcode='22023';
  end if;
  insert into public.branch_inventory(store_id,branch_id,product_id,quantity)
    values(p_store_id,p_branch_id,p_product_id,0) on conflict do nothing;
  update public.branch_inventory i set quantity=i.quantity+p_quantity_change,updated_at=pg_catalog.now()
    where i.store_id=p_store_id and i.branch_id=p_branch_id and i.product_id=p_product_id
      and i.quantity+p_quantity_change between 0 and 100000000;
  if not found then raise exception 'Stock result outside allowed range' using errcode='22023'; end if;
  insert into public.stock_movements(store_id,branch_id,product_id,source_type,source_id,
    quantity_change,actor_id) values(p_store_id,p_branch_id,p_product_id,'adjustment',p_operation_id,
      p_quantity_change,(select auth.uid()));
  return true;
end;
$function$;

create or replace function public.tenant_sync_sale(p_store_id uuid,p_branch_id uuid,p_sale jsonb)
returns text language plpgsql security definer set search_path = ''
as $function$
declare
  v_id text; v_invoice text; v_customer text; v_status smallint; v_discount bigint;
  v_discount_pct boolean; v_paid bigint; v_created timestamptz; v_hash text;
  v_old_hash text; v_old_store uuid; v_inserted text; v_items jsonb; v_item jsonb;
  v_product text; v_name text; v_qty integer; v_price bigint; v_cost bigint;
  v_line_discount bigint; v_line_pct boolean; v_line integer:=0;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'sales.create');
  if p_sale is null or pg_catalog.jsonb_typeof(p_sale)<>'object' then
    raise exception 'Sale payload must be an object' using errcode='22023';
  end if;
  v_id:=nullif(pg_catalog.btrim(p_sale->>'id'),'');
  v_invoice:=nullif(pg_catalog.btrim(p_sale->>'invoiceNumber'),'');
  v_customer:=nullif(p_sale->>'customerId',''); v_items:=p_sale->'items';
  if v_id is null or v_invoice is null or v_items is null or pg_catalog.jsonb_typeof(v_items)<>'array'
    or pg_catalog.jsonb_array_length(v_items)=0 then
    raise exception 'Sale id, invoice number, and items are required' using errcode='22023';
  end if;
  if v_customer is not null and not exists(select 1 from public.customers c where c.store_id=p_store_id and c.id=v_customer) then
    raise exception 'Customer does not belong to this store' using errcode='42501';
  end if;
  v_status:=coalesce((p_sale->>'status')::smallint,1);
  v_discount:=coalesce((p_sale->>'discount')::bigint,0);
  v_discount_pct:=coalesce((p_sale->>'discountIsPercentage')::boolean,false);
  v_paid:=coalesce((p_sale->>'paid')::bigint,0);
  v_created:=coalesce(nullif(p_sale->>'createdAt','')::timestamptz,pg_catalog.now());
  if v_status not between 0 and 2 or v_discount<0 or v_paid<0 then
    raise exception 'Invalid sale values' using errcode='22023';
  end if;
  v_hash:=pg_catalog.md5(pg_catalog.jsonb_build_object('store',p_store_id,'branch',p_branch_id,'payload',p_sale)::text);
  perform pg_catalog.set_config('app.current_store_id',p_store_id::text,true);
  perform pg_catalog.set_config('app.current_branch_id',p_branch_id::text,true);
  insert into public.sales(store_id,branch_id,id,invoice_number,customer_id,customer_name,discount,
    discount_is_percentage,paid,status,created_at,notes,sync_hash)
  values(p_store_id,p_branch_id,v_id,v_invoice,v_customer,nullif(p_sale->>'customerName',''),
    v_discount,v_discount_pct,v_paid,v_status,v_created,nullif(p_sale->>'notes',''),v_hash)
  on conflict(id) do nothing returning id into v_inserted;
  if v_inserted is null then
    select s.sync_hash,s.store_id into v_old_hash,v_old_store from public.sales s where s.id=v_id for update;
    if v_old_store is distinct from p_store_id or v_old_hash is distinct from v_hash then
      raise exception 'Sale ID reused with different data or tenant' using errcode='22023';
    end if;
    return v_id;
  end if;
  for v_item in select e.value from pg_catalog.jsonb_array_elements(v_items) e(value) loop
    v_line:=v_line+1;
    if pg_catalog.jsonb_typeof(v_item)<>'object' then raise exception 'Sale item must be an object' using errcode='22023'; end if;
    v_product:=nullif(pg_catalog.btrim(v_item->>'productId'),'');
    v_name:=nullif(pg_catalog.btrim(v_item->>'productName'),'');
    v_qty:=(v_item->>'quantity')::integer;
    v_price:=coalesce((v_item->>'unitPrice')::bigint,0);
    v_cost:=coalesce((v_item->>'unitCost')::bigint,0);
    v_line_discount:=coalesce((v_item->>'discount')::bigint,0);
    v_line_pct:=coalesce((v_item->>'discountIsPercentage')::boolean,false);
    if v_product is null or v_name is null or v_qty not between 1 and 100000000
      or v_price<0 or v_cost<0 or v_line_discount<0 then
      raise exception 'Invalid sale item values' using errcode='22023';
    end if;
    if not exists(select 1 from public.products p where p.store_id=p_store_id and p.id=v_product
      and p.is_active and p.deleted_at is null) then
      raise exception 'Product missing, inactive, or deleted' using errcode='22023';
    end if;
    if v_status=1 then
      insert into public.branch_inventory(store_id,branch_id,product_id,quantity)
        values(p_store_id,p_branch_id,v_product,0) on conflict do nothing;
      update public.branch_inventory i set quantity=i.quantity-v_qty,updated_at=pg_catalog.now()
        where i.store_id=p_store_id and i.branch_id=p_branch_id and i.product_id=v_product and i.quantity>=v_qty;
      if not found then raise exception 'Insufficient stock at this branch' using errcode='22023'; end if;
      insert into public.stock_movements(store_id,branch_id,product_id,source_type,source_id,source_line,quantity_change,actor_id)
        values(p_store_id,p_branch_id,v_product,'sale',v_id,v_line,-v_qty,(select auth.uid()));
    end if;
    insert into public.sale_items(store_id,branch_id,sale_id,product_id,product_name,quantity,unit_price,
      unit_cost,discount,discount_is_percentage)
    values(p_store_id,p_branch_id,v_id,v_product,v_name,v_qty,v_price,v_cost,v_line_discount,v_line_pct);
  end loop;
  return v_id;
end;
$function$;

create or replace function public.tenant_sync_purchase(p_store_id uuid,p_branch_id uuid,p_purchase jsonb)
returns text language plpgsql security definer set search_path = ''
as $function$
declare
  v_id text; v_invoice text; v_supplier text; v_status smallint; v_discount bigint;
  v_discount_pct boolean; v_paid bigint; v_created timestamptz; v_hash text;
  v_old_hash text; v_old_store uuid; v_inserted text; v_items jsonb; v_item jsonb;
  v_product text; v_name text; v_qty integer; v_cost bigint; v_line_discount bigint;
  v_line_pct boolean; v_line integer:=0;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'purchases.create');
  if p_purchase is null or pg_catalog.jsonb_typeof(p_purchase)<>'object' then
    raise exception 'Purchase payload must be an object' using errcode='22023';
  end if;
  v_id:=nullif(pg_catalog.btrim(p_purchase->>'id'),'');
  v_invoice:=nullif(pg_catalog.btrim(p_purchase->>'invoiceNumber'),'');
  v_supplier:=nullif(p_purchase->>'supplierId',''); v_items:=p_purchase->'items';
  if v_id is null or v_invoice is null or v_items is null or pg_catalog.jsonb_typeof(v_items)<>'array'
    or pg_catalog.jsonb_array_length(v_items)=0 then
    raise exception 'Purchase id, invoice number, and items are required' using errcode='22023';
  end if;
  if v_supplier is not null and not exists(select 1 from public.suppliers s where s.store_id=p_store_id and s.id=v_supplier) then
    raise exception 'Supplier does not belong to this store' using errcode='42501';
  end if;
  v_status:=coalesce((p_purchase->>'status')::smallint,1);
  v_discount:=coalesce((p_purchase->>'discount')::bigint,0);
  v_discount_pct:=coalesce((p_purchase->>'discountIsPercentage')::boolean,false);
  v_paid:=coalesce((p_purchase->>'paid')::bigint,0);
  v_created:=coalesce(nullif(p_purchase->>'createdAt','')::timestamptz,pg_catalog.now());
  if v_status not between 0 and 2 or v_discount<0 or v_paid<0 then
    raise exception 'Invalid purchase values' using errcode='22023';
  end if;
  v_hash:=pg_catalog.md5(pg_catalog.jsonb_build_object('store',p_store_id,'branch',p_branch_id,'payload',p_purchase)::text);
  perform pg_catalog.set_config('app.current_store_id',p_store_id::text,true);
  perform pg_catalog.set_config('app.current_branch_id',p_branch_id::text,true);
  insert into public.purchases(store_id,branch_id,id,invoice_number,supplier_id,supplier_name,discount,
    discount_is_percentage,paid,status,created_at,notes,sync_hash)
  values(p_store_id,p_branch_id,v_id,v_invoice,v_supplier,nullif(p_purchase->>'supplierName',''),
    v_discount,v_discount_pct,v_paid,v_status,v_created,nullif(p_purchase->>'notes',''),v_hash)
  on conflict(id) do nothing returning id into v_inserted;
  if v_inserted is null then
    select p.sync_hash,p.store_id into v_old_hash,v_old_store from public.purchases p where p.id=v_id for update;
    if v_old_store is distinct from p_store_id or v_old_hash is distinct from v_hash then
      raise exception 'Purchase ID reused with different data or tenant' using errcode='22023';
    end if;
    return v_id;
  end if;
  for v_item in select e.value from pg_catalog.jsonb_array_elements(v_items) e(value) loop
    v_line:=v_line+1;
    if pg_catalog.jsonb_typeof(v_item)<>'object' then raise exception 'Purchase item must be an object' using errcode='22023'; end if;
    v_product:=nullif(pg_catalog.btrim(v_item->>'productId'),'');
    v_name:=nullif(pg_catalog.btrim(v_item->>'productName'),'');
    v_qty:=(v_item->>'quantity')::integer;
    v_cost:=coalesce((v_item->>'unitCost')::bigint,0);
    v_line_discount:=coalesce((v_item->>'discount')::bigint,0);
    v_line_pct:=coalesce((v_item->>'discountIsPercentage')::boolean,false);
    if v_product is null or v_name is null or v_qty not between 1 and 100000000 or v_cost<0 or v_line_discount<0 then
      raise exception 'Invalid purchase item values' using errcode='22023';
    end if;
    if not exists(select 1 from public.products p where p.store_id=p_store_id and p.id=v_product
      and p.is_active and p.deleted_at is null) then raise exception 'Product missing, inactive, or deleted' using errcode='22023'; end if;
    if v_status=1 then
      insert into public.branch_inventory(store_id,branch_id,product_id,quantity)
        values(p_store_id,p_branch_id,v_product,0) on conflict do nothing;
      update public.branch_inventory i set quantity=i.quantity+v_qty,updated_at=pg_catalog.now()
        where i.store_id=p_store_id and i.branch_id=p_branch_id and i.product_id=v_product
          and i.quantity+v_qty<=100000000;
      if not found then raise exception 'Stock exceeds allowed range' using errcode='22023'; end if;
      insert into public.stock_movements(store_id,branch_id,product_id,source_type,source_id,source_line,quantity_change,actor_id)
        values(p_store_id,p_branch_id,v_product,'purchase',v_id,v_line,v_qty,(select auth.uid()));
    end if;
    insert into public.purchase_items(store_id,branch_id,purchase_id,product_id,product_name,quantity,
      unit_cost,discount,discount_is_percentage)
    values(p_store_id,p_branch_id,v_id,v_product,v_name,v_qty,v_cost,v_line_discount,v_line_pct);
  end loop;
  return v_id;
end;
$function$;

create or replace function public.tenant_sync_payment(p_store_id uuid,p_branch_id uuid,p_payment jsonb)
returns text language plpgsql security definer set search_path = ''
as $function$
declare v_type smallint; v_party text; v_sale text; v_purchase text;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'payments.create');
  v_type:=(p_payment->>'partyType')::smallint; v_party:=nullif(p_payment->>'partyId','');
  v_sale:=nullif(p_payment->>'saleId',''); v_purchase:=nullif(p_payment->>'purchaseId','');
  if (v_type=0 and not exists(select 1 from public.customers c where c.store_id=p_store_id and c.id=v_party))
     or (v_type=1 and not exists(select 1 from public.suppliers s where s.store_id=p_store_id and s.id=v_party))
     or (v_sale is not null and not exists(select 1 from public.sales s where s.store_id=p_store_id and s.id=v_sale))
     or (v_purchase is not null and not exists(select 1 from public.purchases p where p.store_id=p_store_id and p.id=v_purchase)) then
    raise exception 'Payment references a record outside this store' using errcode='42501';
  end if;
  perform pg_catalog.set_config('app.current_store_id',p_store_id::text,true);
  perform pg_catalog.set_config('app.current_branch_id',p_branch_id::text,true);
  return public.sync_payment(p_payment);
end;
$function$;

create or replace function public.tenant_sync_expense(p_store_id uuid,p_branch_id uuid,p_expense jsonb)
returns text language plpgsql security definer set search_path = ''
as $function$
declare v_supplier text;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'expenses.create');
  v_supplier:=nullif(p_expense->>'supplierId','');
  if v_supplier is not null and not exists(select 1 from public.suppliers s where s.store_id=p_store_id and s.id=v_supplier) then
    raise exception 'Supplier does not belong to this store' using errcode='42501';
  end if;
  perform pg_catalog.set_config('app.current_store_id',p_store_id::text,true);
  perform pg_catalog.set_config('app.current_branch_id',p_branch_id::text,true);
  return public.sync_expense(p_expense);
end;
$function$;

create or replace function public.tenant_soft_delete_record(p_store_id uuid,p_branch_id uuid,p_entity text,p_record_id text)
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare v_permission text;
begin
  v_permission:=case p_entity when 'categories' then 'catalog.write' when 'products' then 'catalog.write'
    when 'customers' then 'customers.write' when 'suppliers' then 'suppliers.write'
    when 'payments' then 'payments.create' when 'expenses' then 'expenses.create' else null end;
  if v_permission is null then raise exception 'Entity cannot be deleted' using errcode='22023'; end if;
  perform public.assert_store_access(p_store_id,p_branch_id,v_permission);
  case p_entity
    when 'categories' then update public.categories set deleted_at=coalesce(deleted_at,pg_catalog.now()),is_active=false where store_id=p_store_id and id=p_record_id;
    when 'products' then update public.products set deleted_at=coalesce(deleted_at,pg_catalog.now()),is_active=false where store_id=p_store_id and id=p_record_id;
    when 'customers' then update public.customers set deleted_at=coalesce(deleted_at,pg_catalog.now()),is_active=false where store_id=p_store_id and id=p_record_id;
    when 'suppliers' then update public.suppliers set deleted_at=coalesce(deleted_at,pg_catalog.now()),is_active=false where store_id=p_store_id and id=p_record_id;
    when 'payments' then update public.payments set deleted_at=coalesce(deleted_at,pg_catalog.now()) where store_id=p_store_id and branch_id=p_branch_id and id=p_record_id;
    when 'expenses' then update public.expenses set deleted_at=coalesce(deleted_at,pg_catalog.now()) where store_id=p_store_id and branch_id=p_branch_id and id=p_record_id;
  end case;
  return true;
end;
$function$;

revoke all on function public.sync_product(jsonb),public.sync_stock_adjustment(text,text,integer),
  public.sync_sale(jsonb),public.sync_purchase(jsonb),public.sync_payment(jsonb),
  public.sync_expense(jsonb),public.soft_delete_record(text,text) from public,anon,authenticated;
revoke all on function public.create_store(text),public.tenant_sync_product(uuid,jsonb),
  public.tenant_stock_adjustment(uuid,uuid,text,text,integer),public.tenant_sync_sale(uuid,uuid,jsonb),
  public.tenant_sync_purchase(uuid,uuid,jsonb),public.tenant_sync_payment(uuid,uuid,jsonb),
  public.tenant_sync_expense(uuid,uuid,jsonb),public.tenant_soft_delete_record(uuid,uuid,text,text) from public,anon;
grant execute on function public.create_store(text),public.tenant_sync_product(uuid,jsonb),
  public.tenant_stock_adjustment(uuid,uuid,text,text,integer),public.tenant_sync_sale(uuid,uuid,jsonb),
  public.tenant_sync_purchase(uuid,uuid,jsonb),public.tenant_sync_payment(uuid,uuid,jsonb),
  public.tenant_sync_expense(uuid,uuid,jsonb),public.tenant_soft_delete_record(uuid,uuid,text,text) to authenticated;

commit;

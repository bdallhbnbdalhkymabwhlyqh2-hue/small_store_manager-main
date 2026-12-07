begin;

alter table public.purchases
  add constraint purchases_store_branch_id_key unique(store_id,branch_id,id);

alter table public.payments drop constraint payments_sale_same_store_fk;
alter table public.payments drop constraint payments_purchase_same_store_fk;
alter table public.payments add constraint payments_sale_same_branch_fk
  foreign key(store_id,branch_id,sale_id)
  references public.sales(store_id,branch_id,id) on delete restrict;
alter table public.payments add constraint payments_purchase_same_branch_fk
  foreign key(store_id,branch_id,purchase_id)
  references public.purchases(store_id,branch_id,id) on delete restrict;

create or replace function public.tenant_sync_payment(
  p_store_id uuid,p_branch_id uuid,p_payment jsonb
)
returns text language plpgsql security definer set search_path = ''
as $function$
declare
  v_type smallint;
  v_party text;
  v_sale text;
  v_purchase text;
begin
  perform public.assert_store_access(p_store_id,p_branch_id,'payments.create');
  if p_payment is null or pg_catalog.jsonb_typeof(p_payment)<>'object' then
    raise exception 'Payment payload must be an object' using errcode='22023';
  end if;
  v_type:=(p_payment->>'partyType')::smallint;
  v_party:=nullif(pg_catalog.btrim(p_payment->>'partyId'),'');
  v_sale:=nullif(pg_catalog.btrim(p_payment->>'saleId'),'');
  v_purchase:=nullif(pg_catalog.btrim(p_payment->>'purchaseId'),'');
  if v_type is null or v_type not in (0,1) or v_party is null then
    raise exception 'Payment party is invalid' using errcode='22023';
  end if;
  if (v_type=0 and not exists(
        select 1 from public.customers c where c.store_id=p_store_id and c.id=v_party))
     or (v_type=1 and not exists(
        select 1 from public.suppliers s where s.store_id=p_store_id and s.id=v_party)) then
    raise exception 'Payment party does not belong to this store' using errcode='42501';
  end if;
  if v_sale is not null and not exists(
    select 1 from public.sales s
    where s.store_id=p_store_id and s.branch_id=p_branch_id
      and s.id=v_sale and s.customer_id=v_party and v_type=0
  ) then
    raise exception 'Payment sale must belong to this customer and branch' using errcode='42501';
  end if;
  if v_purchase is not null and not exists(
    select 1 from public.purchases p
    where p.store_id=p_store_id and p.branch_id=p_branch_id
      and p.id=v_purchase and p.supplier_id=v_party and v_type=1
  ) then
    raise exception 'Payment purchase must belong to this supplier and branch' using errcode='42501';
  end if;

  perform pg_catalog.set_config('app.current_store_id',p_store_id::text,true);
  perform pg_catalog.set_config('app.current_branch_id',p_branch_id::text,true);
  return public.sync_payment(p_payment);
end;
$function$;

revoke all on function public.tenant_sync_payment(uuid,uuid,jsonb) from public,anon;
grant execute on function public.tenant_sync_payment(uuid,uuid,jsonb) to authenticated;

commit;

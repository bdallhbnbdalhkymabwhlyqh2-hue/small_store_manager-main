CREATE OR REPLACE FUNCTION public.guard_payment_after_return()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_sale_status smallint;
  v_collected numeric;
  v_refunded numeric;
begin
  if new.sale_id is null then
    return new;
  end if;

  if exists (
    select 1 from public.payments p where p.id = new.id
  ) then
    return new;
  end if;

  select s.status into v_sale_status
  from public.sales s
  where s.store_id = new.store_id
    and s.branch_id = new.branch_id
    and s.id = new.sale_id
  for update;

  if not found or v_sale_status <> 1 then
    raise exception 'Payment sale is missing or not completed at this branch'
      using errcode = '22023';
  end if;

  select s.paid::numeric + coalesce((
    select pg_catalog.sum(p.amount)
    from public.payments p
    where p.store_id = new.store_id
      and p.branch_id = new.branch_id
      and p.sale_id = new.sale_id
      and p.party_type = 0
      and p.deleted_at is null
  ), 0)
  into v_collected
  from public.sales s
  where s.store_id = new.store_id
    and s.branch_id = new.branch_id
    and s.id = new.sale_id;

  select coalesce(pg_catalog.sum(r.refund_amount), 0)
  into v_refunded
  from public.sale_returns r
  where r.store_id = new.store_id
    and r.branch_id = new.branch_id
    and r.sale_id = new.sale_id;

  -- No refund means an unpaid invoice must still be allowed to receive its first payment.
  if v_refunded > 0 and v_refunded >= v_collected then
    raise exception 'A fully refunded sale cannot receive another payment'
      using errcode = '22023';
  end if;

  return new;
end;
$function$;

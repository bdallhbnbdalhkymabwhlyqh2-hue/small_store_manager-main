-- Establish the tenant boundary on the legacy schema. A populated legacy
-- database needs an explicit owner mapping; this migration refuses to guess.
begin;

do $preflight$
begin
  if exists(select 1 from public.categories limit 1)
     or exists(select 1 from public.products limit 1)
     or exists(select 1 from public.customers limit 1)
     or exists(select 1 from public.suppliers limit 1)
     or exists(select 1 from public.sales limit 1)
     or exists(select 1 from public.sale_items limit 1)
     or exists(select 1 from public.purchases limit 1)
     or exists(select 1 from public.purchase_items limit 1)
     or exists(select 1 from public.payments limit 1)
     or exists(select 1 from public.expenses limit 1) then
    raise exception 'Tenant migration stopped: legacy business rows need an explicit store-owner mapping. No rows were changed.';
  end if;
end;
$preflight$;

create table public.platform_owners (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default pg_catalog.now()
);
create table public.stores (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  name text not null check(pg_catalog.length(pg_catalog.btrim(name)) between 1 and 120),
  status text not null default 'active' check(status in ('active','suspended','closed')),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now()
);
create table public.store_branches (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  name text not null check(pg_catalog.length(pg_catalog.btrim(name)) between 1 and 120),
  is_active boolean not null default true,
  created_at timestamptz not null default pg_catalog.now(),
  unique(store_id,id), unique(store_id,name)
);
create table public.store_memberships (
  store_id uuid not null references public.stores(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check(role in ('owner','admin','manager','cashier','accountant','inventory_manager','viewer')),
  status text not null default 'active' check(status in ('active','suspended','revoked')),
  all_branches boolean not null default false,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default pg_catalog.now(),
  primary key(store_id,user_id)
);
create unique index store_memberships_one_owner
  on public.store_memberships(store_id) where role='owner' and status='active';
create table public.member_branch_access (
  store_id uuid not null,
  user_id uuid not null,
  branch_id uuid not null,
  created_at timestamptz not null default pg_catalog.now(),
  primary key(store_id,user_id,branch_id),
  foreign key(store_id,user_id) references public.store_memberships(store_id,user_id) on delete cascade,
  foreign key(store_id,branch_id) references public.store_branches(store_id,id) on delete cascade
);
create table public.permission_catalog (
  permission_key text primary key, domain text not null, action text not null,
  description text not null, unique(domain,action)
);
create table public.role_permissions (
  role text not null check(role in ('admin','manager','cashier','accountant','inventory_manager','viewer')),
  permission_key text not null references public.permission_catalog(permission_key) on delete cascade,
  primary key(role,permission_key)
);
create table public.member_permission_overrides (
  store_id uuid not null,
  user_id uuid not null,
  permission_key text not null references public.permission_catalog(permission_key) on delete cascade,
  allowed boolean not null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default pg_catalog.now(),
  primary key(store_id,user_id,permission_key),
  foreign key(store_id,user_id) references public.store_memberships(store_id,user_id) on delete cascade
);

insert into public.permission_catalog values
 ('branches.read','branches','read','View permitted branches'),
 ('branches.manage','branches','manage','Manage branches'),
 ('staff.read','staff','read','View store members'),
 ('staff.manage','staff','manage','Manage non-owner members'),
 ('catalog.read','catalog','read','View catalog'),('catalog.write','catalog','write','Edit catalog'),
 ('customers.read','customers','read','View customers'),('customers.write','customers','write','Edit customers'),
 ('suppliers.read','suppliers','read','View suppliers'),('suppliers.write','suppliers','write','Edit suppliers'),
 ('sales.read','sales','read','View sales'),('sales.create','sales','create','Create sales'),
 ('purchases.read','purchases','read','View purchases'),('purchases.create','purchases','create','Create purchases'),
 ('inventory.read','inventory','read','View inventory'),('inventory.adjust','inventory','adjust','Adjust inventory'),
 ('payments.read','payments','read','View payments'),('payments.create','payments','create','Record payments'),
 ('expenses.read','expenses','read','View expenses'),('expenses.create','expenses','create','Record expenses'),
 ('reports.read','reports','read','View reports'),('cash.manage','cash','manage','Manage cash'),
 ('settings.manage','settings','manage','Manage store settings'),('audit.read','audit','read','View audit log');
insert into public.role_permissions
select 'admin',permission_key from public.permission_catalog where permission_key <> 'settings.manage';
insert into public.role_permissions values
 ('manager','branches.read'),('manager','staff.read'),('manager','catalog.read'),('manager','catalog.write'),
 ('manager','customers.read'),('manager','customers.write'),('manager','suppliers.read'),('manager','suppliers.write'),
 ('manager','sales.read'),('manager','sales.create'),('manager','purchases.read'),('manager','purchases.create'),
 ('manager','inventory.read'),('manager','inventory.adjust'),('manager','payments.read'),('manager','payments.create'),
 ('manager','expenses.read'),('manager','expenses.create'),('manager','reports.read'),('manager','cash.manage'),
 ('cashier','branches.read'),('cashier','catalog.read'),('cashier','customers.read'),('cashier','customers.write'),
 ('cashier','sales.read'),('cashier','sales.create'),('cashier','inventory.read'),('cashier','payments.read'),('cashier','payments.create'),
 ('accountant','branches.read'),('accountant','customers.read'),('accountant','suppliers.read'),('accountant','sales.read'),
 ('accountant','purchases.read'),('accountant','payments.read'),('accountant','payments.create'),('accountant','expenses.read'),
 ('accountant','expenses.create'),('accountant','reports.read'),('accountant','cash.manage'),('accountant','audit.read'),
 ('inventory_manager','branches.read'),('inventory_manager','catalog.read'),('inventory_manager','catalog.write'),
 ('inventory_manager','suppliers.read'),('inventory_manager','suppliers.write'),('inventory_manager','purchases.read'),
 ('inventory_manager','purchases.create'),('inventory_manager','inventory.read'),('inventory_manager','inventory.adjust'),
 ('viewer','branches.read'),('viewer','catalog.read'),('viewer','customers.read'),('viewer','suppliers.read'),
 ('viewer','sales.read'),('viewer','purchases.read'),('viewer','inventory.read'),('viewer','payments.read'),
 ('viewer','expenses.read'),('viewer','reports.read');

-- Do not merge the old shared workspace into an arbitrary tenant.
alter table public.categories add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.products add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.customers add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.suppliers add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.sales add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.sales add column branch_id uuid not null references public.store_branches(id) on delete restrict;
alter table public.sale_items add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.sale_items add column branch_id uuid not null references public.store_branches(id) on delete restrict;
alter table public.purchases add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.purchases add column branch_id uuid not null references public.store_branches(id) on delete restrict;
alter table public.purchase_items add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.purchase_items add column branch_id uuid not null references public.store_branches(id) on delete restrict;
alter table public.payments add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.payments add column branch_id uuid not null references public.store_branches(id) on delete restrict;
alter table public.expenses add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.expenses add column branch_id uuid not null references public.store_branches(id) on delete restrict;
alter table public.sync_operation_receipts add column store_id uuid not null references public.stores(id) on delete cascade;
alter table public.sync_operation_receipts add column branch_id uuid not null references public.store_branches(id) on delete restrict;

alter table public.categories add constraint categories_store_id_id_key unique(store_id,id);
alter table public.products add constraint products_store_id_id_key unique(store_id,id);
alter table public.customers add constraint customers_store_id_id_key unique(store_id,id);
alter table public.suppliers add constraint suppliers_store_id_id_key unique(store_id,id);
alter table public.sales add constraint sales_store_id_id_key unique(store_id,id);
alter table public.purchases add constraint purchases_store_id_id_key unique(store_id,id);
alter table public.payments add constraint payments_store_id_id_key unique(store_id,id);
alter table public.expenses add constraint expenses_store_id_id_key unique(store_id,id);
alter table public.products add constraint products_category_same_store_fk
  foreign key(store_id,category_id) references public.categories(store_id,id) on delete set null(category_id);
alter table public.sales add constraint sales_customer_same_store_fk
  foreign key(store_id,customer_id) references public.customers(store_id,id) on delete restrict;
alter table public.purchases add constraint purchases_supplier_same_store_fk
  foreign key(store_id,supplier_id) references public.suppliers(store_id,id) on delete restrict;
alter table public.sale_items add constraint sale_items_sale_same_store_fk
  foreign key(store_id,sale_id) references public.sales(store_id,id) on delete cascade;
alter table public.sale_items add constraint sale_items_product_same_store_fk
  foreign key(store_id,product_id) references public.products(store_id,id) on delete restrict;
alter table public.purchase_items add constraint purchase_items_purchase_same_store_fk
  foreign key(store_id,purchase_id) references public.purchases(store_id,id) on delete cascade;
alter table public.purchase_items add constraint purchase_items_product_same_store_fk
  foreign key(store_id,product_id) references public.products(store_id,id) on delete restrict;
alter table public.payments add constraint payments_customer_same_store_fk
  foreign key(store_id,customer_id) references public.customers(store_id,id) on delete restrict;
alter table public.payments add constraint payments_supplier_same_store_fk
  foreign key(store_id,supplier_id) references public.suppliers(store_id,id) on delete restrict;
alter table public.payments add constraint payments_sale_same_store_fk
  foreign key(store_id,sale_id) references public.sales(store_id,id) on delete restrict;
alter table public.payments add constraint payments_purchase_same_store_fk
  foreign key(store_id,purchase_id) references public.purchases(store_id,id) on delete restrict;
alter table public.expenses add constraint expenses_supplier_same_store_fk
  foreign key(store_id,supplier_id) references public.suppliers(store_id,id) on delete restrict;
alter table public.sales drop constraint if exists sales_invoice_number_key;
alter table public.purchases drop constraint if exists purchases_invoice_number_key;
create unique index sales_store_invoice_number_key on public.sales(store_id,invoice_number);
create unique index purchases_store_invoice_number_key on public.purchases(store_id,invoice_number);
drop index if exists public.products_sku_unique;
create unique index products_store_sku_unique on public.products(store_id,pg_catalog.lower(pg_catalog.btrim(sku)))
  where sku is not null and pg_catalog.length(pg_catalog.btrim(sku)) > 0;
create index sales_store_branch_created_idx on public.sales(store_id,branch_id,created_at desc);
create index purchases_store_branch_created_idx on public.purchases(store_id,branch_id,created_at desc);
create index payments_store_branch_created_idx on public.payments(store_id,branch_id,created_at desc);
create index expenses_store_branch_created_idx on public.expenses(store_id,branch_id,created_at desc);

create table public.branch_inventory (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  store_id uuid not null, branch_id uuid not null, product_id text not null,
  quantity integer not null default 0 check(quantity between 0 and 100000000),
  updated_at timestamptz not null default pg_catalog.now(),
  unique(store_id,branch_id,product_id),
  foreign key(store_id,branch_id) references public.store_branches(store_id,id) on delete cascade,
  foreign key(store_id,product_id) references public.products(store_id,id) on delete cascade
);
create table public.stock_movements (
  id uuid primary key default pg_catalog.gen_random_uuid(), store_id uuid not null,
  branch_id uuid not null, product_id text not null,
  source_type text not null check(source_type in ('adjustment','sale','purchase','return','transfer')),
  source_id text not null, source_line integer not null default 0,
  quantity_change integer not null check(quantity_change <> 0),
  actor_id uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default pg_catalog.now(),
  unique(store_id,branch_id,source_type,source_id,source_line),
  foreign key(store_id,branch_id) references public.store_branches(store_id,id) on delete restrict,
  foreign key(store_id,product_id) references public.products(store_id,id) on delete restrict
);
create index stock_movements_product_history_idx on public.stock_movements(store_id,branch_id,product_id,created_at desc);
create table public.store_audit_log (
  id bigint generated always as identity primary key,
  store_id uuid not null references public.stores(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete set null,
  action text not null, entity_type text not null, entity_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default pg_catalog.now()
);
create index store_audit_recent_idx on public.store_audit_log(store_id,created_at desc);

create or replace function public.is_store_member(p_store_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists(select 1 from public.store_memberships m where m.store_id=p_store_id
    and m.user_id=(select auth.uid()) and m.status='active');
$function$;
create or replace function public.has_store_permission(p_store_id uuid,p_permission text)
returns boolean language plpgsql stable security definer set search_path = ''
as $function$
declare v_role text; v_allowed boolean;
begin
  if (select auth.uid()) is null then return false; end if;
  select m.role into v_role from public.store_memberships m join public.stores s on s.id=m.store_id
    where m.store_id=p_store_id and m.user_id=(select auth.uid()) and m.status='active' and s.status='active';
  if not found then return false; end if;
  if v_role='owner' then return true; end if;
  select o.allowed into v_allowed from public.member_permission_overrides o
    where o.store_id=p_store_id and o.user_id=(select auth.uid()) and o.permission_key=p_permission;
  if found then return v_allowed; end if;
  return exists(select 1 from public.role_permissions rp where rp.role=v_role and rp.permission_key=p_permission);
end;
$function$;
create or replace function public.has_branch_access(p_store_id uuid,p_branch_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists(select 1 from public.store_branches b join public.store_memberships m on m.store_id=b.store_id
    where b.store_id=p_store_id and b.id=p_branch_id and b.is_active and m.user_id=(select auth.uid())
    and m.status='active' and (m.all_branches or exists(select 1 from public.member_branch_access a
      where a.store_id=m.store_id and a.user_id=m.user_id and a.branch_id=b.id)));
$function$;
create or replace function public.assert_store_access(p_store_id uuid,p_branch_id uuid,p_permission text)
returns void language plpgsql stable security definer set search_path = ''
as $function$
begin
  if not public.has_store_permission(p_store_id,p_permission) then
    raise exception 'Store permission denied' using errcode='42501';
  end if;
  if p_branch_id is not null and not public.has_branch_access(p_store_id,p_branch_id) then
    raise exception 'Branch permission denied' using errcode='42501';
  end if;
end;
$function$;

create or replace function public.apply_tenant_context()
returns trigger language plpgsql set search_path = ''
as $function$
declare v_store uuid; v_branch uuid; v_row jsonb;
begin
  v_store := nullif(pg_catalog.current_setting('app.current_store_id',true),'')::uuid;
  v_branch := nullif(pg_catalog.current_setting('app.current_branch_id',true),'')::uuid;
  v_row := pg_catalog.to_jsonb(new);
  if tg_op='UPDATE' and (pg_catalog.to_jsonb(old)->>'store_id') is distinct from (v_row->>'store_id') then
    raise exception 'A record cannot move between stores' using errcode='42501';
  end if;
  if v_store is not null then
    if v_row->>'store_id' is null then
      v_row := pg_catalog.jsonb_set(v_row,'{store_id}',pg_catalog.to_jsonb(v_store));
    elsif (v_row->>'store_id')::uuid is distinct from v_store then
      raise exception 'Tenant context mismatch' using errcode='42501';
    end if;
  end if;
  if v_row->>'store_id' is null then raise exception 'store_id is required' using errcode='23502'; end if;
  if v_row ? 'branch_id' then
    if v_branch is not null then
      if v_row->>'branch_id' is null then
        v_row := pg_catalog.jsonb_set(v_row,'{branch_id}',pg_catalog.to_jsonb(v_branch));
      elsif (v_row->>'branch_id')::uuid is distinct from v_branch then
        raise exception 'Branch context mismatch' using errcode='42501';
      end if;
    end if;
    if v_row->>'branch_id' is null or not exists(select 1 from public.store_branches b
      where b.store_id=(v_row->>'store_id')::uuid and b.id=(v_row->>'branch_id')::uuid) then
      raise exception 'A branch belonging to this store is required' using errcode='23503';
    end if;
  end if;
  new := pg_catalog.jsonb_populate_record(new,v_row);
  return new;
end;
$function$;
create trigger categories_tenant_context before insert or update on public.categories for each row execute function public.apply_tenant_context();
create trigger products_tenant_context before insert or update on public.products for each row execute function public.apply_tenant_context();
create trigger customers_tenant_context before insert or update on public.customers for each row execute function public.apply_tenant_context();
create trigger suppliers_tenant_context before insert or update on public.suppliers for each row execute function public.apply_tenant_context();
create trigger sales_tenant_context before insert or update on public.sales for each row execute function public.apply_tenant_context();
create trigger sale_items_tenant_context before insert or update on public.sale_items for each row execute function public.apply_tenant_context();
create trigger purchases_tenant_context before insert or update on public.purchases for each row execute function public.apply_tenant_context();
create trigger purchase_items_tenant_context before insert or update on public.purchase_items for each row execute function public.apply_tenant_context();
create trigger payments_tenant_context before insert or update on public.payments for each row execute function public.apply_tenant_context();
create trigger expenses_tenant_context before insert or update on public.expenses for each row execute function public.apply_tenant_context();
create trigger sync_receipts_tenant_context before insert or update on public.sync_operation_receipts for each row execute function public.apply_tenant_context();

create or replace function public.create_store(p_store_name text)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare v_store uuid; v_branch uuid; v_name text;
begin
  if (select auth.uid()) is null then raise exception 'Authentication required' using errcode='42501'; end if;
  v_name := nullif(pg_catalog.btrim(p_store_name),'');
  if v_name is null or pg_catalog.length(v_name)>120 then raise exception 'Invalid store name' using errcode='22023'; end if;
  insert into public.stores(name,created_by) values(v_name,(select auth.uid())) returning id into v_store;
  insert into public.store_branches(store_id,name) values(v_store,'الفرع الرئيسي') returning id into v_branch;
  insert into public.store_memberships(store_id,user_id,role,all_branches,created_by)
    values(v_store,(select auth.uid()),'owner',true,(select auth.uid()));
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(v_store,(select auth.uid()),'store.created','store',v_store::text);
  return v_store;
end;
$function$;
create or replace function public.handle_new_auth_user()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare v_name text; v_store uuid; v_branch uuid;
begin
  insert into public.profiles(id,full_name,phone) values(new.id,
    coalesce(new.raw_user_meta_data->>'full_name',new.raw_user_meta_data->>'name'),
    coalesce(new.phone,new.raw_user_meta_data->>'phone'))
  on conflict(id) do update set full_name=excluded.full_name,phone=excluded.phone;
  v_name := nullif(pg_catalog.btrim(new.raw_user_meta_data->>'store_name'),'');
  if v_name is not null and pg_catalog.length(v_name)<=120 then
    -- Serialize repeated delivery for this auth user. The auth.users trigger
    -- normally runs once, but the idempotency guard also covers retries.
    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended(new.id::text,0)
    );
    select s.id into v_store
      from public.stores s
      where s.created_by=new.id
      order by s.created_at,s.id
      limit 1
      for update;

    if v_store is null then
      insert into public.stores(name,created_by)
        values(v_name,new.id) returning id into v_store;
      insert into public.store_branches(store_id,name)
        values(v_store,'الفرع الرئيسي') returning id into v_branch;
      insert into public.store_memberships(store_id,user_id,role,all_branches,created_by)
        values(v_store,new.id,'owner',true,new.id);
      insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
        values(v_store,new.id,'store.created','store',v_store::text);
    else
      -- Never claim an old store or restore permissions during a retry. A
      -- partially provisioned existing store is an invariant violation; fail
      -- the auth transaction so it can be reviewed instead of creating a
      -- second store or silently granting owner access.
      if not exists (
           select 1 from public.store_memberships m
           where m.store_id=v_store and m.user_id=new.id
         ) or not exists (
           select 1 from public.store_branches b
           where b.store_id=v_store and b.is_active
         ) then
        raise exception 'Existing signup store provisioning is incomplete for user %',new.id
          using errcode='23514';
      end if;
    end if;
  end if;
  return new;
end;
$function$;

-- Replace only the legacy policies declared by migration 000. Stop on any
-- additional policy so a pre-existing policy is never silently discarded.
do $drop_policies$
declare p record;
begin
  if exists (
    with expected(tablename,policyname,cmd,qual,with_check) as (
      values
        ('categories','categories_shared','ALL',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)'),
        ('products','products_shared_read','SELECT',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',null),
        ('customers','customers_shared','ALL',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)'),
        ('suppliers','suppliers_shared','ALL',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)'),
        ('sales','sales_shared_read','SELECT',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',null),
        ('sale_items','sale_items_shared_read','SELECT',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',null),
        ('purchases','purchases_shared_read','SELECT',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',null),
        ('purchase_items','purchase_items_shared_read','SELECT',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',null),
        ('payments','payments_shared_read','SELECT',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',null),
        ('expenses','expenses_shared_read','SELECT',
         '(( SELECT auth.uid() AS uid) IS NOT NULL)',null)
    )
    select 1
    from pg_catalog.pg_policies actual
    left join expected
      on expected.tablename=actual.tablename::text
     and expected.policyname=actual.policyname::text
    where actual.schemaname='public'
      and actual.tablename in ('categories','products','customers','suppliers',
        'sales','sale_items','purchases','purchase_items','payments','expenses',
        'sync_operation_receipts')
      and (
        expected.policyname is null
        or actual.permissive<>'PERMISSIVE'
        or actual.roles<>array['authenticated'::name]
        or actual.cmd<>expected.cmd
        or pg_catalog.regexp_replace(pg_catalog.lower(coalesce(actual.qual,'')),
          '[[:space:]]','','g')<>
          pg_catalog.regexp_replace(pg_catalog.lower(coalesce(expected.qual,'')),
          '[[:space:]]','','g')
        or pg_catalog.regexp_replace(pg_catalog.lower(coalesce(actual.with_check,'')),
          '[[:space:]]','','g')<>
          pg_catalog.regexp_replace(pg_catalog.lower(coalesce(expected.with_check,'')),
          '[[:space:]]','','g')
      )
  ) then
    raise exception 'Tenant migration stopped: a legacy-table RLS policy differs from the expected baseline; review it before changing RLS.';
  end if;
  for p in select schemaname,tablename,policyname from pg_catalog.pg_policies
    where schemaname='public'
      and tablename in ('categories','products','customers','suppliers','sales',
        'sale_items','purchases','purchase_items','payments','expenses',
        'sync_operation_receipts')
  loop execute pg_catalog.format('drop policy %I on %I.%I',p.policyname,p.schemaname,p.tablename); end loop;
end;
$drop_policies$;

alter table public.platform_owners enable row level security;
alter table public.stores enable row level security;
alter table public.store_branches enable row level security;
alter table public.store_memberships enable row level security;
alter table public.member_branch_access enable row level security;
alter table public.permission_catalog enable row level security;
alter table public.role_permissions enable row level security;
alter table public.member_permission_overrides enable row level security;
alter table public.branch_inventory enable row level security;
alter table public.stock_movements enable row level security;
alter table public.store_audit_log enable row level security;
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.customers enable row level security;
alter table public.suppliers enable row level security;
alter table public.sales enable row level security;
alter table public.sale_items enable row level security;
alter table public.purchases enable row level security;
alter table public.purchase_items enable row level security;
alter table public.payments enable row level security;
alter table public.expenses enable row level security;
alter table public.sync_operation_receipts enable row level security;

revoke all on public.platform_owners,public.stores,public.store_branches,public.store_memberships,
 public.member_branch_access,public.permission_catalog,public.role_permissions,public.member_permission_overrides,
 public.branch_inventory,public.stock_movements,public.store_audit_log,public.categories,public.products,
 public.customers,public.suppliers,public.sales,public.sale_items,public.purchases,public.purchase_items,
 public.payments,public.expenses,public.sync_operation_receipts from public,anon,authenticated;
grant usage on schema public to authenticated;
grant select on public.platform_owners,public.stores,public.store_branches,public.store_memberships,
 public.member_branch_access,public.permission_catalog,public.role_permissions,public.member_permission_overrides,
 public.branch_inventory,public.stock_movements,public.store_audit_log,public.categories,public.products,
 public.customers,public.suppliers,public.sales,public.sale_items,public.purchases,public.purchase_items,
 public.payments,public.expenses to authenticated;
grant insert,update on public.categories,public.products,public.customers,public.suppliers to authenticated;

create policy platform_owner_self_read on public.platform_owners for select to authenticated using(user_id=(select auth.uid()));
create policy stores_member_read on public.stores for select to authenticated using(public.is_store_member(id));
create policy branches_member_read on public.store_branches for select to authenticated
 using(public.is_store_member(store_id) and public.has_store_permission(store_id,'branches.read'));
create policy memberships_scoped_read on public.store_memberships for select to authenticated
 using(user_id=(select auth.uid()) or public.has_store_permission(store_id,'staff.read'));
create policy branch_access_scoped_read on public.member_branch_access for select to authenticated
 using(user_id=(select auth.uid()) or public.has_store_permission(store_id,'staff.read'));
create policy permission_catalog_member_read on public.permission_catalog for select to authenticated
 using(exists(select 1 from public.store_memberships m where m.user_id=(select auth.uid()) and m.status='active'));
create policy role_permissions_member_read on public.role_permissions for select to authenticated
 using(exists(select 1 from public.store_memberships m where m.user_id=(select auth.uid()) and m.status='active'));
create policy member_overrides_scoped_read on public.member_permission_overrides for select to authenticated
 using(user_id=(select auth.uid()) or public.has_store_permission(store_id,'staff.read'));
create policy branch_inventory_read on public.branch_inventory for select to authenticated
 using(public.has_store_permission(store_id,'inventory.read') and public.has_branch_access(store_id,branch_id));
create policy stock_movements_read on public.stock_movements for select to authenticated
 using(public.has_store_permission(store_id,'inventory.read') and public.has_branch_access(store_id,branch_id));
create policy store_audit_read on public.store_audit_log for select to authenticated
 using(public.has_store_permission(store_id,'audit.read'));
create policy categories_read on public.categories for select to authenticated using(public.has_store_permission(store_id,'catalog.read'));
create policy categories_write on public.categories for all to authenticated
 using(public.has_store_permission(store_id,'catalog.write')) with check(public.has_store_permission(store_id,'catalog.write'));
create policy products_read on public.products for select to authenticated using(public.has_store_permission(store_id,'catalog.read'));
create policy products_write on public.products for all to authenticated
 using(public.has_store_permission(store_id,'catalog.write')) with check(public.has_store_permission(store_id,'catalog.write'));
create policy customers_read on public.customers for select to authenticated using(public.has_store_permission(store_id,'customers.read'));
create policy customers_write on public.customers for all to authenticated
 using(public.has_store_permission(store_id,'customers.write')) with check(public.has_store_permission(store_id,'customers.write'));
create policy suppliers_read on public.suppliers for select to authenticated using(public.has_store_permission(store_id,'suppliers.read'));
create policy suppliers_write on public.suppliers for all to authenticated
 using(public.has_store_permission(store_id,'suppliers.write')) with check(public.has_store_permission(store_id,'suppliers.write'));
create policy sales_branch_read on public.sales for select to authenticated
 using(public.has_store_permission(store_id,'sales.read') and public.has_branch_access(store_id,branch_id));
create policy sale_items_branch_read on public.sale_items for select to authenticated
 using(public.has_store_permission(store_id,'sales.read') and public.has_branch_access(store_id,branch_id));
create policy purchases_branch_read on public.purchases for select to authenticated
 using(public.has_store_permission(store_id,'purchases.read') and public.has_branch_access(store_id,branch_id));
create policy purchase_items_branch_read on public.purchase_items for select to authenticated
 using(public.has_store_permission(store_id,'purchases.read') and public.has_branch_access(store_id,branch_id));
create policy payments_branch_read on public.payments for select to authenticated
 using(public.has_store_permission(store_id,'payments.read') and public.has_branch_access(store_id,branch_id));
create policy expenses_branch_read on public.expenses for select to authenticated
 using(public.has_store_permission(store_id,'expenses.read') and public.has_branch_access(store_id,branch_id));
create policy sync_receipts_never_read on public.sync_operation_receipts for select to authenticated using(false);

-- Only the new context-validating RPCs may call these privileged functions.
revoke all on function public.sync_product(jsonb),public.sync_stock_adjustment(text,text,integer),
 public.sync_sale(jsonb),public.sync_purchase(jsonb),public.sync_payment(jsonb),
 public.sync_expense(jsonb),public.soft_delete_record(text,text) from public,anon,authenticated;
revoke all on function public.is_store_member(uuid),public.has_store_permission(uuid,text),
 public.has_branch_access(uuid,uuid),public.assert_store_access(uuid,uuid,text),
 public.apply_tenant_context() from public,anon;
revoke all on function public.create_store(text) from public,anon;
grant execute on function public.is_store_member(uuid),public.has_store_permission(uuid,text),
 public.has_branch_access(uuid,uuid) to authenticated;
grant execute on function public.create_store(text) to authenticated;
grant select,update(full_name,phone) on public.profiles to authenticated;

commit;

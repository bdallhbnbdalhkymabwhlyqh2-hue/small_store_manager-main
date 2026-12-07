create extension if not exists pgtap with schema extensions;

begin;
set local search_path = public, extensions;
select plan(13);

insert into auth.users(
  id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at
)
values
  ('70000000-0000-4000-8000-000000000007','authenticated','authenticated',
   'signup-owner@example.test','',pg_catalog.now(),'{}'::jsonb,
   '{"full_name":"Signup Owner","store_name":"Provisioning Test"}'::jsonb,
   pg_catalog.now(),pg_catalog.now()),
  ('80000000-0000-4000-8000-000000000008','authenticated','authenticated',
   'signup-outsider@example.test','',pg_catalog.now(),'{}'::jsonb,
   '{"full_name":"Signup Outsider"}'::jsonb,
   pg_catalog.now(),pg_catalog.now()),
  ('90000000-0000-4000-8000-000000000009','authenticated','authenticated',
   'signup-rollback@example.test','',pg_catalog.now(),'{}'::jsonb,
   '{"full_name":"Signup Rollback"}'::jsonb,
   pg_catalog.now(),pg_catalog.now());

create temporary table signup_trigger_retry(
  id uuid,
  raw_user_meta_data jsonb,
  phone text
);
create trigger signup_trigger_retry_after_insert
  after insert on pg_temp.signup_trigger_retry
  for each row execute function public.handle_new_auth_user();

create temporary table signup_atomicity_probe(
  id uuid,
  raw_user_meta_data jsonb,
  phone text
);
create function pg_temp.fail_after_signup_provisioning()
returns trigger language plpgsql
as $function$
begin
  raise exception 'test failure after signup provisioning';
end;
$function$;
create trigger a_provision_before_test_failure
  after insert on pg_temp.signup_atomicity_probe
  for each row execute function public.handle_new_auth_user();
create trigger z_fail_after_provisioning
  after insert on pg_temp.signup_atomicity_probe
  for each row execute function pg_temp.fail_after_signup_provisioning();

create temporary table signup_store_fixture(store_id uuid not null);
insert into pg_temp.signup_store_fixture(store_id)
select id from public.stores
where created_by='70000000-0000-4000-8000-000000000007';
grant insert on pg_temp.signup_trigger_retry,pg_temp.signup_atomicity_probe
  to authenticated;
grant select on pg_temp.signup_store_fixture to authenticated;

set local role authenticated;
select pg_catalog.set_config(
  'request.jwt.claim.sub','70000000-0000-4000-8000-000000000007',true
);

select is(
  (select count(*)::integer from public.stores
   where created_by='70000000-0000-4000-8000-000000000007'),
  1,'auth signup provisions exactly one store'
);
select is(
  (select count(*)::integer from public.store_branches b
   join public.stores s on s.id=b.store_id
   where s.created_by='70000000-0000-4000-8000-000000000007' and b.is_active),
  1,'auth signup provisions exactly one active primary branch'
);
select is(
  (select count(*)::integer from public.store_memberships m
   join public.stores s on s.id=m.store_id
   where s.created_by='70000000-0000-4000-8000-000000000007'
     and m.user_id='70000000-0000-4000-8000-000000000007'
     and m.role='owner' and m.status='active' and m.all_branches),
  1,'signup user receives one active all-branches owner membership'
);
select is(
  (select b.name from public.store_branches b
   join public.stores s on s.id=b.store_id
   where s.created_by='70000000-0000-4000-8000-000000000007' and b.is_active),
  U&'\0627\0644\0641\0631\0639 \0627\0644\0631\0626\064a\0633\064a',
  'primary branch name remains correct Arabic text'
);

-- Simulate a repeated delivery of the trigger for the same auth user.
-- This exercises the function's idempotency guard without changing auth.users.
insert into pg_temp.signup_trigger_retry(id,raw_user_meta_data,phone)
values(
  '70000000-0000-4000-8000-000000000007',
  '{"full_name":"Signup Owner","store_name":"Provisioning Test"}'::jsonb,
  null
);

select is(
  (select count(*)::integer from public.stores
   where created_by='70000000-0000-4000-8000-000000000007'),
  1,'replayed trigger does not create a duplicate store'
);
select is(
  (select count(*)::integer from public.store_branches b
   join public.stores s on s.id=b.store_id
   where s.created_by='70000000-0000-4000-8000-000000000007'),
  1,'replayed trigger does not create a duplicate branch'
);
select is(
  (select count(*)::integer from public.store_memberships m
   join public.stores s on s.id=m.store_id
   where s.created_by='70000000-0000-4000-8000-000000000007'
     and m.user_id='70000000-0000-4000-8000-000000000007'
     and m.role='owner' and m.status='active' and m.all_branches),
  1,'replayed trigger does not duplicate or rewrite membership'
);

select pg_catalog.set_config(
  'request.jwt.claim.sub','80000000-0000-4000-8000-000000000008',true
);
select is(
  public.is_store_member((
    select store_id from pg_temp.signup_store_fixture
  )),
  false,'unrelated authenticated user is not a member of the signup store'
);
select is(
  (select count(*)::integer from public.stores
   where id=(select store_id from pg_temp.signup_store_fixture)),
  0,'unrelated authenticated user cannot read the signup store'
);

select throws_ok(
  $$insert into pg_temp.signup_atomicity_probe(id,raw_user_meta_data,phone)
    values('90000000-0000-4000-8000-000000000009',
      '{"full_name":"Signup Rollback","store_name":"Rollback Test"}'::jsonb,null)$$,
  'P0001','test failure after signup provisioning',
  'a failure after provisioning aborts the signup statement'
);
select is(
  (select count(*)::integer from public.stores
   where created_by='90000000-0000-4000-8000-000000000009'),
  0,'failed signup leaves no partial store'
);
select is(
  (select count(*)::integer from public.store_branches b
   join public.stores s on s.id=b.store_id
   where s.created_by='90000000-0000-4000-8000-000000000009'),
  0,'failed signup leaves no partial branch'
);
select is(
  (select count(*)::integer from public.store_memberships m
   where m.user_id='90000000-0000-4000-8000-000000000009'),
  0,'failed signup leaves no partial owner membership'
);

select * from finish();
rollback;

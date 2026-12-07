begin;

create table public.platform_settings (
  setting_key text primary key,
  setting_value jsonb not null,
  updated_by uuid not null references auth.users(id) on delete restrict,
  updated_at timestamptz not null default pg_catalog.now()
);
create table public.platform_audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid not null references auth.users(id) on delete restrict,
  action text not null,
  store_id uuid references public.stores(id) on delete set null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default pg_catalog.now()
);
create index platform_audit_recent_idx on public.platform_audit_log(created_at desc);

create table public.store_invitations (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  email text not null check(email=pg_catalog.lower(pg_catalog.btrim(email))),
  role text not null check(role in ('admin','manager','cashier','accountant','inventory_manager','viewer')),
  all_branches boolean not null default false,
  token_hash text not null unique,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default pg_catalog.now(),
  unique(store_id,id)
);
create index store_invitations_pending_idx
  on public.store_invitations(store_id,email,expires_at) where used_at is null;
create table public.store_invitation_branches (
  store_id uuid not null,
  invitation_id uuid not null,
  branch_id uuid not null,
  primary key(store_id,invitation_id,branch_id),
  foreign key(store_id,invitation_id) references public.store_invitations(store_id,id) on delete cascade,
  foreign key(store_id,branch_id) references public.store_branches(store_id,id) on delete cascade
);

alter table public.platform_settings enable row level security;
alter table public.platform_audit_log enable row level security;
alter table public.store_invitations enable row level security;
alter table public.store_invitation_branches enable row level security;
revoke all on public.platform_settings,public.platform_audit_log,public.store_invitations,
  public.store_invitation_branches from public,anon,authenticated;
grant select on public.platform_audit_log,public.store_invitations,public.store_invitation_branches to authenticated;
create policy platform_audit_owner_read on public.platform_audit_log for select to authenticated
  using(exists(select 1 from public.platform_owners o where o.user_id=(select auth.uid())));
create policy platform_settings_owner_read on public.platform_settings for select to authenticated
  using(exists(select 1 from public.platform_owners o where o.user_id=(select auth.uid())));
create policy invitations_staff_read on public.store_invitations for select to authenticated
  using(public.has_store_permission(store_id,'staff.read'));
create policy invitation_branches_staff_read on public.store_invitation_branches for select to authenticated
  using(public.has_store_permission(store_id,'staff.read'));

create or replace function public.is_platform_owner()
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists(select 1 from public.platform_owners o where o.user_id=(select auth.uid()));
$function$;

create or replace function public.platform_list_stores()
returns table(store_id uuid,store_name text,status text,created_at timestamptz,owner_user_id uuid,owner_email text)
language plpgsql stable security definer set search_path = ''
as $function$
begin
  if not public.is_platform_owner() then
    raise exception 'Platform permission denied' using errcode='42501';
  end if;
  return query select s.id,s.name,s.status,s.created_at,m.user_id,u.email::text
    from public.stores s
    left join public.store_memberships m on m.store_id=s.id and m.role='owner' and m.status='active'
    left join auth.users u on u.id=m.user_id
    order by s.created_at desc,s.id;
end;
$function$;

create or replace function public.platform_set_store_status(p_store_id uuid,p_status text)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_old_status text;
begin
  if not public.is_platform_owner() then
    raise exception 'Platform permission denied' using errcode='42501';
  end if;
  if p_status not in ('active','suspended','closed') then
    raise exception 'Invalid store status' using errcode='22023';
  end if;
  select s.status into v_old_status from public.stores s where s.id=p_store_id for update;
  if not found then raise exception 'Store not found' using errcode='P0002'; end if;
  update public.stores set status=p_status,updated_at=pg_catalog.now() where id=p_store_id;
  insert into public.platform_audit_log(actor_id,action,store_id,details)
    values((select auth.uid()),'store.status_changed',p_store_id,
      pg_catalog.jsonb_build_object('previous_status',v_old_status,'new_status',p_status));
end;
$function$;

create or replace function public.platform_set_setting(p_key text,p_value jsonb)
returns void language plpgsql security definer set search_path = ''
as $function$
begin
  if not public.is_platform_owner() then
    raise exception 'Platform permission denied' using errcode='42501';
  end if;
  if nullif(pg_catalog.btrim(p_key),'') is null or pg_catalog.length(p_key)>120 or p_value is null then
    raise exception 'Invalid platform setting' using errcode='22023';
  end if;
  insert into public.platform_settings(setting_key,setting_value,updated_by)
    values(p_key,p_value,(select auth.uid()))
    on conflict(setting_key) do update set setting_value=excluded.setting_value,
      updated_by=excluded.updated_by,updated_at=pg_catalog.now();
  insert into public.platform_audit_log(actor_id,action,details)
    values((select auth.uid()),'platform.setting_changed',pg_catalog.jsonb_build_object('key',p_key));
end;
$function$;

create or replace function public.create_store_branch(p_store_id uuid,p_name text)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare v_branch_id uuid; v_name text;
begin
  perform public.assert_store_access(p_store_id,null,'branches.manage');
  v_name:=nullif(pg_catalog.btrim(p_name),'');
  if v_name is null or pg_catalog.length(v_name)>120 then
    raise exception 'Branch name must contain 1 to 120 characters' using errcode='22023';
  end if;
  insert into public.store_branches(store_id,name) values(p_store_id,v_name) returning id into v_branch_id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(p_store_id,(select auth.uid()),'branch.created','branch',v_branch_id::text);
  return v_branch_id;
end;
$function$;

create or replace function public._can_delegate_role(p_store_id uuid,p_role text)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select p_role <> 'owner'
    and not exists(
      select 1 from public.role_permissions rp
      where rp.role=p_role and not public.has_store_permission(p_store_id,rp.permission_key)
    );
$function$;

create or replace function public.create_store_invitation(
  p_store_id uuid,p_email text,p_role text,p_branch_ids uuid[],p_all_branches boolean default false
)
returns text language plpgsql security definer set search_path = ''
as $function$
declare
  v_email text; v_token text; v_id uuid; v_actor_all boolean;
begin
  perform public.assert_store_access(p_store_id,null,'staff.manage');
  v_email:=pg_catalog.lower(pg_catalog.btrim(p_email));
  if v_email is null or pg_catalog.length(v_email)>320 or pg_catalog.strpos(v_email, '@')<2 then
    raise exception 'Valid email is required' using errcode='22023';
  end if;
  if not public._can_delegate_role(p_store_id,p_role) then
    raise exception 'You cannot grant this role or its permissions' using errcode='42501';
  end if;
  select m.all_branches into v_actor_all from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=(select auth.uid()) and m.status='active';
  if p_all_branches and not coalesce(v_actor_all,false) then
    raise exception 'Cannot grant access to every branch' using errcode='42501';
  end if;
  if not p_all_branches and coalesce(pg_catalog.cardinality(p_branch_ids),0)=0 then
    raise exception 'At least one permitted branch is required' using errcode='22023';
  end if;
  if not p_all_branches and exists(
    select 1 from pg_catalog.unnest(p_branch_ids) as b(id)
    where not public.has_branch_access(p_store_id,b.id)
  ) then
    raise exception 'Invitation includes a branch outside your scope' using errcode='42501';
  end if;
  if exists(select 1 from public.store_memberships m join auth.users u on u.id=m.user_id
    where m.store_id=p_store_id and m.status='active' and pg_catalog.lower(u.email)=v_email) then
    raise exception 'This email already belongs to the store' using errcode='23505';
  end if;
  update public.store_invitations set used_at=pg_catalog.now()
    where store_id=p_store_id and email=v_email and used_at is null;
  v_token:=pg_catalog.gen_random_uuid()::text;
  insert into public.store_invitations(store_id,email,role,all_branches,token_hash,expires_at,created_by)
    values(p_store_id,v_email,p_role,p_all_branches,pg_catalog.md5(v_token),
      pg_catalog.now()+interval '7 days',(select auth.uid())) returning id into v_id;
  if not p_all_branches then
    insert into public.store_invitation_branches(store_id,invitation_id,branch_id)
      select p_store_id,v_id,b.id from pg_catalog.unnest(p_branch_ids) as b(id);
  end if;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'staff.invited','invitation',v_id::text,
      pg_catalog.jsonb_build_object('email',v_email,'role',p_role));
  return v_token;
end;
$function$;

create or replace function public.accept_store_invitation(p_token text)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare v_inv public.store_invitations%rowtype; v_email text; v_user_email text;
begin
  if (select auth.uid()) is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_token is null or pg_catalog.length(p_token)>80 then raise exception 'Invalid invitation' using errcode='22023'; end if;
  select pg_catalog.lower(u.email) into v_user_email from auth.users u where u.id=(select auth.uid());
  select i.* into v_inv from public.store_invitations i
    where i.token_hash=pg_catalog.md5(p_token) and i.used_at is null and i.expires_at>pg_catalog.now()
    for update;
  if not found or v_inv.email is distinct from v_user_email then
    raise exception 'Invitation is invalid, expired, or belongs to another account' using errcode='42501';
  end if;
  if exists(select 1 from public.store_memberships m where m.store_id=v_inv.store_id and m.user_id=(select auth.uid())) then
    raise exception 'Account already has a membership in this store' using errcode='23505';
  end if;
  insert into public.store_memberships(store_id,user_id,role,status,all_branches,created_by)
    values(v_inv.store_id,(select auth.uid()),v_inv.role,'active',v_inv.all_branches,v_inv.created_by);
  if not v_inv.all_branches then
    insert into public.member_branch_access(store_id,user_id,branch_id)
      select v_inv.store_id,(select auth.uid()),ib.branch_id
      from public.store_invitation_branches ib where ib.store_id=v_inv.store_id and ib.invitation_id=v_inv.id;
  end if;
  update public.store_invitations set used_at=pg_catalog.now() where id=v_inv.id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(v_inv.store_id,(select auth.uid()),'staff.joined','membership',(select auth.uid())::text);
  return v_inv.store_id;
end;
$function$;

create or replace function public.set_store_member_role(p_store_id uuid,p_user_id uuid,p_role text)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_current_role text;
begin
  perform public.assert_store_access(p_store_id,null,'staff.manage');
  if p_user_id=(select auth.uid()) or p_role='owner' or p_role not in
    ('admin','manager','cashier','accountant','inventory_manager','viewer') then
    raise exception 'Invalid member role change' using errcode='42501';
  end if;
  select m.role into v_current_role from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=p_user_id and m.status='active' for update;
  if not found or v_current_role='owner' then raise exception 'Member cannot be changed' using errcode='42501'; end if;
  if not public._can_delegate_role(p_store_id,p_role) then
    raise exception 'You cannot grant this role or its permissions' using errcode='42501';
  end if;
  update public.store_memberships set role=p_role where store_id=p_store_id and user_id=p_user_id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'staff.role_changed','membership',p_user_id::text,
      pg_catalog.jsonb_build_object('previous_role',v_current_role,'new_role',p_role));
end;
$function$;

create or replace function public.set_member_permission_override(
  p_store_id uuid,p_user_id uuid,p_permission_key text,p_allowed boolean
)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_role text;
begin
  perform public.assert_store_access(p_store_id,null,'staff.manage');
  if p_user_id=(select auth.uid()) then raise exception 'Cannot change your own permissions' using errcode='42501'; end if;
  select m.role into v_role from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=p_user_id and m.status='active' for update;
  if not found or v_role='owner' or not exists(select 1 from public.permission_catalog p where p.permission_key=p_permission_key) then
    raise exception 'Member or permission not found' using errcode='22023';
  end if;
  if p_allowed and not public.has_store_permission(p_store_id,p_permission_key) then
    raise exception 'Cannot grant a permission you do not have' using errcode='42501';
  end if;
  insert into public.member_permission_overrides(store_id,user_id,permission_key,allowed,created_by)
    values(p_store_id,p_user_id,p_permission_key,p_allowed,(select auth.uid()))
    on conflict(store_id,user_id,permission_key) do update set allowed=excluded.allowed,
      created_by=excluded.created_by,created_at=pg_catalog.now();
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'staff.permission_changed','membership',p_user_id::text,
      pg_catalog.jsonb_build_object('permission',p_permission_key,'allowed',p_allowed));
end;
$function$;

create or replace function public.revoke_store_member(p_store_id uuid,p_user_id uuid)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_role text;
begin
  perform public.assert_store_access(p_store_id,null,'staff.manage');
  if p_user_id=(select auth.uid()) then raise exception 'Cannot revoke your own membership' using errcode='42501'; end if;
  select m.role into v_role from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=p_user_id and m.status='active' for update;
  if not found or v_role='owner' then raise exception 'Member cannot be revoked' using errcode='42501'; end if;
  update public.store_memberships set status='revoked' where store_id=p_store_id and user_id=p_user_id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(p_store_id,(select auth.uid()),'staff.revoked','membership',p_user_id::text);
end;
$function$;

create or replace function public.set_member_branches(
  p_store_id uuid,p_user_id uuid,p_branch_ids uuid[],p_all_branches boolean default false
)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_actor_all boolean; v_target_role text;
begin
  perform public.assert_store_access(p_store_id,null,'staff.manage');
  if p_user_id=(select auth.uid()) then raise exception 'Cannot change your own branch scope' using errcode='42501'; end if;
  select m.role into v_target_role from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=p_user_id and m.status='active' for update;
  if not found or v_target_role='owner' then raise exception 'Member branch scope cannot be changed' using errcode='42501'; end if;
  select m.all_branches into v_actor_all from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=(select auth.uid()) and m.status='active';
  if p_all_branches and not coalesce(v_actor_all,false) then
    raise exception 'Cannot grant access to every branch' using errcode='42501';
  end if;
  if not p_all_branches and exists(select 1 from pg_catalog.unnest(coalesce(p_branch_ids,'{}'::uuid[])) b(id)
    where not public.has_branch_access(p_store_id,b.id)) then
    raise exception 'Branch is outside your scope' using errcode='42501';
  end if;
  update public.store_memberships set all_branches=p_all_branches
    where store_id=p_store_id and user_id=p_user_id;
  delete from public.member_branch_access where store_id=p_store_id and user_id=p_user_id;
  if not p_all_branches then
    insert into public.member_branch_access(store_id,user_id,branch_id)
      select p_store_id,p_user_id,b.id from pg_catalog.unnest(coalesce(p_branch_ids,'{}'::uuid[])) b(id);
  end if;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'staff.branches_changed','membership',p_user_id::text,
      pg_catalog.jsonb_build_object('all_branches',p_all_branches,'branch_count',coalesce(pg_catalog.cardinality(p_branch_ids),0)));
end;
$function$;

create or replace function public.archive_store_branch(p_store_id uuid,p_branch_id uuid)
returns void language plpgsql security definer set search_path = ''
as $function$
begin
  perform public.assert_store_access(p_store_id,null,'branches.manage');
  if not exists(select 1 from public.store_branches b where b.store_id=p_store_id and b.id=p_branch_id and b.is_active) then
    raise exception 'Branch not found' using errcode='P0002';
  end if;
  if (select count(*) from public.store_branches b where b.store_id=p_store_id and b.is_active)<=1 then
    raise exception 'A store must keep at least one active branch' using errcode='22023';
  end if;
  update public.store_branches set is_active=false where store_id=p_store_id and id=p_branch_id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(p_store_id,(select auth.uid()),'branch.archived','branch',p_branch_id::text);
end;
$function$;

revoke all on function public.is_platform_owner(),public._can_delegate_role(uuid,text) from public,anon,authenticated;
revoke all on function public.platform_list_stores(),public.platform_set_store_status(uuid,text),
  public.platform_set_setting(text,jsonb),public.create_store_branch(uuid,text),
  public.create_store_invitation(uuid,text,text,uuid[],boolean),public.accept_store_invitation(text),
  public.set_store_member_role(uuid,uuid,text),public.set_member_permission_override(uuid,uuid,text,boolean),
  public.revoke_store_member(uuid,uuid),public.set_member_branches(uuid,uuid,uuid[],boolean),
  public.archive_store_branch(uuid,uuid) from public,anon;
grant execute on function public.is_platform_owner() to authenticated;
grant execute on function public.platform_list_stores(),public.platform_set_store_status(uuid,text),
  public.platform_set_setting(text,jsonb),public.create_store_branch(uuid,text),
  public.create_store_invitation(uuid,text,text,uuid[],boolean),public.accept_store_invitation(text),
  public.set_store_member_role(uuid,uuid,text),public.set_member_permission_override(uuid,uuid,text,boolean),
  public.revoke_store_member(uuid,uuid),public.set_member_branches(uuid,uuid,uuid[],boolean),
  public.archive_store_branch(uuid,uuid) to authenticated;

commit;

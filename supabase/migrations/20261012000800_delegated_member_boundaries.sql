begin;

create or replace function public._can_manage_member(p_store_id uuid,p_user_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists(
    select 1 from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=p_user_id
      and m.status='active' and m.role<>'owner'
      and public._can_delegate_role(p_store_id,m.role)
      and not exists(
        select 1 from public.member_permission_overrides o
        where o.store_id=m.store_id and o.user_id=m.user_id and o.allowed
          and not public.has_store_permission(p_store_id,o.permission_key)
      )
  );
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
  if not found or not public._can_manage_member(p_store_id,p_user_id) then
    raise exception 'Member permissions exceed your management scope' using errcode='42501';
  end if;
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
  if p_user_id=(select auth.uid()) then
    raise exception 'Cannot change your own permissions' using errcode='42501';
  end if;
  select m.role into v_role from public.store_memberships m
    where m.store_id=p_store_id and m.user_id=p_user_id and m.status='active' for update;
  if not found or not public._can_manage_member(p_store_id,p_user_id)
     or not exists(select 1 from public.permission_catalog p where p.permission_key=p_permission_key) then
    raise exception 'Member or permission is outside your management scope' using errcode='42501';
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

create or replace function public.clear_member_permission_override(
  p_store_id uuid,p_user_id uuid,p_permission_key text
)
returns void language plpgsql security definer set search_path = ''
as $function$
begin
  perform public.assert_store_access(p_store_id,null,'staff.manage');
  if p_user_id=(select auth.uid()) or not public._can_manage_member(p_store_id,p_user_id) then
    raise exception 'Member permissions exceed your management scope' using errcode='42501';
  end if;
  delete from public.member_permission_overrides
    where store_id=p_store_id and user_id=p_user_id and permission_key=p_permission_key;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'staff.permission_inherited','membership',p_user_id::text,
      pg_catalog.jsonb_build_object('permission',p_permission_key));
end;
$function$;

create or replace function public.revoke_store_member(p_store_id uuid,p_user_id uuid)
returns void language plpgsql security definer set search_path = ''
as $function$
begin
  perform public.assert_store_access(p_store_id,null,'staff.manage');
  if p_user_id=(select auth.uid()) or not public._can_manage_member(p_store_id,p_user_id) then
    raise exception 'Member permissions exceed your management scope' using errcode='42501';
  end if;
  update public.store_memberships set status='revoked'
    where store_id=p_store_id and user_id=p_user_id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(p_store_id,(select auth.uid()),'staff.revoked','membership',p_user_id::text);
end;
$function$;

create or replace function public.set_member_branches(
  p_store_id uuid,p_user_id uuid,p_branch_ids uuid[],p_all_branches boolean default false
)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_actor_all boolean;
begin
  perform public.assert_store_access(p_store_id,null,'staff.manage');
  if p_user_id=(select auth.uid()) or not public._can_manage_member(p_store_id,p_user_id) then
    raise exception 'Member permissions exceed your management scope' using errcode='42501';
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
  ) then raise exception 'Branch is outside your scope' using errcode='42501'; end if;
  update public.store_memberships set all_branches=p_all_branches
    where store_id=p_store_id and user_id=p_user_id;
  delete from public.member_branch_access where store_id=p_store_id and user_id=p_user_id;
  if not p_all_branches then
    insert into public.member_branch_access(store_id,user_id,branch_id)
      select p_store_id,p_user_id,b.id from pg_catalog.unnest(p_branch_ids) as b(id);
  end if;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'staff.branches_changed','membership',p_user_id::text,
      pg_catalog.jsonb_build_object('all_branches',p_all_branches,'branch_count',pg_catalog.cardinality(p_branch_ids)));
end;
$function$;

revoke all on function public._can_manage_member(uuid,uuid) from public,anon,authenticated;

commit;

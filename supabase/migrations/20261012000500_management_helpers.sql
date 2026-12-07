begin;

create or replace function public.clear_member_permission_override(
  p_store_id uuid,p_user_id uuid,p_permission_key text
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
  if not found or v_role='owner' then
    raise exception 'Member cannot be changed' using errcode='42501';
  end if;
  delete from public.member_permission_overrides
    where store_id=p_store_id and user_id=p_user_id and permission_key=p_permission_key;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id,details)
    values(p_store_id,(select auth.uid()),'staff.permission_inherited','membership',p_user_id::text,
      pg_catalog.jsonb_build_object('permission',p_permission_key));
end;
$function$;

create or replace function public.platform_get_settings()
returns table(setting_key text,setting_value jsonb,updated_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $function$
begin
  if not public.is_platform_owner() then
    raise exception 'Platform permission denied' using errcode='42501';
  end if;
  return query select p.setting_key,p.setting_value,p.updated_at
    from public.platform_settings p order by p.setting_key;
end;
$function$;

revoke all on function public.clear_member_permission_override(uuid,uuid,text),
  public.platform_get_settings() from public,anon,authenticated;
grant execute on function public.clear_member_permission_override(uuid,uuid,text),
  public.platform_get_settings() to authenticated;

commit;

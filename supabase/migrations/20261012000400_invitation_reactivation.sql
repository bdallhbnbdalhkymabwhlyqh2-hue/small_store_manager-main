begin;

create or replace function public.accept_store_invitation(p_token text)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare
  v_inv public.store_invitations%rowtype;
  v_user_email text;
  v_membership_status text;
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required' using errcode='42501';
  end if;
  if p_token is null or pg_catalog.length(p_token)>80 then
    raise exception 'Invalid invitation' using errcode='22023';
  end if;
  select pg_catalog.lower(u.email) into v_user_email
    from auth.users u where u.id=(select auth.uid());
  select i.* into v_inv from public.store_invitations i
    where i.token_hash=pg_catalog.md5(p_token)
      and i.used_at is null and i.expires_at>pg_catalog.now()
    for update;
  if not found or v_inv.email is distinct from v_user_email then
    raise exception 'Invitation is invalid, expired, or belongs to another account'
      using errcode='42501';
  end if;

  select m.status into v_membership_status
    from public.store_memberships m
    where m.store_id=v_inv.store_id and m.user_id=(select auth.uid())
    for update;
  if found and v_membership_status<>'revoked' then
    raise exception 'Account already has a non-revoked membership in this store'
      using errcode='23505';
  end if;
  if v_membership_status='revoked' then
    delete from public.member_branch_access
      where store_id=v_inv.store_id and user_id=(select auth.uid());
    delete from public.member_permission_overrides
      where store_id=v_inv.store_id and user_id=(select auth.uid());
  end if;

  insert into public.store_memberships(store_id,user_id,role,status,all_branches,created_by)
    values(v_inv.store_id,(select auth.uid()),v_inv.role,'active',v_inv.all_branches,v_inv.created_by)
    on conflict(store_id,user_id) do update set role=excluded.role,status='active',
      all_branches=excluded.all_branches,created_by=excluded.created_by,created_at=pg_catalog.now();
  if not v_inv.all_branches then
    insert into public.member_branch_access(store_id,user_id,branch_id)
      select v_inv.store_id,(select auth.uid()),ib.branch_id
      from public.store_invitation_branches ib
      where ib.store_id=v_inv.store_id and ib.invitation_id=v_inv.id;
  end if;
  update public.store_invitations set used_at=pg_catalog.now() where id=v_inv.id;
  insert into public.store_audit_log(store_id,actor_id,action,entity_type,entity_id)
    values(v_inv.store_id,(select auth.uid()),'staff.joined','membership',(select auth.uid())::text);
  return v_inv.store_id;
end;
$function$;

revoke all on function public.accept_store_invitation(text) from public,anon;
grant execute on function public.accept_store_invitation(text) to authenticated;

commit;

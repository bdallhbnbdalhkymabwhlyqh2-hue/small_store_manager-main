begin;

create or replace function public.staff_list_members(p_store_id uuid)
returns table(
  user_id uuid,email text,role text,status text,all_branches boolean,created_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $function$
begin
  perform public.assert_store_access(p_store_id,null,'staff.read');
  return query select m.user_id,pg_catalog.lower(u.email)::text,m.role,m.status,
      m.all_branches,m.created_at
    from public.store_memberships m
    join auth.users u on u.id=m.user_id
    where m.store_id=p_store_id
    order by case when m.role='owner' then 0 else 1 end,m.created_at,m.user_id;
end;
$function$;

revoke all on function public.staff_list_members(uuid) from public,anon,authenticated;
grant execute on function public.staff_list_members(uuid) to authenticated;

commit;

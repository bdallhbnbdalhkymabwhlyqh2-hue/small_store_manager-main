begin;

-- Managers can administer staff and branches only within their existing
-- permission and branch scope. _can_delegate_role prevents permission growth.
insert into public.role_permissions(role,permission_key) values
  ('manager','staff.manage'),
  ('manager','branches.manage')
on conflict do nothing;

commit;

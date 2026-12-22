-- Admin-only directory for member details, including Auth email.
create or replace function public.chogame_admin_list_members()
returns table (
  user_id uuid,
  email text,
  full_name text,
  phone text,
  zalo_phone text,
  bank_name text,
  bank_account text,
  bank_holder text,
  role text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.chogame_is_admin() then
    raise exception 'Không có quyền quản trị.';
  end if;

  return query
  select
    p.id,
    u.email::text,
    p.full_name,
    p.phone,
    p.zalo_phone,
    p.bank_name,
    p.bank_account,
    p.bank_holder,
    p.role,
    p.created_at
  from public.profiles p
  left join auth.users u on u.id = p.id
  order by p.created_at desc;
end;
$$;

revoke all on function public.chogame_admin_list_members() from public, anon;
grant execute on function public.chogame_admin_list_members() to authenticated;

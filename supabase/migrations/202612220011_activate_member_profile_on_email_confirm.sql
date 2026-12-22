-- Create a member profile only when the email is confirmed.
-- Existing pending test accounts remain visible in the Admin directory with
-- an explicit pending-confirmation status, but cannot sign in to the app.
create or replace function public.chogame_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.email_confirmed_at is not null then
    insert into public.profiles (id, full_name, role)
    values (
      new.id,
      coalesce(new.raw_user_meta_data ->> 'full_name', ''),
      'user'
    )
    on conflict (id) do nothing;
  end if;
  return new;
end;
$$;

drop trigger if exists chogame_on_auth_user_created on auth.users;
drop trigger if exists chogame_on_auth_user_confirmed on auth.users;
create trigger chogame_on_auth_user_confirmed
after insert or update of email_confirmed_at on auth.users
for each row execute function public.chogame_handle_new_user();

revoke all on function public.chogame_handle_new_user() from public, anon, authenticated;

-- Rebuild the Admin-only member directory from Auth users so pending signups
-- can be shown as pending even before a public profile is created.
drop function if exists public.chogame_admin_list_members();
create function public.chogame_admin_list_members()
returns table (
  user_id uuid,
  email text,
  email_confirmed_at timestamptz,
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
    u.id,
    u.email::text,
    u.email_confirmed_at,
    p.full_name,
    p.phone,
    p.zalo_phone,
    p.bank_name,
    p.bank_account,
    p.bank_holder,
    coalesce(p.role, 'pending')::text,
    u.created_at
  from auth.users u
  left join public.profiles p on p.id = u.id
  order by u.created_at desc;
end;
$$;

revoke all on function public.chogame_admin_list_members() from public, anon;
grant execute on function public.chogame_admin_list_members() to authenticated;

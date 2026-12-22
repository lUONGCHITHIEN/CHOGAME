-- Ensure every newly registered Auth user has an ordinary member profile.
-- User-provided metadata is used only as a display name; role is always hard-coded user.
create or replace function public.chogame_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    'user'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists chogame_on_auth_user_created on auth.users;
create trigger chogame_on_auth_user_created
after insert on auth.users
for each row execute function public.chogame_handle_new_user();

-- Backfill any existing Auth accounts that are missing profiles without
-- modifying any existing member or administrator roles.
insert into public.profiles (id, full_name, role)
select
  u.id,
  coalesce(u.raw_user_meta_data ->> 'full_name', ''),
  'user'
from auth.users u
left join public.profiles p on p.id = u.id
where p.id is null
on conflict (id) do nothing;

-- These functions are trigger-only. They are not intended to be callable
-- through Supabase's public Data API as RPC endpoints.
revoke all on function public.chogame_handle_new_user() from public, anon, authenticated;
revoke all on function public.chogame_validate_product_images() from public, anon, authenticated;
revoke all on function public.chogame_guard_product_update() from public, anon, authenticated;
revoke all on function public.chogame_protect_profile_role() from public, anon, authenticated;

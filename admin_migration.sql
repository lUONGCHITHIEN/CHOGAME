-- CHOGAME: migration bổ sung cho trang /admin
-- Chạy trong Supabase SQL Editor sau khi xác nhận các bảng hiện tại đúng cấu trúc.
-- Không chứa khóa bí mật. Không tự cấp quyền admin cho bất kỳ tài khoản nào.

-- Chặn người dùng tự nâng role khi tự cập nhật hồ sơ.
create or replace function public.chogame_guard_profile_role()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if coalesce(new.role, 'user') <> 'user'
       and not exists (
         select 1 from public.profiles p
         where p.id = auth.uid() and p.role = 'admin'
       ) then
      raise exception 'Không được tự cấp quyền quản trị';
    end if;
  elsif new.role is distinct from old.role then
    if not exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'admin'
    ) then
      raise exception 'Không được tự thay đổi quyền tài khoản';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists chogame_guard_profile_role on public.profiles;
create trigger chogame_guard_profile_role
before insert or update of role on public.profiles
for each row execute function public.chogame_guard_profile_role();

-- Admin có thể xem toàn bộ hồ sơ thành viên (không cấp quyền cho user thường).
drop policy if exists "Admin read all profiles CHOGAME" on public.profiles;
create policy "Admin read all profiles CHOGAME"
on public.profiles for select to authenticated
using (public.is_admin());

-- Các bảng products/orders/transactions cần có chính sách admin tương ứng.
-- Trang quản trị chỉ thao tác được nếu các chính sách admin hiện có trong dự án
-- cho phép SELECT/UPDATE trên các bảng này. Không tự thay đổi các chính sách đó.

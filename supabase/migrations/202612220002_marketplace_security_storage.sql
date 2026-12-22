-- CHOGAME marketplace security and seller asset workflow
-- Prevent privilege escalation and seller-side moderation bypass.
-- Create the public product image bucket with owner-scoped uploads.

-- Sellers may hide a listing; restoring it places it back into moderation.
alter table public.products drop constraint if exists products_status_check;
alter table public.products
  add constraint products_status_check
  check (status = any (array['pending','approved','rejected','sold','hidden']::text[]));

create or replace function public.chogame_protect_profile_role()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
begin
  if new.role is distinct from old.role
     and auth.uid() is not null
     and auth.uid() = old.id
     and not coalesce(public.is_admin(), false) then
    raise exception 'Không được tự thay đổi quyền tài khoản.';
  end if;
  return new;
end;
$$;

drop trigger if exists chogame_profiles_protect_role on public.profiles;
create trigger chogame_profiles_protect_role
before update of role on public.profiles
for each row execute function public.chogame_protect_profile_role();

create or replace function public.chogame_guard_product_update()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is not null and not coalesce(public.is_admin(), false) then
    if new.seller_id is distinct from old.seller_id then
      raise exception 'Không được thay đổi người bán của sản phẩm.';
    end if;
    if old.status = 'sold' and new.status is distinct from old.status then
      raise exception 'Sản phẩm đã bán không thể thay đổi trạng thái.';
    end if;
    if new.status not in ('pending','hidden') then
      raise exception 'Người bán không thể tự duyệt hoặc đánh dấu đã bán sản phẩm.';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists chogame_products_guard_update on public.products;
create trigger chogame_products_guard_update
before update on public.products
for each row execute function public.chogame_guard_product_update();

create or replace function public.chogame_hide_product(
  p_product_id uuid,
  p_hide boolean default true
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_product public.products%rowtype;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  select * into v_product from public.products where id = p_product_id for update;
  if not found then raise exception 'Không tìm thấy sản phẩm.'; end if;
  if v_product.seller_id <> v_uid and not public.is_admin() then
    raise exception 'Bạn không có quyền thay đổi sản phẩm này.';
  end if;
  if v_product.status = 'sold' then
    raise exception 'Sản phẩm đã bán không thể ẩn hoặc đăng lại.';
  end if;
  update public.products
    set status = case when coalesce(p_hide,true) then 'hidden' else 'pending' end,
        rejection_reason = case when coalesce(p_hide,true) then rejection_reason else null end
    where id = p_product_id;
end;
$$;

create or replace function public.chogame_update_product(
  p_product_id uuid,
  p_game_name text,
  p_description text,
  p_price bigint
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_product public.products%rowtype;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if nullif(trim(p_game_name),'') is null or length(trim(p_game_name)) > 100 then
    raise exception 'Tên game không hợp lệ.';
  end if;
  if nullif(trim(p_description),'') is null or length(trim(p_description)) < 10 or length(trim(p_description)) > 5000 then
    raise exception 'Mô tả phải từ 10 đến 5.000 ký tự.';
  end if;
  if p_price is null or p_price <= 0 then raise exception 'Giá phải lớn hơn 0.'; end if;

  select * into v_product from public.products where id = p_product_id for update;
  if not found then raise exception 'Không tìm thấy sản phẩm.'; end if;
  if v_product.seller_id <> v_uid and not public.is_admin() then
    raise exception 'Bạn không có quyền sửa sản phẩm này.';
  end if;
  if v_product.status = 'sold' then raise exception 'Sản phẩm đã bán không thể chỉnh sửa.'; end if;

  update public.products
    set game_name = trim(p_game_name),
        description = trim(p_description),
        price = p_price,
        status = 'pending',
        rejection_reason = null
    where id = p_product_id;
end;
$$;

revoke all on function public.chogame_hide_product(uuid,boolean) from public, anon;
revoke all on function public.chogame_update_product(uuid,text,text,bigint) from public, anon;
grant execute on function public.chogame_hide_product(uuid,boolean) to authenticated;
grant execute on function public.chogame_update_product(uuid,text,text,bigint) to authenticated;

-- The product catalog is public, but unpublished products are visible only to
-- their seller and administrators.
drop policy if exists "Public read approved products" on public.products;
create policy "Public read approved products" on public.products
for select to anon using (status = 'approved');

drop policy if exists "Authenticated read products" on public.products;
create policy "Authenticated read products" on public.products
for select to authenticated
using (status = 'approved' or seller_id = auth.uid() or public.is_admin());

-- The app does all paid order creation and settlement through guarded RPCs.
-- Do not permit clients to forge unpaid orders or transaction rows directly.
revoke insert, update, delete on public.orders, public.transactions from anon, authenticated;
grant select on public.orders, public.transactions to authenticated;

-- Remove anonymous access to the boolean admin helper; authenticated policies
-- continue to use it and anonymous catalog reads no longer need it.
revoke all on function public.is_admin() from anon;
grant execute on function public.is_admin() to authenticated;

-- Public product images, with authenticated users restricted to their own folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'product-images',
  'product-images',
  true,
  10485760,
  array['image/jpeg','image/png','image/webp']::text[]
)
on conflict (id) do update
set public = true,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "CHOGAME sellers upload own product images" on storage.objects;
create policy "CHOGAME sellers upload own product images"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'product-images'
  and (storage.foldername(name))[1] = auth.uid()::text
);


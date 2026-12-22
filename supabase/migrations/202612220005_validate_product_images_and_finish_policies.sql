-- Enforce the 5-10 photo listing rule in the database, not only in React.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid='public.products'::regclass
      and conname='products_image_urls_count_check'
  ) then
    alter table public.products
      add constraint products_image_urls_count_check
      check (cardinality(image_urls) between 5 and 10);
  end if;
end;
$$;

create or replace function public.chogame_validate_product_images()
returns trigger
language plpgsql
security definer
set search_path = public, storage, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_path text;
begin
  if new.image_urls is null or cardinality(new.image_urls) < 5 or cardinality(new.image_urls) > 10 then
    raise exception 'Mỗi sản phẩm cần từ 5 đến 10 ảnh.';
  end if;
  if v_uid is null then
    raise exception 'Cần đăng nhập để đăng sản phẩm.';
  end if;
  if new.seller_id <> v_uid and not public.is_admin() then
    raise exception 'Không được đăng sản phẩm thay cho tài khoản khác.';
  end if;
  if not public.is_admin() then
    foreach v_path in array new.image_urls loop
      if v_path is null or (storage.foldername(v_path))[1] <> v_uid::text then
        raise exception 'Ảnh sản phẩm phải thuộc thư mục tải lên của chính tài khoản.';
      end if;
      if not exists (
        select 1 from storage.objects
        where bucket_id='product-images' and name=v_path
      ) then
        raise exception 'Không tìm thấy ảnh đã tải lên: %', v_path;
      end if;
    end loop;
  end if;
  return new;
end;
$$;

drop trigger if exists chogame_products_validate_images on public.products;
create trigger chogame_products_validate_images
before insert on public.products
for each row execute function public.chogame_validate_product_images();

-- Let sellers clean up only their own partially uploaded files on a failed listing.
drop policy if exists "CHOGAME sellers delete own product images" on storage.objects;
create policy "CHOGAME sellers delete own product images"
on storage.objects
for delete
to authenticated
using (
  bucket_id='product-images'
  and (storage.foldername(name))[1]=(select auth.uid())::text
);

-- Consistent one-time evaluation for profile/settings/fee access policies.
drop policy if exists "Users read own profile" on public.profiles;
create policy "Users read own profile" on public.profiles
for select to authenticated
using (id=(select auth.uid()) or (select public.is_admin()));

drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile" on public.profiles
for update to authenticated
using (id=(select auth.uid()) or (select public.is_admin()))
with check (id=(select auth.uid()) or (select public.is_admin()));

drop policy if exists "platform_settings_read_admin" on public.chogame_platform_settings;
create policy "platform_settings_read_admin" on public.chogame_platform_settings
for select to authenticated
using ((select public.chogame_is_admin()));

drop policy if exists "platform_fee_ledger_read_admin" on public.platform_fee_ledger;
create policy "platform_fee_ledger_read_admin" on public.platform_fee_ledger
for select to authenticated
using ((select public.chogame_is_admin()));

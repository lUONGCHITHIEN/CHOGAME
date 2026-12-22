-- Product edits now go only through the owner-checked SECURITY DEFINER RPCs.
-- Admins retain direct moderation/update access.
drop policy if exists "Owners and admins update products" on public.products;
drop policy if exists "Admins update products" on public.products;
create policy "Admins update products" on public.products
for update to authenticated
using ((select public.is_admin()))
with check ((select public.is_admin()));

-- Validate image ownership and existence on every insert/update. Seller update
-- RPCs do not change image_urls, but still recheck the stored paths.
drop trigger if exists chogame_products_validate_images on public.products;
create trigger chogame_products_validate_images
before insert or update on public.products
for each row execute function public.chogame_validate_product_images();

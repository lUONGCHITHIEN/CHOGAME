-- Require listings to be priced at 50,000 VND or higher.
-- Historical products already below the threshold are preserved:
-- they may keep the same legacy price, but cannot be repriced below 50,000 VND.

create or replace function public.chogame_enforce_min_listing_price()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $function$
begin
  if new.price is null or new.price < 50000 then
    if tg_op = 'INSERT' then
      raise exception 'Giá đăng bán tối thiểu là 50.000 VNĐ.';
    elsif new.price is distinct from old.price then
      raise exception 'Giá đăng bán tối thiểu là 50.000 VNĐ. Tin cũ dưới mức này chỉ được giữ nguyên giá hiện tại.';
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists chogame_enforce_min_listing_price on public.products;
create trigger chogame_enforce_min_listing_price
before insert or update of price on public.products
for each row
execute function public.chogame_enforce_min_listing_price();

-- Product prices are VND amounts and must be whole integers.
alter table public.products
  drop constraint if exists products_price_check;

alter table public.products
  add constraint products_price_vnd_integer_check
  check (price > 0 and price = trunc(price));

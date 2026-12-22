-- Give every marketplace order a readable, monotonically increasing
-- reference similar to MD000001-GAME-SLRxxxxxx for support/reconciliation.
create sequence if not exists public.chogame_order_memo_seq
  start with 1 increment by 1 no minvalue no maxvalue cache 1;

create or replace function public.chogame_fill_order_memo()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_game text;
  v_seller uuid;
  v_game_slug text;
  v_number text;
begin
  select game_name,seller_id
  into v_game,v_seller
  from public.products
  where id=new.product_id;

  if found then
    v_number := lpad(nextval('public.chogame_order_memo_seq')::text,6,'0');
    v_game_slug := regexp_replace(
      upper(left(coalesce(v_game,'GAME'),24)),
      '[^A-Z0-9]+',
      '-',
      'g'
    );
    v_game_slug := trim(both '-' from v_game_slug);
    if v_game_slug = '' then v_game_slug := 'GAME'; end if;

    new.order_code := 'MD' || v_number;
    new.transfer_content := 'MD' || v_number || '-' || v_game_slug ||
      '-SLR' || upper(substr(replace(v_seller::text,'-',''),1,6));
  end if;
  return new;
end;
$$;

drop trigger if exists chogame_orders_fill_reference on public.orders;
create trigger chogame_orders_fill_reference
before insert on public.orders
for each row execute function public.chogame_fill_order_memo();

revoke all on function public.chogame_fill_order_memo() from public, anon, authenticated;

-- Include a readable seller name in the order memo, with a safe ASCII fallback.
create or replace function public.chogame_fill_order_memo()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_game text;
  v_seller uuid;
  v_seller_name text;
  v_game_slug text;
  v_seller_slug text;
  v_number text;
begin
  select pr.game_name,pr.seller_id,p.full_name
  into v_game,v_seller,v_seller_name
  from public.products pr
  left join public.profiles p on p.id=pr.seller_id
  where pr.id=new.product_id;

  if found then
    v_number := lpad(nextval('public.chogame_order_memo_seq')::text,6,'0');
    v_game_slug := regexp_replace(
      translate(upper(left(coalesce(v_game,'GAME'),24)),'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ','AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD'),
      '[^A-Z0-9]+','-','g'
    );
    v_game_slug := trim(both '-' from v_game_slug);
    if v_game_slug = '' then v_game_slug := 'GAME'; end if;

    v_seller_slug := regexp_replace(
      translate(upper(left(coalesce(v_seller_name,''),24)),'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ','AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD'),
      '[^A-Z0-9]+','-','g'
    );
    v_seller_slug := trim(both '-' from v_seller_slug);
    if v_seller_slug = '' then
      v_seller_slug := 'SLR' || upper(substr(replace(v_seller::text,'-',''),1,6));
    end if;

    new.order_code := 'MD' || v_number;
    new.transfer_content := 'MD' || v_number || '-' || v_game_slug ||
      '-NG-BAN-' || v_seller_slug;
  end if;
  return new;
end;
$$;

-- No real orders exist yet; reset the sequence so the first live order is MD000001.
select setval(
  'public.chogame_order_memo_seq',
  coalesce((
    select max(substring(order_code from '^MD([0-9]+)$')::bigint)
    from public.orders
    where order_code ~ '^MD[0-9]+$'
  ),0)+1,
  false
);

revoke all on function public.chogame_fill_order_memo() from public, anon, authenticated;

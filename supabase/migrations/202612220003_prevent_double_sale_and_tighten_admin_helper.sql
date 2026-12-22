-- Prevent a listing from being purchased more than once.
-- Refunded listings return to moderation rather than immediately going public.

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
    -- The seller-side RLS policy only permits edits that remain pending.
    -- The SECURITY DEFINER purchase RPC is the only non-admin path that marks sold.
    if new.status not in ('pending','hidden','sold') then
      raise exception 'Người bán không thể tự duyệt hoặc thay đổi trạng thái sản phẩm.';
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.chogame_purchase_product(p_product_id uuid, p_idempotency_key text)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_product public.products%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_order_id uuid;
  v_existing uuid;
  v_price bigint;
  v_fee bigint;
  v_seller_amount bigint;
  v_code text;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if nullif(trim(p_idempotency_key),'') is null then raise exception 'Thiếu mã chống tạo đơn trùng.'; end if;

  select reference_id into v_existing from public.wallet_ledger
    where user_id=v_uid and idempotency_key=trim(p_idempotency_key) and entry_type='purchase_hold';
  if v_existing is not null then return v_existing; end if;

  select * into v_settings from public.chogame_platform_settings where id=1;
  if not coalesce(v_settings.wallet_enabled,false) then
    raise exception 'Thanh toán bằng ví chưa được bật. CHỢGAME cần kết nối và kiểm thử đối tác thanh toán trước.';
  end if;

  select * into v_product from public.products
    where id=p_product_id and status='approved'
    for update;
  if not found then raise exception 'Sản phẩm không còn được bán hoặc chưa được duyệt.'; end if;
  if v_product.seller_id=v_uid then raise exception 'Không thể tự mua sản phẩm của mình.'; end if;

  v_price := round(v_product.price)::bigint;
  if v_price <= 0 or v_product.price <> v_price then raise exception 'Giá sản phẩm không hợp lệ.'; end if;

  insert into public.wallet_accounts(user_id) values(v_uid) on conflict(user_id) do nothing;
  select * into v_wallet from public.wallet_accounts where user_id=v_uid for update;
  if v_wallet.available_balance < v_price then
    raise exception 'Số dư không đủ. Cần đủ % để thanh toán toàn bộ giá niêm yết.', v_price;
  end if;

  -- Lock this listing as sold in the same database transaction as the payment hold.
  -- Any later failure rolls the status change back with the transaction.
  update public.products set status='sold'
    where id=p_product_id and status='approved';
  if not found then raise exception 'Sản phẩm vừa được người khác mua.'; end if;

  update public.wallet_accounts
    set available_balance=available_balance-v_price,
        held_balance=held_balance+v_price,updated_at=now()
    where user_id=v_uid returning * into v_wallet;

  v_code := 'CG-MDH-' || to_char(clock_timestamp(),'YYMMDDHH24MISS') || upper(substr(replace(gen_random_uuid()::text,'-',''),1,4));
  insert into public.orders(order_code,product_id,buyer_id,seller_id,amount,transfer_content,status,paid_confirmed_at)
  values(v_code,v_product.id,v_uid,v_product.seller_id,v_price,replace(v_code,'-',''),'paid_confirmed',now())
  returning id into v_order_id;

  v_fee := round(v_price * coalesce(v_settings.commission_percent,5.00) / 100.0)::bigint;
  v_seller_amount := v_price-v_fee;

  insert into public.order_escrows(order_id,buyer_id,seller_id,gross_amount,commission_percent,commission_amount,seller_amount,status)
  values(v_order_id,v_uid,v_product.seller_id,v_price,v_settings.commission_percent,v_fee,v_seller_amount,'held');

  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_uid,'purchase_hold','hold',v_price,v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,'order',v_order_id,trim(p_idempotency_key),'Thanh toán đủ giá niêm yết; tiền đang được giữ cho đơn hàng');

  return v_order_id;
end;
$$;

create or replace function public.chogame_admin_refund_escrow(p_order_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_e public.order_escrows%rowtype;
  v_buyer public.wallet_accounts%rowtype;
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;

  select * into v_e from public.order_escrows where order_id=p_order_id for update;
  if not found or v_e.status not in ('held','awaiting_admin_release','disputed') then
    raise exception 'Đơn không thể hoàn tiền ở trạng thái hiện tại.';
  end if;

  update public.wallet_accounts
    set held_balance=held_balance-v_e.gross_amount,
        available_balance=available_balance+v_e.gross_amount,
        updated_at=now()
    where user_id=v_e.buyer_id and held_balance>=v_e.gross_amount
    returning * into v_buyer;
  if not found then raise exception 'Số tiền đang giữ không khớp. Cần đối soát.'; end if;

  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_e.buyer_id,'escrow_refund','credit',v_e.gross_amount,v_buyer.available_balance,v_buyer.held_balance,v_buyer.withdrawal_pending_balance,'order',p_order_id,'refund:'||p_order_id,'Hoàn lại tiền đơn hàng: '||left(coalesce(p_note,''),500));

  update public.order_escrows
    set status='refunded',refunded_at=now(),refunded_by=auth.uid(),admin_note=left(coalesce(p_note,''),1000)
    where order_id=p_order_id;
  update public.orders set status='cancelled' where id=p_order_id;
  update public.products set status='pending',rejection_reason=null
    where id=(select product_id from public.orders where id=p_order_id) and status='sold';
end;
$$;

revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;


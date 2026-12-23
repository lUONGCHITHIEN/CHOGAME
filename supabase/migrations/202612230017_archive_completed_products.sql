
-- Keep a durable Admin-only snapshot after a two-sided handover is settled.
ALTER TABLE public.products
  DROP CONSTRAINT IF EXISTS products_status_check;

ALTER TABLE public.products
  ADD CONSTRAINT products_status_check
  CHECK (status = ANY (ARRAY[
    'pending'::text,
    'approved'::text,
    'rejected'::text,
    'sold'::text,
    'hidden'::text,
    'removed'::text,
    'completed'::text
  ]));

CREATE TABLE IF NOT EXISTS public.chogame_completed_products_archive (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE,
  order_code text,
  product_id uuid,
  product_code text,
  game_name text,
  description text,
  price numeric,
  image_urls text[] NOT NULL DEFAULT '{}',
  product_created_at timestamptz,
  buyer_id uuid,
  buyer_name text,
  buyer_email text,
  buyer_phone text,
  seller_id uuid,
  seller_name text,
  seller_email text,
  seller_phone text,
  seller_zalo_phone text,
  order_amount numeric,
  transfer_content text,
  gross_amount bigint,
  commission_percent numeric,
  commission_amount bigint,
  seller_amount bigint,
  completed_at timestamptz NOT NULL DEFAULT now(),
  completed_by uuid
);

CREATE INDEX IF NOT EXISTS chogame_completed_products_archive_completed_at_idx
  ON public.chogame_completed_products_archive (completed_at DESC);

ALTER TABLE public.chogame_completed_products_archive ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.chogame_completed_products_archive FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_completed_products()
RETURNS SETOF public.chogame_completed_products_archive
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền xem hồ sơ sản phẩm đã hoàn tất.';
  END IF;

  RETURN QUERY
    SELECT *
    FROM public.chogame_completed_products_archive
    ORDER BY completed_at DESC
    LIMIT 1000;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_list_completed_products() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_completed_products() TO authenticated;

-- Only Admin can move a sold product into the completed state. Sellers cannot
-- edit, hide, or delete products that are part of a paid or completed order.
CREATE OR REPLACE FUNCTION public.chogame_guard_product_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT COALESCE(public.is_admin(), false) THEN
    IF NEW.seller_id IS DISTINCT FROM OLD.seller_id THEN
      RAISE EXCEPTION 'Không được thay đổi người bán của sản phẩm.';
    END IF;

    IF OLD.status IN ('sold', 'completed') AND NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION 'Sản phẩm đã bán hoặc hoàn tất giao dịch không thể thay đổi trạng thái.';
    END IF;

    IF NEW.status NOT IN ('pending', 'hidden', 'removed', 'sold') THEN
      RAISE EXCEPTION 'Người bán không thể tự duyệt hoặc thay đổi trạng thái sản phẩm.';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_seller_delete_product(p_product_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_product public.products%rowtype;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id = p_product_id
  FOR UPDATE;

  IF NOT FOUND OR v_product.seller_id <> v_uid THEN
    RAISE EXCEPTION 'Không tìm thấy tin đăng hoặc bạn không có quyền xóa.';
  END IF;
  IF v_product.status IN ('sold', 'completed') THEN
    RAISE EXCEPTION 'Tin đã bán hoặc đã hoàn tất giao dịch không thể xóa.';
  END IF;
  IF v_product.status = 'removed' THEN
    RAISE EXCEPTION 'Tin này đã được xóa.';
  END IF;

  UPDATE public.products
  SET status = 'removed',
      deleted_at = now(),
      deleted_by = v_uid,
      deletion_reason = 'Người bán chủ động xóa tin'
  WHERE id = p_product_id;

  INSERT INTO public.chogame_product_moderation_logs(
    product_id, product_code, seller_id, action, reason, actor_id, product_snapshot
  )
  VALUES(
    v_product.id, v_product.product_code, v_product.seller_id,
    'seller_deleted', 'Người bán chủ động xóa tin', v_uid, to_jsonb(v_product)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_admin_remove_product(p_product_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_product public.products%rowtype;
  v_reason text := BTRIM(COALESCE(p_reason, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF char_length(v_reason) < 5 OR char_length(v_reason) > 1000 THEN
    RAISE EXCEPTION 'Lý do xóa phải từ 5 đến 1.000 ký tự.';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id = p_product_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không tìm thấy tin đăng.';
  END IF;
  IF v_product.status IN ('sold', 'completed') THEN
    RAISE EXCEPTION 'Không xóa tin đã bán hoặc hoàn tất; cần tra cứu hồ sơ giao dịch.';
  END IF;
  IF v_product.status = 'removed' THEN
    RAISE EXCEPTION 'Tin này đã được xóa.';
  END IF;

  UPDATE public.products
  SET status = 'removed',
      rejection_reason = v_reason,
      deletion_reason = v_reason,
      deleted_at = now(),
      deleted_by = auth.uid()
  WHERE id = p_product_id;

  INSERT INTO public.chogame_product_moderation_logs(
    product_id, product_code, seller_id, action, reason, actor_id, product_snapshot
  )
  VALUES(
    v_product.id, v_product.product_code, v_product.seller_id,
    'admin_removed', v_reason, auth.uid(), to_jsonb(v_product)
  );

  INSERT INTO public.chogame_notifications(
    recipient_user_id, recipient_role, title, body, notification_type, reference_id
  )
  VALUES(
    v_product.seller_id, 'user', 'Tin đăng đã bị quản trị viên xóa',
    'Tin ' || COALESCE(v_product.product_code, 'sản phẩm') || ' đã bị gỡ khỏi sàn. Lý do: ' || v_reason,
    'product_removed', v_product.id
  );
END;
$function$;

-- The Admin's final release credits the seller's in-app wallet. It is not a
-- bank payout, so the separate automatic-withdrawal provider flag is irrelevant.
-- In the same database transaction, archive product/order/party details and
-- mark the product completed so it can never reappear in the public market.
CREATE OR REPLACE FUNCTION public.chogame_admin_release_escrow(p_order_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_e public.order_escrows%rowtype;
  v_settings public.chogame_platform_settings%rowtype;
  v_buyer public.wallet_accounts%rowtype;
  v_seller public.wallet_accounts%rowtype;
  v_order public.orders%rowtype;
BEGIN
  IF NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  SELECT * INTO v_settings
  FROM public.chogame_platform_settings
  WHERE id = 1;

  IF NOT COALESCE(v_settings.wallet_enabled, false) THEN
    RAISE EXCEPTION 'Thanh toán bằng ví đang tắt; chưa thể quyết toán đơn.';
  END IF;

  SELECT * INTO v_e
  FROM public.order_escrows
  WHERE order_id = p_order_id
  FOR UPDATE;

  IF NOT FOUND
     OR v_e.status <> 'awaiting_admin_release'
     OR NOT v_e.buyer_confirmed
     OR NOT v_e.seller_confirmed THEN
    RAISE EXCEPTION 'Chỉ được hoàn tất khi cả người mua và người bán đã xác nhận bàn giao.';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id = p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order.product_id IS NULL THEN
    RAISE EXCEPTION 'Không tìm thấy đơn hàng hoặc sản phẩm của đơn.';
  END IF;

  INSERT INTO public.wallet_accounts(user_id)
  VALUES (v_e.buyer_id)
  ON CONFLICT(user_id) DO NOTHING;

  INSERT INTO public.wallet_accounts(user_id)
  VALUES (v_e.seller_id)
  ON CONFLICT(user_id) DO NOTHING;

  UPDATE public.wallet_accounts
  SET held_balance = held_balance - v_e.gross_amount,
      updated_at = now()
  WHERE user_id = v_e.buyer_id
    AND held_balance >= v_e.gross_amount
  RETURNING * INTO v_buyer;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Số tiền đang giữ không khớp. Cần đối soát.';
  END IF;

  UPDATE public.wallet_accounts
  SET available_balance = available_balance + v_e.seller_amount,
      updated_at = now()
  WHERE user_id = v_e.seller_id
  RETURNING * INTO v_seller;

  INSERT INTO public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id, idempotency_key, description
  )
  VALUES
    (v_e.buyer_id, 'escrow_release', 'release', v_e.gross_amount,
      v_buyer.available_balance, v_buyer.held_balance, v_buyer.withdrawal_pending_balance,
      'order', p_order_id, 'buyer-release:' || p_order_id, 'Kết thúc khoản tiền đang giữ'),
    (v_e.seller_id, 'escrow_release', 'credit', v_e.seller_amount,
      v_seller.available_balance, v_seller.held_balance, v_seller.withdrawal_pending_balance,
      'order', p_order_id, 'seller-credit:' || p_order_id, 'Tiền bán hàng sau khi trừ phí nền tảng');

  INSERT INTO public.platform_fee_ledger(
    order_id, gross_amount, commission_percent, fee_amount, seller_amount
  )
  VALUES(
    p_order_id, v_e.gross_amount, v_e.commission_percent, v_e.commission_amount, v_e.seller_amount
  )
  ON CONFLICT(order_id) DO NOTHING;

  INSERT INTO public.chogame_completed_products_archive(
    order_id, order_code, product_id, product_code, game_name, description, price,
    image_urls, product_created_at,
    buyer_id, buyer_name, buyer_email, buyer_phone,
    seller_id, seller_name, seller_email, seller_phone, seller_zalo_phone,
    order_amount, transfer_content,
    gross_amount, commission_percent, commission_amount, seller_amount,
    completed_at, completed_by
  )
  SELECT
    o.id, o.order_code, p.id, p.product_code, p.game_name, p.description, p.price,
    COALESCE(p.image_urls, '{}'::text[]), p.created_at,
    o.buyer_id, bp.full_name, bu.email::text, bp.phone,
    o.seller_id, sp.full_name, su.email::text, sp.phone, sp.zalo_phone,
    o.amount, o.transfer_content,
    v_e.gross_amount, v_e.commission_percent, v_e.commission_amount, v_e.seller_amount,
    now(), auth.uid()
  FROM public.orders o
  JOIN public.products p ON p.id = o.product_id
  LEFT JOIN public.profiles bp ON bp.id = o.buyer_id
  LEFT JOIN auth.users bu ON bu.id = o.buyer_id
  LEFT JOIN public.profiles sp ON sp.id = o.seller_id
  LEFT JOIN auth.users su ON su.id = o.seller_id
  WHERE o.id = p_order_id
  ON CONFLICT(order_id) DO NOTHING;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không thể lưu hồ sơ sản phẩm đã hoàn tất; kiểm tra lại dữ liệu sản phẩm.';
  END IF;

  UPDATE public.products
  SET status = 'completed'
  WHERE id = v_order.product_id
    AND status = 'sold';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không thể chuyển tin đăng sang trạng thái đã hoàn tất.';
  END IF;

  UPDATE public.order_escrows
  SET status = 'released',
      released_at = now(),
      released_by = auth.uid()
  WHERE order_id = p_order_id;

  UPDATE public.orders
  SET status = 'completed'
  WHERE id = p_order_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_release_escrow(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_release_escrow(uuid) TO authenticated;

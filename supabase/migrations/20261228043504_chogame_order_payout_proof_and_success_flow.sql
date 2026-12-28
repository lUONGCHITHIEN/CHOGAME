CREATE TABLE IF NOT EXISTS public.chogame_order_payouts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE REFERENCES public.order_escrows(order_id) ON DELETE CASCADE,
  seller_id uuid NOT NULL REFERENCES auth.users(id),
  gross_amount bigint NOT NULL CHECK (gross_amount > 0),
  commission_percent numeric NOT NULL CHECK (commission_percent >= 0 AND commission_percent <= 100),
  commission_amount bigint NOT NULL CHECK (commission_amount >= 0),
  seller_amount bigint NOT NULL CHECK (seller_amount >= 0),
  bank_name text,
  bank_account text,
  bank_holder text,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','paid','cancelled')),
  proof_path text,
  confirmed_by uuid REFERENCES auth.users(id),
  confirmed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.chogame_order_payouts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.chogame_order_payouts FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.chogame_order_payouts TO authenticated;
DROP POLICY IF EXISTS chogame_order_payouts_admin_read ON public.chogame_order_payouts;
CREATE POLICY chogame_order_payouts_admin_read
  ON public.chogame_order_payouts
  FOR SELECT TO authenticated
  USING (public.chogame_is_admin());

CREATE OR REPLACE FUNCTION public.chogame_seed_order_payout()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  INSERT INTO public.chogame_order_payouts (
    order_id, seller_id, gross_amount, commission_percent,
    commission_amount, seller_amount, bank_name, bank_account, bank_holder
  )
  SELECT
    NEW.order_id, NEW.seller_id, NEW.gross_amount, NEW.commission_percent,
    NEW.commission_amount, NEW.seller_amount, p.bank_name, p.bank_account, p.bank_holder
  FROM public.profiles p
  WHERE p.id = NEW.seller_id
  ON CONFLICT (order_id) DO NOTHING;

  IF NOT FOUND THEN
    INSERT INTO public.chogame_order_payouts (
      order_id, seller_id, gross_amount, commission_percent,
      commission_amount, seller_amount
    )
    VALUES (
      NEW.order_id, NEW.seller_id, NEW.gross_amount, NEW.commission_percent,
      NEW.commission_amount, NEW.seller_amount
    )
    ON CONFLICT (order_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS chogame_seed_order_payout_after_escrow ON public.order_escrows;
CREATE TRIGGER chogame_seed_order_payout_after_escrow
AFTER INSERT ON public.order_escrows
FOR EACH ROW
EXECUTE FUNCTION public.chogame_seed_order_payout();

INSERT INTO public.chogame_order_payouts (
  order_id, seller_id, gross_amount, commission_percent,
  commission_amount, seller_amount, bank_name, bank_account, bank_holder
)
SELECT
  e.order_id, e.seller_id, e.gross_amount, e.commission_percent,
  e.commission_amount, e.seller_amount, p.bank_name, p.bank_account, p.bank_holder
FROM public.order_escrows e
LEFT JOIN public.profiles p ON p.id = e.seller_id
ON CONFLICT (order_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.chogame_sync_pending_payout_bank()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.bank_name IS DISTINCT FROM OLD.bank_name
     OR NEW.bank_account IS DISTINCT FROM OLD.bank_account
     OR NEW.bank_holder IS DISTINCT FROM OLD.bank_holder THEN
    UPDATE public.chogame_order_payouts
    SET bank_name = NEW.bank_name,
        bank_account = NEW.bank_account,
        bank_holder = NEW.bank_holder,
        updated_at = now()
    WHERE seller_id = NEW.id
      AND status = 'pending';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS chogame_sync_pending_payout_bank_after_profile ON public.profiles;
CREATE TRIGGER chogame_sync_pending_payout_bank_after_profile
AFTER UPDATE OF bank_name, bank_account, bank_holder ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION public.chogame_sync_pending_payout_bank();

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'chogame-payout-proofs',
  'chogame-payout-proofs',
  false,
  5242880,
  ARRAY['image/jpeg','image/png','image/webp']::text[]
)
ON CONFLICT (id) DO UPDATE
SET public = false,
    file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/jpeg','image/png','image/webp']::text[];

DROP POLICY IF EXISTS chogame_admin_upload_payout_proof ON storage.objects;
CREATE POLICY chogame_admin_upload_payout_proof
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'chogame-payout-proofs' AND public.chogame_is_admin());

DROP POLICY IF EXISTS chogame_admin_read_payout_proof ON storage.objects;
CREATE POLICY chogame_admin_read_payout_proof
  ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'chogame-payout-proofs' AND public.chogame_is_admin());

DROP POLICY IF EXISTS chogame_admin_delete_payout_proof ON storage.objects;
CREATE POLICY chogame_admin_delete_payout_proof
  ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'chogame-payout-proofs' AND public.chogame_is_admin());

CREATE OR REPLACE FUNCTION public.chogame_admin_release_escrow(p_order_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  RAISE EXCEPTION 'Vui lòng dùng quy trình xác nhận chuyển tiền kèm ảnh chứng từ của CHỢGAME.';
END;
$$;
REVOKE ALL ON FUNCTION public.chogame_admin_release_escrow(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.chogame_admin_release_escrow(
  p_order_id uuid,
  p_proof_path text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_e public.order_escrows%rowtype;
  v_payout public.chogame_order_payouts%rowtype;
  v_settings public.chogame_platform_settings%rowtype;
  v_buyer public.wallet_accounts%rowtype;
  v_order public.orders%rowtype;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  IF p_proof_path IS NULL OR btrim(p_proof_path) = '' THEN
    RAISE EXCEPTION 'Phải tải ảnh chứng từ chuyển khoản trước khi xác nhận.';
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
    RAISE EXCEPTION 'Chỉ quyết toán khi cả người mua và người bán đã xác nhận bàn giao.';
  END IF;

  SELECT * INTO v_payout
  FROM public.chogame_order_payouts
  WHERE order_id = p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_payout.status <> 'pending' THEN
    RAISE EXCEPTION 'Khoản chuyển tiền không tồn tại hoặc đã được xử lý.';
  END IF;

  IF v_payout.seller_id <> v_e.seller_id
     OR v_payout.gross_amount <> v_e.gross_amount
     OR v_payout.commission_amount <> v_e.commission_amount
     OR v_payout.seller_amount <> v_e.seller_amount THEN
    RAISE EXCEPTION 'Số liệu chuyển tiền không khớp hồ sơ giữ tiền. Cần đối soát.';
  END IF;

  IF NULLIF(btrim(v_payout.bank_name), '') IS NULL
     OR NULLIF(btrim(v_payout.bank_account), '') IS NULL
     OR NULLIF(btrim(v_payout.bank_holder), '') IS NULL THEN
    RAISE EXCEPTION 'Người bán chưa cập nhật đủ ngân hàng, số tài khoản và tên chủ tài khoản.';
  END IF;

  IF p_proof_path NOT LIKE p_order_id::text || '/%'
     OR p_proof_path !~* '\.(jpg|jpeg|png|webp)$'
     OR NOT EXISTS (
       SELECT 1
       FROM storage.objects so
       WHERE so.bucket_id = 'chogame-payout-proofs'
         AND so.name = p_proof_path
     ) THEN
    RAISE EXCEPTION 'Ảnh chứng từ không hợp lệ hoặc không thuộc đúng đơn hàng.';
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

  UPDATE public.wallet_accounts
  SET held_balance = held_balance - v_e.gross_amount,
      updated_at = now()
  WHERE user_id = v_e.buyer_id
    AND held_balance >= v_e.gross_amount
  RETURNING * INTO v_buyer;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Số tiền đang giữ không khớp. Cần đối soát.';
  END IF;

  INSERT INTO public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id, idempotency_key, description
  )
  VALUES (
    v_e.buyer_id, 'escrow_release', 'release', v_e.gross_amount,
    v_buyer.available_balance, v_buyer.held_balance, v_buyer.withdrawal_pending_balance,
    'order', p_order_id, 'buyer-release:' || p_order_id,
    'CHỢGAME kết thúc khoản tiền giữ sau khi Admin xác nhận chuyển khoản cho người bán'
  );

  INSERT INTO public.platform_fee_ledger(
    order_id, gross_amount, commission_percent, fee_amount, seller_amount
  )
  VALUES (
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

  IF NOT EXISTS (
    SELECT 1 FROM public.chogame_completed_products_archive
    WHERE order_id = p_order_id
  ) THEN
    RAISE EXCEPTION 'Không thể lưu hồ sơ sản phẩm đã hoàn tất; kiểm tra lại dữ liệu sản phẩm.';
  END IF;

  UPDATE public.products
  SET status = 'completed'
  WHERE id = v_order.product_id
    AND status = 'sold';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không thể chuyển tin đăng sang trạng thái đã hoàn tất.';
  END IF;

  UPDATE public.chogame_order_payouts
  SET status = 'paid',
      proof_path = p_proof_path,
      confirmed_by = auth.uid(),
      confirmed_at = now(),
      updated_at = now()
  WHERE order_id = p_order_id
    AND status = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Khoản chuyển đã được xác nhận trước đó hoặc vừa thay đổi.';
  END IF;

  UPDATE public.order_escrows
  SET status = 'released',
      released_at = now(),
      released_by = auth.uid()
  WHERE order_id = p_order_id
    AND status = 'awaiting_admin_release';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Trạng thái giữ tiền đã thay đổi. Không thể chốt quyết toán.';
  END IF;

  UPDATE public.orders
  SET status = 'completed'
  WHERE id = p_order_id;
END;
$$;

REVOKE ALL ON FUNCTION public.chogame_admin_release_escrow(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_release_escrow(uuid, text) TO authenticated;


ALTER TABLE public.order_escrows
  ADD COLUMN IF NOT EXISTS buyer_confirmed_at timestamptz,
  ADD COLUMN IF NOT EXISTS seller_confirmed_at timestamptz;

UPDATE public.order_escrows
SET buyer_confirmed_at = COALESCE(buyer_confirmed_at, created_at),
    seller_confirmed_at = COALESCE(seller_confirmed_at, created_at)
WHERE buyer_confirmed OR seller_confirmed;

CREATE OR REPLACE FUNCTION public.chogame_confirm_order_handover(p_order_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_escrow public.order_escrows%rowtype;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;

  SELECT * INTO v_escrow
  FROM public.order_escrows
  WHERE order_id = p_order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không tìm thấy giao dịch giữ tiền.';
  END IF;

  IF v_escrow.status NOT IN ('held','awaiting_admin_release') THEN
    RAISE EXCEPTION 'Đơn không còn ở trạng thái chờ xác nhận.';
  END IF;

  IF v_escrow.status = 'awaiting_admin_release' THEN
    RETURN v_escrow.status;
  END IF;

  IF v_uid = v_escrow.buyer_id THEN
    UPDATE public.order_escrows
    SET buyer_confirmed = true,
        buyer_confirmed_at = COALESCE(buyer_confirmed_at, now())
    WHERE order_id = p_order_id;
  ELSIF v_uid = v_escrow.seller_id THEN
    UPDATE public.order_escrows
    SET seller_confirmed = true,
        seller_confirmed_at = COALESCE(seller_confirmed_at, now())
    WHERE order_id = p_order_id;
  ELSE
    RAISE EXCEPTION 'Bạn không thuộc đơn hàng này.';
  END IF;

  UPDATE public.order_escrows
  SET status = 'awaiting_admin_release'
  WHERE order_id = p_order_id
    AND buyer_confirmed = true
    AND seller_confirmed = true
    AND status = 'held';

  RETURN (
    SELECT status FROM public.order_escrows WHERE order_id = p_order_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.chogame_confirm_order_handover(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_confirm_order_handover(uuid) TO authenticated;

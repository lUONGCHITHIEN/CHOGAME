-- Refunding an escrow must restore the original approved listing.
-- The item was locked as "sold" only to prevent a second buyer while payment
-- was being held. Refunding returns it to the public marketplace; only the
-- Admin release RPC may move it to "completed" and archive it.
CREATE OR REPLACE FUNCTION public.chogame_admin_refund_escrow(
  p_order_id uuid,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_e public.order_escrows%rowtype;
  v_buyer public.wallet_accounts%rowtype;
  v_order public.orders%rowtype;
BEGIN
  IF NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  SELECT *
  INTO v_e
  FROM public.order_escrows
  WHERE order_id = p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_e.status NOT IN ('held','awaiting_admin_release','disputed') THEN
    RAISE EXCEPTION 'Đơn không thể hoàn tiền ở trạng thái hiện tại.';
  END IF;

  SELECT *
  INTO v_order
  FROM public.orders
  WHERE id = p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order.product_id IS NULL THEN
    RAISE EXCEPTION 'Không tìm thấy đơn hàng hoặc sản phẩm của đơn.';
  END IF;

  UPDATE public.wallet_accounts
  SET held_balance = held_balance - v_e.gross_amount,
      available_balance = available_balance + v_e.gross_amount,
      updated_at = now()
  WHERE user_id = v_e.buyer_id
    AND held_balance >= v_e.gross_amount
  RETURNING * INTO v_buyer;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Số tiền đang giữ không khớp. Cần đối soát.';
  END IF;

  INSERT INTO public.wallet_ledger(
    user_id,entry_type,direction,amount,available_after,held_after,
    withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
  )
  VALUES(
    v_e.buyer_id,'escrow_refund','credit',v_e.gross_amount,
    v_buyer.available_balance,v_buyer.held_balance,
    v_buyer.withdrawal_pending_balance,'order',p_order_id,
    'refund:'||p_order_id,
    'Hoàn lại số dư đơn hàng: '||left(coalesce(p_note,''),500)
  );

  UPDATE public.order_escrows
  SET status = 'refunded',
      refunded_at = now(),
      refunded_by = auth.uid(),
      admin_note = left(coalesce(p_note,''),1000)
  WHERE order_id = p_order_id;

  UPDATE public.orders
  SET status = 'cancelled'
  WHERE id = p_order_id;

  -- Restore the previously approved listing. It must not stay pending/hidden
  -- after a refund, and it must not be hard-deleted.
  UPDATE public.products
  SET status = 'approved',
      rejection_reason = NULL,
      deleted_at = NULL,
      deletion_reason = NULL
  WHERE id = v_order.product_id
    AND status = 'sold';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không thể khôi phục tin đăng về gian hàng. Cần kiểm tra trạng thái sản phẩm.';
  END IF;
END;
$function$;


CREATE OR REPLACE FUNCTION public.chogame_cancel_deposit(p_deposit_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;

  UPDATE public.deposit_requests
  SET status = 'expired',
      admin_note = 'Thành viên đã đóng phiếu để thay đổi số tiền.'
  WHERE id = p_deposit_id
    AND user_id = v_uid
    AND status = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Chỉ có thể đóng phiếu đang chờ thanh toán và chưa báo đã chuyển khoản.';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_cancel_deposit(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_cancel_deposit(uuid) TO authenticated;

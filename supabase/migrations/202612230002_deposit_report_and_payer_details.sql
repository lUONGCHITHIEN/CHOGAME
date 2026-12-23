
ALTER TABLE public.deposit_requests
  ADD COLUMN IF NOT EXISTS payer_full_name text,
  ADD COLUMN IF NOT EXISTS payer_email text,
  ADD COLUMN IF NOT EXISTS payer_phone text,
  ADD COLUMN IF NOT EXISTS reported_at timestamptz;

ALTER TABLE public.deposit_requests
  DROP CONSTRAINT IF EXISTS deposit_requests_status_check;
ALTER TABLE public.deposit_requests
  ADD CONSTRAINT deposit_requests_status_check
  CHECK (status = ANY (ARRAY['pending'::text, 'reported'::text, 'confirmed'::text, 'rejected'::text, 'expired'::text]));

CREATE OR REPLACE FUNCTION public.chogame_request_deposit(p_amount bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_id uuid;
  v_code text;
  v_payer_full_name text;
  v_payer_email text;
  v_payer_phone text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Số tiền nạp phải lớn hơn 0.'; END IF;

  SELECT COALESCE(NULLIF(BTRIM(p.full_name), ''), NULLIF(u.raw_user_meta_data->>'full_name', ''), NULLIF(u.raw_user_meta_data->>'name', '')),
         u.email::text, NULLIF(BTRIM(p.phone), '')
  INTO v_payer_full_name, v_payer_email, v_payer_phone
  FROM auth.users u LEFT JOIN public.profiles p ON p.id = u.id
  WHERE u.id = v_uid;

  IF NULLIF(BTRIM(v_payer_full_name), '') IS NULL THEN
    RAISE EXCEPTION 'Bạn cần cập nhật họ tên trong mục Tài khoản trước khi tạo phiếu nạp.';
  END IF;
  IF NULLIF(BTRIM(v_payer_phone), '') IS NULL THEN
    RAISE EXCEPTION 'Bạn cần cập nhật số điện thoại trong mục Tài khoản trước khi tạo phiếu nạp.';
  END IF;
  IF NULLIF(BTRIM(v_payer_email), '') IS NULL THEN
    RAISE EXCEPTION 'Không lấy được Gmail đăng nhập. Vui lòng đăng nhập lại.';
  END IF;

  SELECT * INTO v_settings FROM public.chogame_platform_settings WHERE id = 1;
  IF COALESCE(v_settings.deposit_provider, '') NOT IN ('sepay', 'manual')
     OR NULLIF(v_settings.deposit_bank_code, '') IS NULL
     OR NULLIF(v_settings.deposit_bank_account, '') IS NULL
     OR NULLIF(v_settings.deposit_account_name, '') IS NULL THEN
    RAISE EXCEPTION 'Admin chưa cấu hình đầy đủ tài khoản nhận tiền.';
  END IF;

  v_code := 'CGN' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
  INSERT INTO public.deposit_requests(
    user_id, amount, provider, status, request_code, transfer_content,
    bank_code, bank_account, account_name, payer_full_name, payer_email, payer_phone
  ) VALUES (
    v_uid, p_amount, 'manual', 'pending', v_code, v_code,
    v_settings.deposit_bank_code, v_settings.deposit_bank_account, v_settings.deposit_account_name,
    v_payer_full_name, v_payer_email, v_payer_phone
  ) RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'id', v_id, 'request_code', v_code, 'transfer_content', v_code,
    'amount', p_amount, 'bank_code', v_settings.deposit_bank_code,
    'bank_account', v_settings.deposit_bank_account, 'account_name', v_settings.deposit_account_name,
    'payer_full_name', v_payer_full_name, 'payer_email', v_payer_email, 'payer_phone', v_payer_phone,
    'status', 'pending', 'confirmation_mode', 'manual'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_report_deposit_paid(p_deposit_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  UPDATE public.deposit_requests
  SET status = 'reported', reported_at = now()
  WHERE id = p_deposit_id AND user_id = v_uid AND status = 'pending';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Phiếu nạp không tồn tại, không thuộc tài khoản này hoặc đã được báo chuyển khoản.';
  END IF;
END;
$function$;

DROP FUNCTION IF EXISTS public.chogame_admin_list_deposits();
CREATE FUNCTION public.chogame_admin_list_deposits()
RETURNS TABLE(
  id uuid, request_code text, transfer_content text, user_id uuid,
  email text, full_name text, phone text, amount bigint, provider text,
  status text, provider_reference text, created_at timestamptz,
  confirmed_at timestamptz, admin_note text, reported_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT d.id, d.request_code, d.transfer_content, d.user_id,
         COALESCE(d.payer_email, u.email::text),
         COALESCE(d.payer_full_name, p.full_name),
         COALESCE(d.payer_phone, p.phone),
         d.amount, d.provider, d.status, d.provider_reference,
         d.created_at, d.confirmed_at, d.admin_note, d.reported_at
  FROM public.deposit_requests d
  LEFT JOIN public.profiles p ON p.id = d.user_id
  LEFT JOIN auth.users u ON u.id = d.user_id
  ORDER BY d.created_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_admin_confirm_deposit(
  p_deposit_id uuid, p_provider_reference text DEFAULT NULL
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.deposit_requests%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_reference text := NULLIF(BTRIM(p_provider_reference), '');
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  SELECT * INTO v_req FROM public.deposit_requests WHERE id = p_deposit_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'reported' THEN
    RAISE EXCEPTION 'Phiếu chưa được thành viên báo đã chuyển khoản hoặc đã được xử lý.';
  END IF;

  INSERT INTO public.wallet_accounts(user_id) VALUES(v_req.user_id)
  ON CONFLICT(user_id) DO NOTHING;
  UPDATE public.wallet_accounts
  SET available_balance = available_balance + v_req.amount, updated_at = now()
  WHERE user_id = v_req.user_id RETURNING * INTO v_wallet;

  INSERT INTO public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id, idempotency_key, description
  ) VALUES (
    v_req.user_id, 'deposit_credit', 'credit', v_req.amount,
    v_wallet.available_balance, v_wallet.held_balance, v_wallet.withdrawal_pending_balance,
    'deposit', v_req.id, 'deposit:' || v_req.id,
    'Nạp tiền đã được Admin đối soát thủ công'
  );

  UPDATE public.deposit_requests
  SET status = 'confirmed', provider_reference = v_reference,
      confirmed_at = now(), confirmed_by = auth.uid()
  WHERE id = p_deposit_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_admin_reject_deposit(p_deposit_id uuid, p_note text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  IF NULLIF(BTRIM(p_note), '') IS NULL THEN RAISE EXCEPTION 'Vui lòng nhập lý do từ chối.'; END IF;
  UPDATE public.deposit_requests
  SET status = 'rejected', admin_note = LEFT(BTRIM(p_note), 1000),
      confirmed_by = auth.uid(), confirmed_at = now()
  WHERE id = p_deposit_id AND status = 'reported';
  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu chưa được báo chuyển khoản hoặc đã được xử lý.'; END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_request_deposit(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_request_deposit(bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_report_deposit_paid(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_report_deposit_paid(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_list_deposits() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_deposits() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_confirm_deposit(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_confirm_deposit(uuid, text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_reject_deposit(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_reject_deposit(uuid, text) TO authenticated;

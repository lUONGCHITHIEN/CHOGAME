
ALTER TABLE public.withdrawal_requests
  ADD COLUMN IF NOT EXISTS approved_at timestamptz,
  ADD COLUMN IF NOT EXISTS approved_by uuid REFERENCES auth.users(id);

ALTER TABLE public.withdrawal_requests
  DROP CONSTRAINT IF EXISTS withdrawal_requests_status_check;
ALTER TABLE public.withdrawal_requests
  ADD CONSTRAINT withdrawal_requests_status_check
  CHECK (status = ANY (ARRAY['pending'::text, 'approved'::text, 'paid'::text, 'rejected'::text]));

-- Members may submit a manual withdrawal request even without a payout gateway.
-- The amount is reserved in withdrawal_pending_balance until Admin pays or rejects it.
CREATE OR REPLACE FUNCTION public.chogame_request_withdrawal(p_amount bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_id uuid;
  v_code text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Số tiền rút phải lớn hơn 0.';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NULLIF(BTRIM(v_profile.bank_name), '') IS NULL
     OR NULLIF(BTRIM(v_profile.bank_account), '') IS NULL
     OR NULLIF(BTRIM(v_profile.bank_holder), '') IS NULL THEN
    RAISE EXCEPTION 'Vui lòng cập nhật đầy đủ ngân hàng, số tài khoản và chủ tài khoản trong Hồ sơ.';
  END IF;

  INSERT INTO public.wallet_accounts(user_id)
  VALUES(v_uid)
  ON CONFLICT(user_id) DO NOTHING;

  UPDATE public.wallet_accounts
  SET available_balance = available_balance - p_amount,
      withdrawal_pending_balance = withdrawal_pending_balance + p_amount,
      updated_at = now()
  WHERE user_id = v_uid
    AND available_balance >= p_amount
  RETURNING * INTO v_wallet;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Số dư khả dụng không đủ.';
  END IF;

  v_code := 'CGR' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));

  INSERT INTO public.withdrawal_requests(
    user_id, amount, bank_name, bank_account, bank_holder,
    payout_provider, request_code, status
  )
  VALUES (
    v_uid, p_amount, v_profile.bank_name, v_profile.bank_account,
    v_profile.bank_holder, 'manual', v_code, 'pending'
  )
  RETURNING id INTO v_id;

  INSERT INTO public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id,
    idempotency_key, description
  )
  VALUES (
    v_uid, 'withdrawal_hold', 'hold', p_amount,
    v_wallet.available_balance, v_wallet.held_balance,
    v_wallet.withdrawal_pending_balance, 'withdrawal', v_id,
    'withdrawal-hold:' || v_id, 'Giữ số dư cho yêu cầu rút ' || v_code
  );

  RETURN jsonb_build_object(
    'id', v_id,
    'request_code', v_code,
    'amount', p_amount,
    'status', 'pending',
    'payout_mode', 'manual_admin_review'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_admin_approve_withdrawal(p_withdrawal_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  UPDATE public.withdrawal_requests
  SET status = 'approved',
      approved_at = now(),
      approved_by = auth.uid(),
      admin_note = NULL
  WHERE id = p_withdrawal_id
    AND status = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Yêu cầu rút không tồn tại hoặc đã được xử lý.';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_admin_complete_withdrawal(
  p_withdrawal_id uuid,
  p_provider_reference text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.withdrawal_requests%rowtype;
  v_wallet public.wallet_accounts%rowtype;
BEGIN
  IF NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF NULLIF(BTRIM(p_provider_reference), '') IS NULL THEN
    RAISE EXCEPTION 'Cần nhập mã tham chiếu giao dịch chuyển khoản thực tế.';
  END IF;

  SELECT * INTO v_req
  FROM public.withdrawal_requests
  WHERE id = p_withdrawal_id
  FOR UPDATE;

  IF NOT FOUND OR v_req.status <> 'approved' THEN
    RAISE EXCEPTION 'Chỉ có thể xác nhận đã chuyển đối với yêu cầu đã được duyệt.';
  END IF;

  UPDATE public.wallet_accounts
  SET withdrawal_pending_balance = withdrawal_pending_balance - v_req.amount,
      updated_at = now()
  WHERE user_id = v_req.user_id
    AND withdrawal_pending_balance >= v_req.amount
  RETURNING * INTO v_wallet;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sổ dư chờ rút không khớp. Cần đối soát.';
  END IF;

  INSERT INTO public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id,
    idempotency_key, description
  )
  VALUES (
    v_req.user_id, 'withdrawal_paid', 'debit', v_req.amount,
    v_wallet.available_balance, v_wallet.held_balance,
    v_wallet.withdrawal_pending_balance, 'withdrawal', v_req.id,
    'withdrawal-paid:' || v_req.id, 'Admin xác nhận đã chuyển khoản ngân hàng'
  );

  UPDATE public.withdrawal_requests
  SET status = 'paid',
      provider_reference = BTRIM(p_provider_reference),
      processed_at = now(),
      processed_by = auth.uid()
  WHERE id = p_withdrawal_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_admin_reject_withdrawal(
  p_withdrawal_id uuid,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.withdrawal_requests%rowtype;
  v_wallet public.wallet_accounts%rowtype;
BEGIN
  IF NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF NULLIF(BTRIM(p_note), '') IS NULL THEN
    RAISE EXCEPTION 'Vui lòng nhập lý do từ chối.';
  END IF;

  SELECT * INTO v_req
  FROM public.withdrawal_requests
  WHERE id = p_withdrawal_id
  FOR UPDATE;

  IF NOT FOUND OR v_req.status NOT IN ('pending', 'approved') THEN
    RAISE EXCEPTION 'Yêu cầu rút không tồn tại hoặc đã được xử lý.';
  END IF;

  UPDATE public.wallet_accounts
  SET withdrawal_pending_balance = withdrawal_pending_balance - v_req.amount,
      available_balance = available_balance + v_req.amount,
      updated_at = now()
  WHERE user_id = v_req.user_id
    AND withdrawal_pending_balance >= v_req.amount
  RETURNING * INTO v_wallet;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sổ dư chờ rút không khớp. Cần đối soát.';
  END IF;

  INSERT INTO public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id,
    idempotency_key, description
  )
  VALUES (
    v_req.user_id, 'withdrawal_refund', 'credit', v_req.amount,
    v_wallet.available_balance, v_wallet.held_balance,
    v_wallet.withdrawal_pending_balance, 'withdrawal', v_req.id,
    'withdrawal-refund:' || v_req.id,
    'Hoàn lại số dư do từ chối yêu cầu rút'
  );

  UPDATE public.withdrawal_requests
  SET status = 'rejected',
      admin_note = LEFT(BTRIM(p_note), 1000),
      processed_at = now(),
      processed_by = auth.uid()
  WHERE id = p_withdrawal_id;
END;
$function$;

DROP FUNCTION IF EXISTS public.chogame_admin_list_withdrawals();
CREATE FUNCTION public.chogame_admin_list_withdrawals()
RETURNS TABLE(
  id uuid,
  request_code text,
  user_id uuid,
  email text,
  full_name text,
  phone text,
  zalo_phone text,
  amount bigint,
  bank_name text,
  bank_account text,
  bank_holder text,
  status text,
  payout_provider text,
  provider_reference text,
  created_at timestamptz,
  processed_at timestamptz,
  admin_note text,
  approved_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  RETURN QUERY
  SELECT
    w.id, w.request_code, w.user_id, u.email::text, p.full_name,
    p.phone, p.zalo_phone, w.amount, w.bank_name, w.bank_account,
    w.bank_holder, w.status, w.payout_provider, w.provider_reference,
    w.created_at, w.processed_at, w.admin_note, w.approved_at
  FROM public.withdrawal_requests w
  LEFT JOIN public.profiles p ON p.id = w.user_id
  LEFT JOIN auth.users u ON u.id = w.user_id
  ORDER BY w.created_at DESC;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_request_withdrawal(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_request_withdrawal(bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_approve_withdrawal(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_approve_withdrawal(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_complete_withdrawal(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_complete_withdrawal(uuid, text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_reject_withdrawal(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_reject_withdrawal(uuid, text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_list_withdrawals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_withdrawals() TO authenticated;

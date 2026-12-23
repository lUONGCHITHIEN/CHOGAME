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

  IF EXISTS (
    SELECT 1 FROM public.chogame_account_penalties
    WHERE user_id=v_uid AND outstanding_amount>0
  ) THEN
    RAISE EXCEPTION 'Tài khoản còn phí giao dịch CHỢGAME chưa thanh toán. Vào Ví để thanh toán phí trước khi rút tiền.';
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

REVOKE ALL ON FUNCTION public.chogame_request_withdrawal(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_request_withdrawal(bigint) TO authenticated;
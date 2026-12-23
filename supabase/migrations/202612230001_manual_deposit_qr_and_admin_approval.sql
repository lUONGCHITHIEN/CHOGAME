-- Manual deposit requests: create a unique transfer code + VietQR bill,
-- while wallet credit remains admin-confirmed until automatic deposits are enabled.
CREATE OR REPLACE FUNCTION public.chogame_request_deposit(p_amount bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_id uuid;
  v_code text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Số tiền nạp phải lớn hơn 0.';
  END IF;

  SELECT * INTO v_settings
  FROM public.chogame_platform_settings
  WHERE id = 1;

  -- Manual mode only needs a configured receiving account. deposits_enabled
  -- remains false so the webhook cannot credit the wallet automatically.
  IF COALESCE(v_settings.deposit_provider, '') NOT IN ('sepay', 'manual')
     OR NULLIF(v_settings.deposit_bank_code, '') IS NULL
     OR NULLIF(v_settings.deposit_bank_account, '') IS NULL
     OR NULLIF(v_settings.deposit_account_name, '') IS NULL THEN
    RAISE EXCEPTION 'Admin chưa cấu hình đầy đủ tài khoản nhận tiền.';
  END IF;

  v_code := 'CGN' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));

  INSERT INTO public.deposit_requests(
    user_id, amount, provider, status, request_code, transfer_content,
    bank_code, bank_account, account_name
  )
  VALUES (
    v_uid, p_amount, 'manual', 'pending', v_code, v_code,
    v_settings.deposit_bank_code, v_settings.deposit_bank_account,
    v_settings.deposit_account_name
  )
  RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'id', v_id,
    'request_code', v_code,
    'transfer_content', v_code,
    'amount', p_amount,
    'bank_code', v_settings.deposit_bank_code,
    'bank_account', v_settings.deposit_bank_account,
    'account_name', v_settings.deposit_account_name,
    'status', 'pending',
    'confirmation_mode', 'manual'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_process_sepay_inbound(p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_settings public.chogame_platform_settings%rowtype;
  v_external_id bigint;
  v_account text;
  v_content text;
  v_amount bigint;
  v_reference text;
  v_code text;
  v_req public.deposit_requests%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_tx_id bigint;
BEGIN
  v_external_id := nullif(p_payload->>'id','')::bigint;
  IF v_external_id IS NULL THEN
    RAISE EXCEPTION 'Thiếu mã giao dịch SePay.';
  END IF;

  IF lower(coalesce(p_payload->>'transferType','')) <> 'in' THEN
    RETURN jsonb_build_object('status','ignored','reason','not_incoming');
  END IF;

  v_account := coalesce(p_payload->>'accountNumber','');
  v_content := upper(coalesce(p_payload->>'content',''));
  v_amount := nullif(p_payload->>'transferAmount','')::bigint;
  v_reference := nullif(p_payload->>'referenceCode','');

  IF v_amount IS NULL OR v_amount <= 0 THEN
    RAISE EXCEPTION 'Số tiền giao dịch không hợp lệ.';
  END IF;

  INSERT INTO public.chogame_bank_transactions(
    sepay_transaction_id, gateway, account_number, transfer_content,
    transfer_amount, transaction_date, reference_code, raw_payload, status
  )
  VALUES (
    v_external_id, left(coalesce(p_payload->>'gateway',''),80), v_account,
    left(coalesce(p_payload->>'content',''),500), v_amount,
    nullif(p_payload->>'transactionDate','')::timestamp at time zone 'Asia/Ho_Chi_Minh',
    v_reference, p_payload, 'unmatched'
  )
  ON CONFLICT (sepay_transaction_id) DO NOTHING;

  GET DIAGNOSTICS v_tx_id = ROW_COUNT;
  IF v_tx_id = 0 THEN
    RETURN jsonb_build_object('status','duplicate');
  END IF;

  SELECT * INTO v_settings
  FROM public.chogame_platform_settings
  WHERE id = 1;

  IF v_account <> coalesce(v_settings.deposit_bank_account,'') THEN
    UPDATE public.chogame_bank_transactions
    SET status='account_mismatch', processed_at=now()
    WHERE sepay_transaction_id=v_external_id;
    RETURN jsonb_build_object('status','account_mismatch');
  END IF;

  v_code := coalesce(
    nullif(p_payload->>'code',''),
    substring(v_content from '(CGN[A-Z0-9]{10})')
  );

  SELECT * INTO v_req
  FROM public.deposit_requests
  WHERE status='pending'
    AND request_code=v_code
    AND transfer_content=v_code
  ORDER BY created_at DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    UPDATE public.chogame_bank_transactions
    SET status='unmatched', processed_at=now()
    WHERE sepay_transaction_id=v_external_id;
    RETURN jsonb_build_object('status','unmatched');
  END IF;

  IF v_req.amount <> v_amount THEN
    UPDATE public.chogame_bank_transactions
    SET status='amount_mismatch', deposit_id=v_req.id, processed_at=now()
    WHERE sepay_transaction_id=v_external_id;
    RETURN jsonb_build_object('status','amount_mismatch');
  END IF;

  -- Manual mode: record the matched bank event for audit, but do not credit.
  -- An Admin must verify the bank statement and run the confirm-deposit action.
  IF NOT coalesce(v_settings.deposits_enabled,false) THEN
    UPDATE public.chogame_bank_transactions
    SET status='manual_review', deposit_id=v_req.id, processed_at=now()
    WHERE sepay_transaction_id=v_external_id;
    RETURN jsonb_build_object('status','manual_review','deposit_id',v_req.id);
  END IF;

  INSERT INTO public.wallet_accounts(user_id)
  VALUES(v_req.user_id)
  ON CONFLICT(user_id) DO NOTHING;

  UPDATE public.wallet_accounts
  SET available_balance=available_balance+v_req.amount,
      updated_at=now()
  WHERE user_id=v_req.user_id
  RETURNING * INTO v_wallet;

  INSERT INTO public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id, idempotency_key, description
  )
  VALUES (
    v_req.user_id, 'deposit_credit', 'credit', v_req.amount,
    v_wallet.available_balance, v_wallet.held_balance,
    v_wallet.withdrawal_pending_balance, 'deposit', v_req.id,
    'deposit:'||v_req.id, 'Nạp tự động SePay · '||v_req.request_code
  );

  UPDATE public.deposit_requests
  SET status='confirmed',
      provider_reference=coalesce(v_reference,'SEPAY-'||v_external_id::text),
      confirmed_at=now()
  WHERE id=v_req.id;

  UPDATE public.chogame_bank_transactions
  SET status='matched', deposit_id=v_req.id, processed_at=now()
  WHERE sepay_transaction_id=v_external_id;

  RETURN jsonb_build_object('status','matched','deposit_id',v_req.id);
END;
$function$;

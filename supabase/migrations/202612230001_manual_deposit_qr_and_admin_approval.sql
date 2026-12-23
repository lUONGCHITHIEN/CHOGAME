-- Permit generation of unique VietQR bills while automatic SePay deposits remain disabled.
-- The returned request is pending; only the Admin-confirmation RPC credits the wallet.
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

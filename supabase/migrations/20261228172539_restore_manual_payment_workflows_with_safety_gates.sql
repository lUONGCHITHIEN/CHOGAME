-- Restore CHOGAME's original manual bank-transfer workflows.
-- Safety gates remain OFF until the platform is legally ready to accept real money.
create or replace function public.chogame_request_deposit(p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_id uuid;
  v_code text;
  v_payer_full_name text;
  v_payer_email text;
  v_payer_phone text;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Số tiền nạp phải lớn hơn 0.'; end if;

  perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  select
    coalesce(nullif(btrim(p.full_name),''), nullif(u.raw_user_meta_data->>'full_name',''), nullif(u.raw_user_meta_data->>'name','')),
    u.email::text,
    nullif(btrim(p.phone),'')
  into v_payer_full_name, v_payer_email, v_payer_phone
  from auth.users u
  left join public.profiles p on p.id = u.id
  where u.id = v_uid;

  if nullif(btrim(v_payer_full_name),'') is null then
    raise exception 'Bạn cần cập nhật họ tên trong mục Tài khoản trước khi tạo phiếu nạp.';
  end if;
  if nullif(btrim(v_payer_phone),'') is null then
    raise exception 'Bạn cần cập nhật số điện thoại trong mục Tài khoản trước khi tạo phiếu nạp.';
  end if;
  if nullif(btrim(v_payer_email),'') is null then
    raise exception 'Không lấy được Gmail đăng nhập. Vui lòng đăng nhập lại.';
  end if;

  select * into v_settings
  from public.chogame_platform_settings
  where id = 1
  for share;

  if not found
     or v_settings.deposits_enabled is distinct from true
     or coalesce(v_settings.deposit_provider,'') <> 'manual'
     or nullif(btrim(v_settings.deposit_bank_code),'') is null
     or nullif(btrim(v_settings.deposit_bank_account),'') is null
     or nullif(btrim(v_settings.deposit_account_name),'') is null then
    raise exception 'Nạp tiền thủ công hiện đang tạm khóa hoặc Admin chưa cấu hình đầy đủ tài khoản nhận.';
  end if;

  if exists (
    select 1 from public.deposit_requests
    where user_id = v_uid and status in ('pending','reported')
  ) then
    raise exception 'Bạn đang có phiếu nạp chưa hoàn tất. Hãy dùng lại phiếu đó hoặc đóng nếu chưa chuyển tiền.';
  end if;

  v_code := 'CGN' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));

  insert into public.deposit_requests(
    user_id, amount, provider, status, request_code, transfer_content,
    bank_code, bank_account, account_name, payer_full_name, payer_email, payer_phone
  ) values (
    v_uid, p_amount, 'manual', 'pending', v_code, v_code,
    v_settings.deposit_bank_code, v_settings.deposit_bank_account, v_settings.deposit_account_name,
    v_payer_full_name, v_payer_email, v_payer_phone
  ) returning id into v_id;

  return jsonb_build_object(
    'id', v_id, 'request_code', v_code, 'transfer_content', v_code,
    'amount', p_amount, 'bank_code', v_settings.deposit_bank_code,
    'bank_account', v_settings.deposit_bank_account, 'account_name', v_settings.deposit_account_name,
    'payer_full_name', v_payer_full_name, 'payer_email', v_payer_email, 'payer_phone', v_payer_phone,
    'provider', 'manual', 'status', 'pending', 'confirmation_mode', 'manual'
  );
end;
$$;

create or replace function public.chogame_request_withdrawal(p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_profile public.profiles%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_id uuid;
  v_code text;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Số tiền rút phải lớn hơn 0.'; end if;

  perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  select * into v_settings
  from public.chogame_platform_settings
  where id = 1
  for share;

  if not found
     or v_settings.withdrawals_enabled is distinct from true
     or coalesce(v_settings.payout_provider,'') <> 'manual' then
    raise exception 'Rút tiền thủ công hiện đang tạm khóa. Số dư của bạn vẫn được giữ nguyên trong ví.';
  end if;

  if exists (
    select 1 from public.chogame_account_penalties
    where user_id = v_uid and outstanding_amount > 0
  ) then
    raise exception 'Tài khoản còn phí giao dịch CHỢGAME chưa thanh toán. Vào Ví để thanh toán phí trước khi rút tiền.';
  end if;

  select * into v_profile from public.profiles where id = v_uid;
  if nullif(btrim(v_profile.bank_name),'') is null
     or nullif(btrim(v_profile.bank_account),'') is null
     or nullif(btrim(v_profile.bank_holder),'') is null then
    raise exception 'Vui lòng cập nhật đầy đủ ngân hàng, số tài khoản và chủ tài khoản trong Hồ sơ.';
  end if;

  insert into public.wallet_accounts(user_id)
  values (v_uid)
  on conflict (user_id) do nothing;

  update public.wallet_accounts
  set available_balance = available_balance - p_amount,
      withdrawal_pending_balance = withdrawal_pending_balance + p_amount,
      updated_at = now()
  where user_id = v_uid and available_balance >= p_amount
  returning * into v_wallet;

  if not found then raise exception 'Số dư khả dụng không đủ.'; end if;

  v_code := 'CGR' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));

  insert into public.withdrawal_requests(
    user_id, amount, bank_name, bank_account, bank_holder,
    payout_provider, request_code, status
  ) values (
    v_uid, p_amount, v_profile.bank_name, v_profile.bank_account, v_profile.bank_holder,
    'manual', v_code, 'pending'
  ) returning id into v_id;

  insert into public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id, idempotency_key, description
  ) values (
    v_uid, 'withdrawal_hold', 'hold', p_amount,
    v_wallet.available_balance, v_wallet.held_balance, v_wallet.withdrawal_pending_balance,
    'withdrawal', v_id, 'withdrawal-hold:' || v_id, 'Giữ số dư cho yêu cầu rút ' || v_code
  );

  return jsonb_build_object(
    'id', v_id, 'request_code', v_code, 'amount', p_amount,
    'status', 'pending', 'payout_mode', 'manual_admin_review'
  );
end;
$$;

-- Re-enable only authenticated member requests and Admin-only review actions.
revoke all on function public.chogame_request_deposit(bigint) from public, anon;
grant execute on function public.chogame_request_deposit(bigint) to authenticated;

revoke all on function public.chogame_request_withdrawal(bigint) from public, anon;
grant execute on function public.chogame_request_withdrawal(bigint) to authenticated;

revoke all on function public.chogame_admin_approve_withdrawal(uuid) from public, anon;
grant execute on function public.chogame_admin_approve_withdrawal(uuid) to authenticated;

revoke all on function public.chogame_admin_complete_withdrawal(uuid, text, text) from public, anon;
grant execute on function public.chogame_admin_complete_withdrawal(uuid, text, text) to authenticated;

-- Keep actual money movement disabled while the project is not yet eligible to operate.
update public.chogame_platform_settings
set deposit_provider = 'manual',
    payout_provider = 'manual',
    deposits_enabled = false,
    withdrawals_enabled = false,
    updated_at = now()
where id = 1;

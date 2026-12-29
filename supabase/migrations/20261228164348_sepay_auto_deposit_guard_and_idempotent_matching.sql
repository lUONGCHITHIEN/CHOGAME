-- Automatically create SePay deposit tickets and credit only matched incoming transfers.
-- Deposits stay disabled until the bank account, webhook secret and SePay webhook are verified.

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

  perform pg_advisory_xact_lock(hashtextextended(v_uid::text,0));

  select
    coalesce(nullif(btrim(p.full_name),''),nullif(u.raw_user_meta_data->>'full_name',''),nullif(u.raw_user_meta_data->>'name','')),
    u.email::text,
    nullif(btrim(p.phone),'')
  into v_payer_full_name,v_payer_email,v_payer_phone
  from auth.users u
  left join public.profiles p on p.id=u.id
  where u.id=v_uid;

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
  where id=1
  for share;

  if not found
     or v_settings.deposits_enabled is distinct from true
     or coalesce(v_settings.deposit_provider,'') <> 'sepay'
     or nullif(btrim(v_settings.deposit_bank_code),'') is null
     or nullif(btrim(v_settings.deposit_bank_account),'') is null
     or nullif(btrim(v_settings.deposit_account_name),'') is null then
    raise exception 'Nạp tiền tự động đang khóa hoặc Admin chưa cấu hình SePay đầy đủ.';
  end if;

  if exists (
    select 1 from public.deposit_requests
    where user_id=v_uid and provider='sepay' and status in ('pending','reported')
  ) then
    raise exception 'Bạn đang có một phiếu SePay chưa hoàn tất. Hãy dùng lại phiếu đó hoặc đóng nếu chưa chuyển tiền.';
  end if;

  v_code := 'CGN'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));

  insert into public.deposit_requests(
    user_id,amount,provider,status,request_code,transfer_content,
    bank_code,bank_account,account_name,payer_full_name,payer_email,payer_phone
  ) values (
    v_uid,p_amount,'sepay','pending',v_code,v_code,
    v_settings.deposit_bank_code,v_settings.deposit_bank_account,v_settings.deposit_account_name,
    v_payer_full_name,v_payer_email,v_payer_phone
  ) returning id into v_id;

  return jsonb_build_object(
    'id',v_id,'request_code',v_code,'transfer_content',v_code,'amount',p_amount,
    'bank_code',v_settings.deposit_bank_code,'bank_account',v_settings.deposit_bank_account,
    'account_name',v_settings.deposit_account_name,'payer_full_name',v_payer_full_name,
    'payer_email',v_payer_email,'payer_phone',v_payer_phone,
    'provider','sepay','status','pending','confirmation_mode','automatic'
  );
end;
$$;

create or replace function public.chogame_process_sepay_inbound(p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_settings public.chogame_platform_settings%rowtype;
  v_external_id bigint;
  v_account text;
  v_content text;
  v_amount bigint;
  v_reference text;
  v_code text;
  v_req public.deposit_requests%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_inserted bigint := 0;
begin
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'Dữ liệu webhook SePay không hợp lệ.';
  end if;
  if coalesce(p_payload->>'id','') !~ '^[0-9]+$' then
    raise exception 'Thiếu hoặc sai mã giao dịch SePay.';
  end if;
  v_external_id := (p_payload->>'id')::bigint;

  if lower(coalesce(p_payload->>'transferType','')) <> 'in' then
    return jsonb_build_object('status','ignored','reason','not_incoming');
  end if;

  v_account := btrim(coalesce(p_payload->>'accountNumber',''));
  v_content := upper(coalesce(p_payload->>'content',''));
  if coalesce(p_payload->>'transferAmount','') !~ '^[0-9]+$' then
    raise exception 'Số tiền giao dịch SePay không hợp lệ.';
  end if;
  v_amount := (p_payload->>'transferAmount')::bigint;
  v_reference := nullif(btrim(p_payload->>'referenceCode'),'');
  if v_amount <= 0 then raise exception 'Số tiền giao dịch SePay phải lớn hơn 0.'; end if;

  insert into public.chogame_bank_transactions(
    sepay_transaction_id,gateway,account_number,transfer_content,transfer_amount,
    transaction_date,reference_code,raw_payload,status
  ) values (
    v_external_id,left(coalesce(p_payload->>'gateway',''),80),v_account,
    left(coalesce(p_payload->>'content',''),500),v_amount,
    nullif(p_payload->>'transactionDate','')::timestamp at time zone 'Asia/Ho_Chi_Minh',
    v_reference,p_payload,'unmatched'
  )
  on conflict (sepay_transaction_id) do nothing;

  get diagnostics v_inserted = row_count;
  if v_inserted = 0 then return jsonb_build_object('status','duplicate'); end if;

  select * into v_settings
  from public.chogame_platform_settings
  where id=1
  for share;

  if not found
     or v_settings.deposits_enabled is distinct from true
     or coalesce(v_settings.deposit_provider,'') <> 'sepay' then
    update public.chogame_bank_transactions
    set status='deposits_disabled',processed_at=now()
    where sepay_transaction_id=v_external_id;
    return jsonb_build_object('status','deposits_disabled');
  end if;

  if v_account='' or v_account<>btrim(coalesce(v_settings.deposit_bank_account,'')) then
    update public.chogame_bank_transactions
    set status='account_mismatch',processed_at=now()
    where sepay_transaction_id=v_external_id;
    return jsonb_build_object('status','account_mismatch');
  end if;

  v_code := coalesce(
    nullif(btrim(p_payload->>'code'),''),
    substring(v_content from '(CGN[A-Z0-9]{10})')
  );

  if v_code !~ '^CGN[A-Z0-9]{10}$' then
    update public.chogame_bank_transactions
    set status='unmatched',processed_at=now()
    where sepay_transaction_id=v_external_id;
    return jsonb_build_object('status','unmatched');
  end if;

  select * into v_req
  from public.deposit_requests
  where provider='sepay'
    and status in ('pending','reported')
    and request_code=v_code
    and transfer_content=v_code
    and bank_account=v_account
  order by created_at desc
  limit 1
  for update;

  if not found then
    update public.chogame_bank_transactions
    set status='unmatched',processed_at=now()
    where sepay_transaction_id=v_external_id;
    return jsonb_build_object('status','unmatched');
  end if;

  if v_req.amount<>v_amount then
    update public.chogame_bank_transactions
    set status='amount_mismatch',deposit_id=v_req.id,processed_at=now()
    where sepay_transaction_id=v_external_id;
    return jsonb_build_object('status','amount_mismatch','deposit_id',v_req.id);
  end if;

  insert into public.wallet_accounts(user_id) values(v_req.user_id)
  on conflict(user_id) do nothing;

  update public.wallet_accounts
  set available_balance=available_balance+v_req.amount,updated_at=now()
  where user_id=v_req.user_id returning * into v_wallet;

  insert into public.wallet_ledger(
    user_id,entry_type,direction,amount,available_after,held_after,
    withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
  ) values (
    v_req.user_id,'deposit_credit','credit',v_req.amount,v_wallet.available_balance,
    v_wallet.held_balance,v_wallet.withdrawal_pending_balance,'deposit',v_req.id,
    'deposit:'||v_req.id,'Nạp tự động SePay · '||v_req.request_code
  );

  update public.deposit_requests
  set status='confirmed',provider_reference='SEPAY-'||v_external_id::text,confirmed_at=now()
  where id=v_req.id;

  update public.chogame_bank_transactions
  set status='matched',deposit_id=v_req.id,processed_at=now()
  where sepay_transaction_id=v_external_id;

  return jsonb_build_object('status','matched','deposit_id',v_req.id);
end;
$$;

revoke all on function public.chogame_request_deposit(bigint) from public,anon;
revoke all on function public.chogame_process_sepay_inbound(jsonb) from public,anon,authenticated;
grant execute on function public.chogame_request_deposit(bigint) to authenticated;
grant execute on function public.chogame_process_sepay_inbound(jsonb) to service_role;

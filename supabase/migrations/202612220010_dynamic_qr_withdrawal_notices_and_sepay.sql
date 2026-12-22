-- CHOGAME dynamic deposit references, bank webhook reconciliation,
-- admin member/withdrawal/order directories and clearer payment setup.

alter table public.chogame_platform_settings
  add column if not exists deposit_bank_code text,
  add column if not exists deposit_bank_account text,
  add column if not exists deposit_account_name text;

alter table public.deposit_requests
  add column if not exists request_code text,
  add column if not exists transfer_content text;

alter table public.withdrawal_requests
  add column if not exists request_code text;

create unique index if not exists deposit_requests_request_code_uidx
  on public.deposit_requests(request_code) where request_code is not null;
create unique index if not exists withdrawal_requests_request_code_uidx
  on public.withdrawal_requests(request_code) where request_code is not null;

-- The QR image in the supplied screenshot decodes to BIN 970422 (MB Bank).
-- This stores public receiving-account details but deliberately leaves deposits OFF.
update public.chogame_platform_settings
set deposit_bank_code = coalesce(deposit_bank_code, 'MBBank'),
    deposit_bank_account = coalesce(deposit_bank_account, '5881075688888'),
    deposit_account_name = coalesce(deposit_account_name, 'LUONG CHI THIEN'),
    deposit_provider = coalesce(deposit_provider, 'sepay')
where id = 1;

create or replace function public.chogame_admin_save_deposit_bank(
  p_bank_code text,
  p_bank_account text,
  p_account_name text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.chogame_is_admin() then
    raise exception 'Không có quyền quản trị.';
  end if;
  if nullif(trim(p_bank_code),'') is null
     or nullif(trim(p_bank_account),'') is null
     or nullif(trim(p_account_name),'') is null then
    raise exception 'Cần nhập mã ngân hàng, số tài khoản và tên chủ tài khoản.';
  end if;
  update public.chogame_platform_settings
  set deposit_bank_code=left(trim(p_bank_code),40),
      deposit_bank_account=left(trim(p_bank_account),40),
      deposit_account_name=left(trim(p_account_name),120),
      deposit_provider='sepay',
      deposits_enabled=false,
      updated_at=now(),
      updated_by=auth.uid()
  where id=1;
end;
$$;

-- Create a unique request code and return only the bank data needed for its QR.
drop function if exists public.chogame_request_deposit(bigint);
create function public.chogame_request_deposit(p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_id uuid;
  v_code text;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Số tiền nạp phải lớn hơn 0.'; end if;
  select * into v_settings from public.chogame_platform_settings where id=1;
  if not coalesce(v_settings.deposits_enabled,false)
     or coalesce(v_settings.deposit_provider,'') <> 'sepay' then
    raise exception 'Nạp tự động chưa bật. CHỢGAME cần liên kết tài khoản ngân hàng với SePay và kiểm thử webhook trước.';
  end if;
  if nullif(v_settings.deposit_bank_code,'') is null
     or nullif(v_settings.deposit_bank_account,'') is null
     or nullif(v_settings.deposit_account_name,'') is null then
    raise exception 'Admin chưa cấu hình tài khoản nhận tiền.';
  end if;

  v_code := 'CGN' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
  insert into public.deposit_requests(user_id,amount,provider,status,request_code,transfer_content)
  values(v_uid,p_amount,'sepay','pending',v_code,v_code)
  returning id into v_id;

  return jsonb_build_object(
    'id',v_id,
    'request_code',v_code,
    'transfer_content',v_code,
    'amount',p_amount,
    'bank_code',v_settings.deposit_bank_code,
    'bank_account',v_settings.deposit_bank_account,
    'account_name',v_settings.deposit_account_name,
    'status','pending'
  );
end;
$$;

-- Withdrawals are still gated by the configured payout partner, but every request
-- receives a human-readable code and the Admin directory joins all member details.
drop function if exists public.chogame_request_withdrawal(bigint);
create function public.chogame_request_withdrawal(p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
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
  select * into v_settings from public.chogame_platform_settings where id=1;
  if not coalesce(v_settings.withdrawals_enabled,false)
     or nullif(v_settings.payout_provider,'') is null then
    raise exception 'Rút tiền đang khóa. Admin cần cấu hình và kiểm thử đối tác chi trả trước.';
  end if;
  select * into v_profile from public.profiles where id=v_uid;
  if nullif(trim(v_profile.bank_name),'') is null
     or nullif(trim(v_profile.bank_account),'') is null
     or nullif(trim(v_profile.bank_holder),'') is null then
    raise exception 'Vui lòng cập nhật đầy đủ ngân hàng, số tài khoản và chủ tài khoản trong Hồ sơ.';
  end if;
  insert into public.wallet_accounts(user_id) values(v_uid) on conflict(user_id) do nothing;
  update public.wallet_accounts
    set available_balance=available_balance-p_amount,
        withdrawal_pending_balance=withdrawal_pending_balance+p_amount,
        updated_at=now()
    where user_id=v_uid and available_balance>=p_amount
    returning * into v_wallet;
  if not found then raise exception 'Số dư khả dụng không đủ.'; end if;

  v_code := 'CGR' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
  insert into public.withdrawal_requests(user_id,amount,bank_name,bank_account,bank_holder,payout_provider,request_code)
  values(v_uid,p_amount,v_profile.bank_name,v_profile.bank_account,v_profile.bank_holder,v_settings.payout_provider,v_code)
  returning id into v_id;

  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_uid,'withdrawal_hold','hold',p_amount,v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,'withdrawal',v_id,'withdrawal-hold:'||v_id,'Giữ số dư cho yêu cầu rút '||v_code);

  return jsonb_build_object('id',v_id,'request_code',v_code,'amount',p_amount,'status','pending');
end;
$$;

create or replace function public.chogame_admin_list_deposits()
returns table (
  id uuid,
  request_code text,
  transfer_content text,
  user_id uuid,
  email text,
  full_name text,
  phone text,
  amount bigint,
  provider text,
  status text,
  provider_reference text,
  created_at timestamptz,
  confirmed_at timestamptz,
  admin_note text
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  return query
  select d.id,d.request_code,d.transfer_content,d.user_id,u.email::text,p.full_name,p.phone,
         d.amount,d.provider,d.status,d.provider_reference,d.created_at,d.confirmed_at,d.admin_note
  from public.deposit_requests d
  left join public.profiles p on p.id=d.user_id
  left join auth.users u on u.id=d.user_id
  order by d.created_at desc;
end;
$$;

create or replace function public.chogame_admin_list_withdrawals()
returns table (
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
  admin_note text
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  return query
  select w.id,w.request_code,w.user_id,u.email::text,p.full_name,p.phone,p.zalo_phone,
         w.amount,w.bank_name,w.bank_account,w.bank_holder,w.status,w.payout_provider,
         w.provider_reference,w.created_at,w.processed_at,w.admin_note
  from public.withdrawal_requests w
  left join public.profiles p on p.id=w.user_id
  left join auth.users u on u.id=w.user_id
  order by w.created_at desc;
end;
$$;

create or replace function public.chogame_admin_list_orders()
returns table (
  id uuid,
  order_code text,
  product_id uuid,
  game_name text,
  amount bigint,
  transfer_content text,
  status text,
  created_at timestamptz,
  buyer_id uuid,
  buyer_email text,
  buyer_name text,
  seller_id uuid,
  seller_email text,
  seller_name text,
  seller_phone text
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  return query
  select o.id,o.order_code,o.product_id,coalesce(pr.game_name,'Sản phẩm đã gỡ')::text,
         o.amount::bigint,o.transfer_content,o.status,o.created_at,
         o.buyer_id,bu.email::text,bp.full_name,
         o.seller_id,su.email::text,sp.full_name,sp.phone
  from public.orders o
  left join public.products pr on pr.id=o.product_id
  left join public.profiles bp on bp.id=o.buyer_id
  left join auth.users bu on bu.id=o.buyer_id
  left join public.profiles sp on sp.id=o.seller_id
  left join auth.users su on su.id=o.seller_id
  order by o.created_at desc;
end;
$$;

create table if not exists public.chogame_bank_transactions (
  sepay_transaction_id bigint primary key,
  gateway text,
  account_number text not null,
  transfer_content text not null,
  transfer_amount bigint not null,
  transaction_date timestamptz,
  reference_code text,
  deposit_id uuid references public.deposit_requests(id),
  status text not null default 'unmatched',
  raw_payload jsonb not null default '{}'::jsonb,
  received_at timestamptz not null default now(),
  processed_at timestamptz
);
alter table public.chogame_bank_transactions enable row level security;
drop policy if exists "CHOGAME admins read bank events" on public.chogame_bank_transactions;
create policy "CHOGAME admins read bank events" on public.chogame_bank_transactions
for select to authenticated using ((select public.is_admin()));
revoke all on public.chogame_bank_transactions from anon, authenticated;

create or replace function public.chogame_process_sepay_inbound(p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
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
  v_tx_id bigint;
  v_status text := 'unmatched';
begin
  v_external_id := nullif(p_payload->>'id','')::bigint;
  if v_external_id is null then raise exception 'Thiếu mã giao dịch SePay.'; end if;
  if lower(coalesce(p_payload->>'transferType','')) <> 'in' then
    return jsonb_build_object('status','ignored','reason','not_incoming');
  end if;
  v_account := coalesce(p_payload->>'accountNumber','');
  v_content := upper(coalesce(p_payload->>'content',''));
  v_amount := nullif(p_payload->>'transferAmount','')::bigint;
  v_reference := nullif(p_payload->>'referenceCode','');
  if v_amount is null or v_amount <= 0 then raise exception 'Số tiền giao dịch không hợp lệ.'; end if;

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
  get diagnostics v_tx_id = row_count;
  if v_tx_id = 0 then return jsonb_build_object('status','duplicate'); end if;

  select * into v_settings from public.chogame_platform_settings where id=1;
  if v_account <> coalesce(v_settings.deposit_bank_account,'') then
    update public.chogame_bank_transactions set status='account_mismatch',processed_at=now()
    where sepay_transaction_id=v_external_id;
    return jsonb_build_object('status','account_mismatch');
  end if;

  v_code := coalesce(nullif(p_payload->>'code',''),substring(v_content from '(CGN[A-Z0-9]{10})'));
  select * into v_req from public.deposit_requests
  where status='pending'
    and request_code=v_code
    and transfer_content=v_code
  order by created_at desc
  limit 1 for update;

  if not found then
    update public.chogame_bank_transactions set status='unmatched',processed_at=now()
    where sepay_transaction_id=v_external_id;
    return jsonb_build_object('status','unmatched');
  end if;

  if v_req.amount <> v_amount then
    update public.chogame_bank_transactions
    set status='amount_mismatch',deposit_id=v_req.id,processed_at=now()
    where sepay_transaction_id=v_external_id;
    return jsonb_build_object('status','amount_mismatch');
  end if;

  insert into public.wallet_accounts(user_id) values(v_req.user_id) on conflict(user_id) do nothing;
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
  set status='confirmed',provider_reference=coalesce(v_reference,'SEPAY-'||v_external_id::text),
      confirmed_at=now()
  where id=v_req.id;

  update public.chogame_bank_transactions
  set status='matched',deposit_id=v_req.id,processed_at=now()
  where sepay_transaction_id=v_external_id;

  return jsonb_build_object('status','matched','deposit_id',v_req.id);
end;
$$;

revoke all on function public.chogame_admin_save_deposit_bank(text,text,text) from public, anon;
grant execute on function public.chogame_admin_save_deposit_bank(text,text,text) to authenticated;
revoke all on function public.chogame_request_deposit(bigint) from public, anon;
grant execute on function public.chogame_request_deposit(bigint) to authenticated;
revoke all on function public.chogame_request_withdrawal(bigint) from public, anon;
grant execute on function public.chogame_request_withdrawal(bigint) to authenticated;
revoke all on function public.chogame_admin_list_deposits() from public, anon;
grant execute on function public.chogame_admin_list_deposits() to authenticated;
revoke all on function public.chogame_admin_list_withdrawals() from public, anon;
grant execute on function public.chogame_admin_list_withdrawals() to authenticated;
revoke all on function public.chogame_admin_list_orders() from public, anon;
grant execute on function public.chogame_admin_list_orders() to authenticated;
revoke all on function public.chogame_process_sepay_inbound(jsonb) from public, anon, authenticated;
grant execute on function public.chogame_process_sepay_inbound(jsonb) to service_role;

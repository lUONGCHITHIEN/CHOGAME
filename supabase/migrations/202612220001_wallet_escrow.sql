-- CHOGAME wallet + escrow ledger migration
-- Run once in Supabase SQL Editor after taking a database backup.
-- IMPORTANT: all live money features default OFF. Enable only after a suitable
-- licensed bank/payment provider has contracted, settled and documented this flow.
-- Do not use a personal bank QR as an unlicensed stored-value wallet/escrow.

create extension if not exists pgcrypto;

create table if not exists public.chogame_platform_settings (
  id smallint primary key default 1 check (id = 1),
  commission_percent numeric(5,2) not null default 5.00 check (commission_percent >= 0 and commission_percent <= 100),
  wallet_enabled boolean not null default false,
  deposits_enabled boolean not null default false,
  withdrawals_enabled boolean not null default false,
  deposit_provider text,
  payout_provider text,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);

insert into public.chogame_platform_settings (id)
values (1)
on conflict (id) do nothing;

create table if not exists public.wallet_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  available_balance bigint not null default 0 check (available_balance >= 0),
  held_balance bigint not null default 0 check (held_balance >= 0),
  withdrawal_pending_balance bigint not null default 0 check (withdrawal_pending_balance >= 0),
  currency text not null default 'VND' check (currency = 'VND'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.wallet_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  entry_type text not null check (entry_type in (
    'deposit_credit','withdrawal_hold','withdrawal_paid','withdrawal_refund',
    'purchase_hold','escrow_release','escrow_refund'
  )),
  direction text not null check (direction in ('credit','debit','hold','release')),
  amount bigint not null check (amount > 0),
  available_after bigint not null check (available_after >= 0),
  held_after bigint not null check (held_after >= 0),
  withdrawal_pending_after bigint not null default 0 check (withdrawal_pending_after >= 0),
  reference_type text,
  reference_id uuid,
  idempotency_key text not null unique,
  description text,
  created_at timestamptz not null default now()
);

create table if not exists public.deposit_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  amount bigint not null check (amount > 0),
  status text not null default 'pending' check (status in ('pending','confirmed','rejected','expired')),
  provider text,
  provider_checkout_url text,
  provider_reference text unique,
  admin_note text,
  created_at timestamptz not null default now(),
  confirmed_at timestamptz,
  confirmed_by uuid references auth.users(id)
);

create table if not exists public.withdrawal_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  amount bigint not null check (amount > 0),
  bank_name text not null,
  bank_account text not null,
  bank_holder text not null,
  status text not null default 'pending' check (status in ('pending','paid','rejected')),
  payout_provider text,
  provider_reference text unique,
  admin_note text,
  created_at timestamptz not null default now(),
  processed_at timestamptz,
  processed_by uuid references auth.users(id)
);

create table if not exists public.order_escrows (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete restrict,
  buyer_id uuid not null references auth.users(id),
  seller_id uuid not null references auth.users(id),
  gross_amount bigint not null check (gross_amount > 0),
  commission_percent numeric(5,2) not null check (commission_percent >= 0 and commission_percent <= 100),
  commission_amount bigint not null check (commission_amount >= 0),
  seller_amount bigint not null check (seller_amount >= 0),
  status text not null default 'held' check (status in ('held','awaiting_admin_release','released','refunded','disputed')),
  buyer_confirmed boolean not null default false,
  seller_confirmed boolean not null default false,
  created_at timestamptz not null default now(),
  released_at timestamptz,
  released_by uuid references auth.users(id),
  refunded_at timestamptz,
  refunded_by uuid references auth.users(id),
  admin_note text
);

create table if not exists public.platform_fee_ledger (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id),
  gross_amount bigint not null,
  commission_percent numeric(5,2) not null,
  fee_amount bigint not null,
  seller_amount bigint not null,
  created_at timestamptz not null default now()
);

create or replace function public.chogame_is_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$;

alter table public.wallet_accounts enable row level security;
alter table public.wallet_ledger enable row level security;
alter table public.deposit_requests enable row level security;
alter table public.withdrawal_requests enable row level security;
alter table public.order_escrows enable row level security;
alter table public.platform_fee_ledger enable row level security;
alter table public.chogame_platform_settings enable row level security;

drop policy if exists "wallet_accounts_read_own_or_admin" on public.wallet_accounts;
create policy "wallet_accounts_read_own_or_admin" on public.wallet_accounts
for select to authenticated using (user_id = auth.uid() or public.chogame_is_admin());

drop policy if exists "wallet_ledger_read_own_or_admin" on public.wallet_ledger;
create policy "wallet_ledger_read_own_or_admin" on public.wallet_ledger
for select to authenticated using (user_id = auth.uid() or public.chogame_is_admin());

drop policy if exists "deposit_requests_read_own_or_admin" on public.deposit_requests;
create policy "deposit_requests_read_own_or_admin" on public.deposit_requests
for select to authenticated using (user_id = auth.uid() or public.chogame_is_admin());

drop policy if exists "withdrawal_requests_read_own_or_admin" on public.withdrawal_requests;
create policy "withdrawal_requests_read_own_or_admin" on public.withdrawal_requests
for select to authenticated using (user_id = auth.uid() or public.chogame_is_admin());

drop policy if exists "order_escrows_read_parties_or_admin" on public.order_escrows;
create policy "order_escrows_read_parties_or_admin" on public.order_escrows
for select to authenticated using (buyer_id = auth.uid() or seller_id = auth.uid() or public.chogame_is_admin());

drop policy if exists "platform_fee_ledger_read_admin" on public.platform_fee_ledger;
create policy "platform_fee_ledger_read_admin" on public.platform_fee_ledger
for select to authenticated using (public.chogame_is_admin());

drop policy if exists "platform_settings_read_admin" on public.chogame_platform_settings;
create policy "platform_settings_read_admin" on public.chogame_platform_settings
for select to authenticated using (public.chogame_is_admin());

grant select on public.wallet_accounts, public.wallet_ledger, public.deposit_requests,
  public.withdrawal_requests, public.order_escrows, public.platform_fee_ledger,
  public.chogame_platform_settings to authenticated;
revoke insert, update, delete on public.wallet_accounts, public.wallet_ledger,
  public.deposit_requests, public.withdrawal_requests, public.order_escrows,
  public.platform_fee_ledger, public.chogame_platform_settings from anon, authenticated;

-- Create a deposit request. A real QR/checkout URL must be created by the contracted provider.
create or replace function public.chogame_request_deposit(p_amount bigint)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_uid uuid := auth.uid(); v_settings public.chogame_platform_settings%rowtype; v_id uuid;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Số tiền nạp phải lớn hơn 0.'; end if;
  select * into v_settings from public.chogame_platform_settings where id = 1;
  if not coalesce(v_settings.deposits_enabled,false) or nullif(v_settings.deposit_provider,'') is null then
    raise exception 'Nạp tiền đang tạm khóa vì CHỢGAME chưa kết nối đối tác thanh toán phù hợp.';
  end if;
  insert into public.deposit_requests(user_id,amount,provider,status)
  values (v_uid,p_amount,v_settings.deposit_provider,'pending') returning id into v_id;
  return v_id;
end;
$$;

-- Admin confirms only after checking the actual settled transaction in the provider/bank statement.
create or replace function public.chogame_admin_confirm_deposit(p_deposit_id uuid, p_provider_reference text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_req public.deposit_requests%rowtype; v_wallet public.wallet_accounts%rowtype;
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  if nullif(trim(p_provider_reference),'') is null then raise exception 'Cần mã giao dịch đối soát của đối tác.'; end if;
  select * into v_req from public.deposit_requests where id=p_deposit_id for update;
  if not found or v_req.status <> 'pending' then raise exception 'Yêu cầu nạp không tồn tại hoặc đã xử lý.'; end if;
  insert into public.wallet_accounts(user_id) values(v_req.user_id) on conflict(user_id) do nothing;
  update public.wallet_accounts set available_balance=available_balance+v_req.amount, updated_at=now()
    where user_id=v_req.user_id returning * into v_wallet;
  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_req.user_id,'deposit_credit','credit',v_req.amount,v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,'deposit',v_req.id,'deposit:'||v_req.id,'Nạp tiền đã được đối soát');
  update public.deposit_requests set status='confirmed',provider_reference=trim(p_provider_reference),confirmed_at=now(),confirmed_by=auth.uid()
    where id=p_deposit_id;
end;
$$;

create or replace function public.chogame_admin_reject_deposit(p_deposit_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  update public.deposit_requests set status='rejected',admin_note=left(coalesce(p_note,''),1000),confirmed_by=auth.uid(),confirmed_at=now()
   where id=p_deposit_id and status='pending';
  if not found then raise exception 'Yêu cầu nạp không tồn tại hoặc đã xử lý.'; end if;
end;
$$;

create or replace function public.chogame_request_withdrawal(p_amount bigint)
returns uuid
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
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Số tiền rút phải lớn hơn 0.'; end if;
  select * into v_settings from public.chogame_platform_settings where id=1;
  if not coalesce(v_settings.withdrawals_enabled,false) or nullif(v_settings.payout_provider,'') is null then
    raise exception 'Rút tiền đang tạm khóa vì CHỢGAME chưa kết nối đối tác chi trả phù hợp.';
  end if;
  select * into v_profile from public.profiles where id=v_uid;
  if nullif(trim(v_profile.bank_name),'') is null or nullif(trim(v_profile.bank_account),'') is null or nullif(trim(v_profile.bank_holder),'') is null then
    raise exception 'Vui lòng cập nhật đầy đủ ngân hàng, số tài khoản và chủ tài khoản.';
  end if;
  insert into public.wallet_accounts(user_id) values(v_uid) on conflict(user_id) do nothing;
  update public.wallet_accounts
    set available_balance=available_balance-p_amount,
        withdrawal_pending_balance=withdrawal_pending_balance+p_amount,
        updated_at=now()
    where user_id=v_uid and available_balance>=p_amount
    returning * into v_wallet;
  if not found then raise exception 'Số dư khả dụng không đủ.'; end if;
  insert into public.withdrawal_requests(user_id,amount,bank_name,bank_account,bank_holder,payout_provider)
  values(v_uid,p_amount,v_profile.bank_name,v_profile.bank_account,v_profile.bank_holder,v_settings.payout_provider)
  returning id into v_id;
  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_uid,'withdrawal_hold','hold',p_amount,v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,'withdrawal',v_id,'withdrawal-hold:'||v_id,'Giữ số dư cho yêu cầu rút tiền');
  return v_id;
end;
$$;

create or replace function public.chogame_admin_complete_withdrawal(p_withdrawal_id uuid, p_provider_reference text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_req public.withdrawal_requests%rowtype; v_wallet public.wallet_accounts%rowtype;
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  if nullif(trim(p_provider_reference),'') is null then raise exception 'Cần mã chi trả từ đối tác.'; end if;
  select * into v_req from public.withdrawal_requests where id=p_withdrawal_id for update;
  if not found or v_req.status <> 'pending' then raise exception 'Yêu cầu rút không tồn tại hoặc đã xử lý.'; end if;
  update public.wallet_accounts set withdrawal_pending_balance=withdrawal_pending_balance-v_req.amount,updated_at=now()
    where user_id=v_req.user_id and withdrawal_pending_balance>=v_req.amount returning * into v_wallet;
  if not found then raise exception 'Sổ dư chờ rút không khớp. Cần đối soát.'; end if;
  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_req.user_id,'withdrawal_paid','debit',v_req.amount,v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,'withdrawal',v_req.id,'withdrawal-paid:'||v_req.id,'Đối tác đã xác nhận chi trả');
  update public.withdrawal_requests set status='paid',provider_reference=trim(p_provider_reference),processed_at=now(),processed_by=auth.uid()
    where id=p_withdrawal_id;
end;
$$;

create or replace function public.chogame_admin_reject_withdrawal(p_withdrawal_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_req public.withdrawal_requests%rowtype; v_wallet public.wallet_accounts%rowtype;
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  select * into v_req from public.withdrawal_requests where id=p_withdrawal_id for update;
  if not found or v_req.status <> 'pending' then raise exception 'Yêu cầu rút không tồn tại hoặc đã xử lý.'; end if;
  update public.wallet_accounts
    set withdrawal_pending_balance=withdrawal_pending_balance-v_req.amount,
        available_balance=available_balance+v_req.amount,updated_at=now()
    where user_id=v_req.user_id and withdrawal_pending_balance>=v_req.amount returning * into v_wallet;
  if not found then raise exception 'Sổ dư chờ rút không khớp. Cần đối soát.'; end if;
  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_req.user_id,'withdrawal_refund','credit',v_req.amount,v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,'withdrawal',v_req.id,'withdrawal-refund:'||v_req.id,'Hoàn lại số dư do từ chối yêu cầu rút');
  update public.withdrawal_requests set status='rejected',admin_note=left(coalesce(p_note,''),1000),processed_at=now(),processed_by=auth.uid()
    where id=p_withdrawal_id;
end;
$$;

-- Buy exactly the seller's listed price. A partial payment is never accepted.
create or replace function public.chogame_purchase_product(p_product_id uuid, p_idempotency_key text)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_product public.products%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_order_id uuid;
  v_existing uuid;
  v_price bigint;
  v_fee bigint;
  v_seller_amount bigint;
  v_code text;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if nullif(trim(p_idempotency_key),'') is null then raise exception 'Thiếu mã chống tạo đơn trùng.'; end if;
  select reference_id into v_existing from public.wallet_ledger
    where user_id=v_uid and idempotency_key=trim(p_idempotency_key) and entry_type='purchase_hold';
  if v_existing is not null then return v_existing; end if;
  select * into v_settings from public.chogame_platform_settings where id=1;
  if not coalesce(v_settings.wallet_enabled,false) then
    raise exception 'Thanh toán bằng ví chưa được bật. CHỢGAME cần kết nối và kiểm thử đối tác thanh toán trước.';
  end if;
  select * into v_product from public.products where id=p_product_id and status='approved' for update;
  if not found then raise exception 'Sản phẩm không còn được bán hoặc chưa được duyệt.'; end if;
  if v_product.seller_id=v_uid then raise exception 'Không thể tự mua sản phẩm của mình.'; end if;
  v_price := round(v_product.price)::bigint;
  if v_price <= 0 or v_product.price <> v_price then raise exception 'Giá sản phẩm không hợp lệ.'; end if;
  insert into public.wallet_accounts(user_id) values(v_uid) on conflict(user_id) do nothing;
  select * into v_wallet from public.wallet_accounts where user_id=v_uid for update;
  if v_wallet.available_balance < v_price then
    raise exception 'Số dư không đủ. Cần đủ % để thanh toán toàn bộ giá niêm yết.', v_price;
  end if;
  update public.wallet_accounts
    set available_balance=available_balance-v_price,
        held_balance=held_balance+v_price,updated_at=now()
    where user_id=v_uid returning * into v_wallet;
  v_code := 'CG-MDH-' || to_char(clock_timestamp(),'YYMMDDHH24MISS') || upper(substr(replace(gen_random_uuid()::text,'-',''),1,4));
  insert into public.orders(order_code,product_id,buyer_id,seller_id,amount,transfer_content,status,paid_confirmed_at)
  values(v_code,v_product.id,v_uid,v_product.seller_id,v_price,replace(v_code,'-',''),'paid_confirmed',now())
  returning id into v_order_id;
  v_fee := round(v_price * coalesce(v_settings.commission_percent,5.00) / 100.0)::bigint;
  v_seller_amount := v_price-v_fee;
  insert into public.order_escrows(order_id,buyer_id,seller_id,gross_amount,commission_percent,commission_amount,seller_amount,status)
  values(v_order_id,v_uid,v_product.seller_id,v_price,v_settings.commission_percent,v_fee,v_seller_amount,'held');
  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_uid,'purchase_hold','hold',v_price,v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,'order',v_order_id,trim(p_idempotency_key),'Thanh toán đủ giá niêm yết; tiền đang được giữ cho đơn hàng');
  return v_order_id;
end;
$$;

create or replace function public.chogame_confirm_order_handover(p_order_id uuid)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_uid uuid := auth.uid(); v_escrow public.order_escrows%rowtype;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  select * into v_escrow from public.order_escrows where order_id=p_order_id for update;
  if not found then raise exception 'Không tìm thấy giao dịch giữ tiền.'; end if;
  if v_escrow.status not in ('held','awaiting_admin_release') then raise exception 'Đơn không còn ở trạng thái chờ xác nhận.'; end if;
  if v_uid=v_escrow.buyer_id then
    update public.order_escrows set buyer_confirmed=true where order_id=p_order_id;
  elsif v_uid=v_escrow.seller_id then
    update public.order_escrows set seller_confirmed=true where order_id=p_order_id;
  else
    raise exception 'Bạn không thuộc đơn hàng này.';
  end if;
  update public.order_escrows set status='awaiting_admin_release'
    where order_id=p_order_id and buyer_confirmed=true and seller_confirmed=true and status='held';
  return (select status from public.order_escrows where order_id=p_order_id);
end;
$$;

create or replace function public.chogame_admin_release_escrow(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_e public.order_escrows%rowtype; v_settings public.chogame_platform_settings%rowtype; v_buyer public.wallet_accounts%rowtype; v_seller public.wallet_accounts%rowtype;
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  select * into v_settings from public.chogame_platform_settings where id=1;
  if not coalesce(v_settings.wallet_enabled,false) or not coalesce(v_settings.withdrawals_enabled,false) then
    raise exception 'Chưa bật quyết toán: cần đối tác thanh toán/chi trả phù hợp.';
  end if;
  select * into v_e from public.order_escrows where order_id=p_order_id for update;
  if not found or v_e.status <> 'awaiting_admin_release' or not v_e.buyer_confirmed or not v_e.seller_confirmed then
    raise exception 'Chỉ được duyệt chi khi hai bên đã xác nhận bàn giao.';
  end if;
  insert into public.wallet_accounts(user_id) values(v_e.buyer_id) on conflict(user_id) do nothing;
  insert into public.wallet_accounts(user_id) values(v_e.seller_id) on conflict(user_id) do nothing;
  update public.wallet_accounts set held_balance=held_balance-v_e.gross_amount,updated_at=now()
    where user_id=v_e.buyer_id and held_balance>=v_e.gross_amount returning * into v_buyer;
  if not found then raise exception 'Số tiền đang giữ không khớp. Cần đối soát.'; end if;
  update public.wallet_accounts set available_balance=available_balance+v_e.seller_amount,updated_at=now()
    where user_id=v_e.seller_id returning * into v_seller;
  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values
    (v_e.buyer_id,'escrow_release','release',v_e.gross_amount,v_buyer.available_balance,v_buyer.held_balance,v_buyer.withdrawal_pending_balance,'order',p_order_id,'buyer-release:'||p_order_id,'Kết thúc khoản tiền đang giữ'),
    (v_e.seller_id,'escrow_release','credit',v_e.seller_amount,v_seller.available_balance,v_seller.held_balance,v_seller.withdrawal_pending_balance,'order',p_order_id,'seller-credit:'||p_order_id,'Tiền bán hàng sau khi trừ phí nền tảng');
  insert into public.platform_fee_ledger(order_id,gross_amount,commission_percent,fee_amount,seller_amount)
  values(p_order_id,v_e.gross_amount,v_e.commission_percent,v_e.commission_amount,v_e.seller_amount)
  on conflict(order_id) do nothing;
  update public.order_escrows set status='released',released_at=now(),released_by=auth.uid() where order_id=p_order_id;
  update public.orders set status='completed' where id=p_order_id;
end;
$$;

create or replace function public.chogame_admin_refund_escrow(p_order_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_e public.order_escrows%rowtype; v_buyer public.wallet_accounts%rowtype;
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  select * into v_e from public.order_escrows where order_id=p_order_id for update;
  if not found or v_e.status not in ('held','awaiting_admin_release','disputed') then raise exception 'Đơn không thể hoàn tiền ở trạng thái hiện tại.'; end if;
  update public.wallet_accounts
    set held_balance=held_balance-v_e.gross_amount,
        available_balance=available_balance+v_e.gross_amount,updated_at=now()
    where user_id=v_e.buyer_id and held_balance>=v_e.gross_amount returning * into v_buyer;
  if not found then raise exception 'Số tiền đang giữ không khớp. Cần đối soát.'; end if;
  insert into public.wallet_ledger(user_id,entry_type,direction,amount,available_after,held_after,withdrawal_pending_after,reference_type,reference_id,idempotency_key,description)
  values(v_e.buyer_id,'escrow_refund','credit',v_e.gross_amount,v_buyer.available_balance,v_buyer.held_balance,v_buyer.withdrawal_pending_balance,'order',p_order_id,'refund:'||p_order_id,'Hoàn lại tiền đơn hàng: '||left(coalesce(p_note,''),500));
  update public.order_escrows set status='refunded',refunded_at=now(),refunded_by=auth.uid(),admin_note=left(coalesce(p_note,''),1000) where order_id=p_order_id;
  update public.orders set status='cancelled' where id=p_order_id;
end;
$$;

create or replace function public.chogame_admin_set_commission(p_percent numeric)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  if p_percent is null or p_percent < 0 or p_percent > 100 then raise exception 'Phí nền tảng phải từ 0%% đến 100%%.'; end if;
  update public.chogame_platform_settings set commission_percent=round(p_percent,2),updated_at=now(),updated_by=auth.uid() where id=1;
end;
$$;

-- Restrict RPC execution to authenticated sessions; every admin RPC checks is_admin().
revoke all on function public.chogame_request_deposit(bigint) from public, anon;
revoke all on function public.chogame_admin_confirm_deposit(uuid,text) from public, anon;
revoke all on function public.chogame_admin_reject_deposit(uuid,text) from public, anon;
revoke all on function public.chogame_request_withdrawal(bigint) from public, anon;
revoke all on function public.chogame_admin_complete_withdrawal(uuid,text) from public, anon;
revoke all on function public.chogame_admin_reject_withdrawal(uuid,text) from public, anon;
revoke all on function public.chogame_purchase_product(uuid,text) from public, anon;
revoke all on function public.chogame_confirm_order_handover(uuid) from public, anon;
revoke all on function public.chogame_admin_release_escrow(uuid) from public, anon;
revoke all on function public.chogame_admin_refund_escrow(uuid,text) from public, anon;
revoke all on function public.chogame_admin_set_commission(numeric) from public, anon;
revoke all on function public.chogame_is_admin() from public, anon;
grant execute on function public.chogame_is_admin() to authenticated;

grant execute on function public.chogame_request_deposit(bigint) to authenticated;
grant execute on function public.chogame_admin_confirm_deposit(uuid,text) to authenticated;
grant execute on function public.chogame_admin_reject_deposit(uuid,text) to authenticated;
grant execute on function public.chogame_request_withdrawal(bigint) to authenticated;
grant execute on function public.chogame_admin_complete_withdrawal(uuid,text) to authenticated;
grant execute on function public.chogame_admin_reject_withdrawal(uuid,text) to authenticated;
grant execute on function public.chogame_purchase_product(uuid,text) to authenticated;
grant execute on function public.chogame_confirm_order_handover(uuid) to authenticated;
grant execute on function public.chogame_admin_release_escrow(uuid) to authenticated;
grant execute on function public.chogame_admin_refund_escrow(uuid,text) to authenticated;
grant execute on function public.chogame_admin_set_commission(numeric) to authenticated;

-- Initial zero wallet row on first use is created by the RPCs. No balances are fabricated.

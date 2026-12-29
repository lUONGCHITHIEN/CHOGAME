-- CHOGAME Admin payments hub and platform revenue cash-out.
-- This baseline includes the final hardened state represented by the following historical migration versions.
-- All money-moving operations are admin-only SECURITY DEFINER RPCs.
-- Direct authenticated table writes are intentionally not granted.

create table if not exists public.chogame_platform_withdrawals (
  id uuid primary key default gen_random_uuid(),
  request_code text not null unique,
  amount bigint not null check (amount > 0),
  bank_code text not null,
  bank_account text not null,
  account_name text not null,
  status text not null default 'pending'
    check (status in ('pending','processing','paid','rejected','cancelled','failed','reconcile_required')),
  provider_reference text unique,
  proof_path text,
  admin_note text,
  created_by uuid not null references auth.users(id),
  processed_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  processed_at timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.chogame_platform_withdrawals
  drop constraint if exists chogame_platform_withdrawals_status_check;
alter table public.chogame_platform_withdrawals
  add constraint chogame_platform_withdrawals_status_check
  check (status in ('pending','processing','paid','rejected','cancelled','failed','reconcile_required'));

create index if not exists chogame_platform_withdrawals_created_idx
  on public.chogame_platform_withdrawals(created_at desc);

alter table public.chogame_platform_withdrawals enable row level security;
revoke all on public.chogame_platform_withdrawals from anon, authenticated;
grant select on public.chogame_platform_withdrawals to authenticated;

drop policy if exists chogame_platform_withdrawals_admin_read on public.chogame_platform_withdrawals;
create policy chogame_platform_withdrawals_admin_read
  on public.chogame_platform_withdrawals
  for select to authenticated
  using (public.chogame_is_admin());

create or replace function public.chogame_protect_platform_withdrawal()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op='DELETE' then
    raise exception 'Không được xóa lịch sử rút doanh thu sàn.';
  end if;

  if tg_op='UPDATE' then
    if new.id is distinct from old.id
       or new.request_code is distinct from old.request_code
       or new.amount is distinct from old.amount
       or new.bank_code is distinct from old.bank_code
       or new.bank_account is distinct from old.bank_account
       or new.account_name is distinct from old.account_name
       or new.created_by is distinct from old.created_by
       or new.created_at is distinct from old.created_at then
      raise exception 'Không được thay đổi số tiền, tài khoản nhận hoặc thông tin gốc của lệnh rút.';
    end if;

    if old.status not in ('pending','processing','reconcile_required') then
      raise exception 'Lệnh rút đã kết thúc, không thể chỉnh sửa.';
    end if;

    if old.status='processing' and new.status not in ('paid','failed','reconcile_required') then
      raise exception 'Lệnh đang gửi ngân hàng, chỉ được cập nhật theo kết quả đối soát.';
    end if;

    if old.status='reconcile_required' and new.status not in ('processing','paid','failed') then
      raise exception 'Lệnh cần đối soát, không được hủy trực tiếp.';
    end if;

    if new.status not in ('pending','processing','paid','rejected','cancelled','failed','reconcile_required') then
      raise exception 'Trạng thái lệnh rút không hợp lệ.';
    end if;

    if new.status='paid'
       and (nullif(btrim(new.provider_reference),'') is null or nullif(btrim(new.proof_path),'') is null) then
      raise exception 'Lệnh rút thành công phải có mã giao dịch và chứng từ.';
    end if;

    if new.status in ('rejected','cancelled','failed')
       and nullif(btrim(new.admin_note),'') is null then
      raise exception 'Lệnh rút bị từ chối, hủy hoặc thất bại phải ghi lý do.';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists chogame_protect_platform_withdrawal_update on public.chogame_platform_withdrawals;
create trigger chogame_protect_platform_withdrawal_update
before update on public.chogame_platform_withdrawals
for each row execute function public.chogame_protect_platform_withdrawal();

drop trigger if exists chogame_protect_platform_withdrawal_delete on public.chogame_platform_withdrawals;
create trigger chogame_protect_platform_withdrawal_delete
before delete on public.chogame_platform_withdrawals
for each row execute function public.chogame_protect_platform_withdrawal();

create or replace function public.chogame_admin_get_finance_overview()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_commission bigint := 0;
  v_penalties bigint := 0;
  v_earned bigint := 0;
  v_platform_paid bigint := 0;
  v_platform_reserved bigint := 0;
  v_revenue_cap bigint := 0;
  v_confirmed_deposits bigint := 0;
  v_member_paid_withdrawals bigint := 0;
  v_bank_cash_estimate bigint := 0;
  v_wallet_available bigint := 0;
  v_wallet_held bigint := 0;
  v_wallet_pending bigint := 0;
  v_wallet_liability bigint := 0;
  v_cash_surplus bigint := 0;
  v_available bigint := 0;
  v_active_escrow bigint := 0;
  v_bank_in bigint := 0;
  v_bank_unmatched bigint := 0;
begin
  if auth.uid() is null or not public.chogame_is_admin() then
    raise exception 'Không có quyền xem báo cáo tài chính.';
  end if;

  select coalesce(sum(fee_amount),0)::bigint into v_commission
  from public.platform_fee_ledger;

  select coalesce(sum(collected_amount),0)::bigint into v_penalties
  from public.chogame_account_penalties;

  v_earned := v_commission + v_penalties;

  select coalesce(sum(amount),0)::bigint into v_platform_paid
  from public.chogame_platform_withdrawals where status='paid';

  select coalesce(sum(amount),0)::bigint into v_platform_reserved
  from public.chogame_platform_withdrawals
  where status in ('pending','processing','reconcile_required');

  select coalesce(sum(amount),0)::bigint into v_confirmed_deposits
  from public.deposit_requests where status='confirmed';

  select coalesce(sum(amount),0)::bigint into v_member_paid_withdrawals
  from public.withdrawal_requests where status='paid';

  select coalesce(sum(available_balance),0)::bigint,
         coalesce(sum(held_balance),0)::bigint,
         coalesce(sum(withdrawal_pending_balance),0)::bigint
  into v_wallet_available,v_wallet_held,v_wallet_pending
  from public.wallet_accounts;

  v_wallet_liability := v_wallet_available + v_wallet_held + v_wallet_pending;
  v_bank_cash_estimate := v_confirmed_deposits - v_member_paid_withdrawals - v_platform_paid;
  v_revenue_cap := greatest(0,v_earned-v_platform_paid-v_platform_reserved);
  v_cash_surplus := v_bank_cash_estimate-v_wallet_liability-v_platform_reserved;
  v_available := greatest(0,least(v_revenue_cap,v_cash_surplus));

  select coalesce(sum(gross_amount),0)::bigint into v_active_escrow
  from public.order_escrows
  where status in ('held','awaiting_admin_release','disputed');

  select coalesce(sum(transfer_amount),0)::bigint,
         count(*) filter (where status not in ('matched','duplicate'))::bigint
  into v_bank_in,v_bank_unmatched
  from public.chogame_bank_transactions;

  return jsonb_build_object(
    'commission_revenue',v_commission,
    'collected_penalties',v_penalties,
    'platform_earned',v_earned,
    'platform_withdrawn',v_platform_paid,
    'platform_reserved',v_platform_reserved,
    'revenue_cap_available',v_revenue_cap,
    'confirmed_deposits',v_confirmed_deposits,
    'member_paid_withdrawals',v_member_paid_withdrawals,
    'bank_cash_estimate',v_bank_cash_estimate,
    'member_wallet_available',v_wallet_available,
    'member_wallet_held',v_wallet_held,
    'member_wallet_withdrawal_pending',v_wallet_pending,
    'member_wallet_liability',v_wallet_liability,
    'cash_surplus_after_member_liabilities',v_cash_surplus,
    'cash_shortfall',greatest(0,-v_cash_surplus),
    'platform_available',v_available,
    'member_cash_obligations',v_wallet_liability,
    'active_escrow_gross',v_active_escrow,
    'sepay_inbound_recorded',v_bank_in,
    'sepay_unmatched_count',v_bank_unmatched,
    'calculated_at',now(),
    'currency','VND'
  );
end;
$$;

create or replace function public.chogame_admin_request_platform_withdrawal(p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_settings public.chogame_platform_settings%rowtype;
  v_earned bigint := 0;
  v_platform_paid bigint := 0;
  v_platform_reserved bigint := 0;
  v_confirmed_deposits bigint := 0;
  v_member_paid_withdrawals bigint := 0;
  v_wallet_liability bigint := 0;
  v_bank_cash_estimate bigint := 0;
  v_revenue_cap bigint := 0;
  v_cash_surplus bigint := 0;
  v_available bigint := 0;
  v_id uuid;
  v_code text;
begin
  if auth.uid() is null or not public.chogame_is_admin() then
    raise exception 'Không có quyền tạo yêu cầu rút doanh thu sàn.';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'Số tiền rút phải lớn hơn 0.';
  end if;

  select * into v_settings
  from public.chogame_platform_settings
  where id=1
  for update;

  if not found
     or nullif(btrim(v_settings.payout_bank_code),'') is null
     or nullif(btrim(v_settings.payout_bank_account),'') is null
     or nullif(btrim(v_settings.payout_account_name),'') is null then
    raise exception 'Chưa cấu hình tài khoản nhận doanh thu sàn.';
  end if;

  select coalesce(sum(fee_amount),0)::bigint into v_earned
  from public.platform_fee_ledger;

  v_earned := v_earned + (
    select coalesce(sum(collected_amount),0)::bigint
    from public.chogame_account_penalties
  );

  select coalesce(sum(amount),0)::bigint into v_platform_paid
  from public.chogame_platform_withdrawals where status='paid';

  select coalesce(sum(amount),0)::bigint into v_platform_reserved
  from public.chogame_platform_withdrawals
  where status in ('pending','processing','reconcile_required');

  select coalesce(sum(amount),0)::bigint into v_confirmed_deposits
  from public.deposit_requests where status='confirmed';

  select coalesce(sum(amount),0)::bigint into v_member_paid_withdrawals
  from public.withdrawal_requests where status='paid';

  select coalesce(sum(available_balance+held_balance+withdrawal_pending_balance),0)::bigint
  into v_wallet_liability from public.wallet_accounts;

  v_bank_cash_estimate := v_confirmed_deposits-v_member_paid_withdrawals-v_platform_paid;
  v_revenue_cap := greatest(0,v_earned-v_platform_paid-v_platform_reserved);
  v_cash_surplus := v_bank_cash_estimate-v_wallet_liability-v_platform_reserved;
  v_available := greatest(0,least(v_revenue_cap,v_cash_surplus));

  if p_amount > v_available then
    raise exception 'Số tiền vượt doanh thu có thể rút sau khi bảo đảm nghĩa vụ ví thành viên. Hiện có thể rút tối đa % đồng.',v_available;
  end if;

  v_code := 'CGS-RUT-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));

  insert into public.chogame_platform_withdrawals(
    request_code,amount,bank_code,bank_account,account_name,status,created_by
  ) values (
    v_code,p_amount,v_settings.payout_bank_code,v_settings.payout_bank_account,
    v_settings.payout_account_name,'pending',auth.uid()
  ) returning id into v_id;

  return jsonb_build_object(
    'id',v_id,'request_code',v_code,'amount',p_amount,
    'bank_code',v_settings.payout_bank_code,
    'bank_account',v_settings.payout_bank_account,
    'account_name',v_settings.payout_account_name,
    'status','pending','available_after_request',v_available-p_amount
  );
end;
$$;

create or replace function public.chogame_admin_complete_platform_withdrawal(
  p_withdrawal_id uuid,
  p_provider_reference text,
  p_proof_path text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request public.chogame_platform_withdrawals%rowtype;
  v_prefix text;
begin
  if auth.uid() is null or not public.chogame_is_admin() then
    raise exception 'Không có quyền xác nhận rút doanh thu sàn.';
  end if;
  if nullif(btrim(p_provider_reference),'') is null then
    raise exception 'Cần mã tham chiếu giao dịch chuyển khoản thực tế.';
  end if;

  select * into v_request
  from public.chogame_platform_withdrawals
  where id=p_withdrawal_id
  for update;

  if not found or v_request.status not in ('pending','processing') then
    raise exception 'Yêu cầu rút không tồn tại hoặc đã xử lý.';
  end if;

  v_prefix := 'platform-withdrawals/' || p_withdrawal_id::text || '/';
  if p_proof_path is null
     or left(p_proof_path,length(v_prefix)) <> v_prefix
     or not exists (
       select 1 from storage.objects
       where bucket_id='chogame-payout-proofs' and name=p_proof_path
     ) then
    raise exception 'Cần tải chứng từ chuyển khoản vào đúng thư mục của yêu cầu rút.';
  end if;

  update public.chogame_platform_withdrawals
  set status='paid',
      provider_reference=btrim(p_provider_reference),
      proof_path=p_proof_path,
      processed_by=auth.uid(),
      processed_at=now(),
      updated_at=now(),
      admin_note=null
  where id=p_withdrawal_id;
end;
$$;

create or replace function public.chogame_admin_reject_platform_withdrawal(
  p_withdrawal_id uuid,
  p_note text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not public.chogame_is_admin() then
    raise exception 'Không có quyền từ chối yêu cầu rút doanh thu sàn.';
  end if;
  if nullif(btrim(p_note),'') is null then
    raise exception 'Cần nhập lý do từ chối.';
  end if;

  update public.chogame_platform_withdrawals
  set status='rejected',
      admin_note=left(btrim(p_note),1000),
      processed_by=auth.uid(),
      processed_at=now(),
      updated_at=now()
  where id=p_withdrawal_id
    and status='pending';

  if not found then
    raise exception 'Chỉ hủy được lệnh đang chờ xử lý; lệnh gửi ngân hàng phải đợi kết quả hoặc đối soát.';
  end if;
end;
$$;

revoke all on function public.chogame_admin_get_finance_overview() from public,anon;
revoke all on function public.chogame_admin_request_platform_withdrawal(bigint) from public,anon;
revoke all on function public.chogame_admin_complete_platform_withdrawal(uuid,text,text) from public,anon;
revoke all on function public.chogame_admin_reject_platform_withdrawal(uuid,text) from public,anon;
grant execute on function public.chogame_admin_get_finance_overview() to authenticated;
grant execute on function public.chogame_admin_request_platform_withdrawal(bigint) to authenticated;
grant execute on function public.chogame_admin_complete_platform_withdrawal(uuid,text,text) to authenticated;
grant execute on function public.chogame_admin_reject_platform_withdrawal(uuid,text) to authenticated;

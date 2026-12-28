-- Block manual seller withdrawals until a real bank/partner payout API is deployed.
create or replace function public.chogame_request_withdrawal(p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Vui lòng đăng nhập.';
  end if;

  raise exception 'Rút tiền tự động hiện đang tạm khóa. CHỢGAME chưa kết nối API chi hộ ngân hàng; số dư của bạn vẫn được giữ nguyên trong ví.';
end;
$$;

-- Retain the audit table, but no client can create/complete/reject platform cashouts
-- until a provider adapter performs the transfer and verifies the provider result.
revoke all on function public.chogame_admin_request_platform_withdrawal(bigint) from public,anon,authenticated;
revoke all on function public.chogame_admin_complete_platform_withdrawal(uuid,text,text) from public,anon,authenticated;
revoke all on function public.chogame_admin_reject_platform_withdrawal(uuid,text) from public,anon,authenticated;

-- Prevent legacy manual member payout: Admin may still reject and refund old pending rows.
revoke all on function public.chogame_admin_approve_withdrawal(uuid) from public,anon,authenticated;
revoke all on function public.chogame_admin_complete_withdrawal(uuid,text,text) from public,anon,authenticated;

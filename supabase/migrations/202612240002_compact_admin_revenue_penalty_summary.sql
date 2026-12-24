-- Keep the Admin revenue summary limited to two lifetime totals.
-- Legacy payout records remain untouched; they are no longer part of this report.
create or replace function public.chogame_admin_get_revenue_summary()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_total_fee bigint := 0;
  v_total_penalties bigint := 0;
begin
  if auth.uid() is null or not public.chogame_is_admin() then
    raise exception 'Không có quyền xem báo cáo doanh thu.';
  end if;

  select coalesce(sum(fee_amount),0)::bigint
  into v_total_fee
  from public.platform_fee_ledger;

  select coalesce(sum(penalty_amount),0)::bigint
  into v_total_penalties
  from public.chogame_account_penalties;

  return jsonb_build_object(
    'total_platform_revenue',v_total_fee,
    'total_penalties',v_total_penalties,
    'currency','VND',
    'calculated_at',now()
  );
end;
$function$;

-- Add the all-time total of recorded account penalties to the Admin revenue summary.
-- Includes amounts already collected and amounts still outstanding.
create or replace function public.chogame_admin_get_revenue_summary()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_total_fee bigint := 0;
  v_success_fee bigint := 0;
  v_failed_fee bigint := 0;
  v_success_gmv bigint := 0;
  v_success_orders bigint := 0;
  v_failed_orders bigint := 0;
  v_month_fee bigint := 0;
  v_pending_payout bigint := 0;
  v_paid_payout bigint := 0;
  v_held_amount bigint := 0;
  v_total_penalties bigint := 0;
begin
  if auth.uid() is null or not public.chogame_is_admin() then
    raise exception 'Không có quyền xem báo cáo doanh thu.';
  end if;

  select
    coalesce(sum(p.fee_amount),0)::bigint,
    coalesce(sum(p.fee_amount) filter (where e.status='released'),0)::bigint,
    coalesce(sum(p.fee_amount) filter (where e.status='refunded'),0)::bigint,
    coalesce(sum(p.gross_amount) filter (where e.status='released'),0)::bigint,
    count(*) filter (where e.status='released'),
    count(*) filter (where e.status='refunded' and p.fee_amount>0),
    coalesce(sum(p.fee_amount) filter (
      where date_trunc('month',p.created_at)=date_trunc('month',now())
    ),0)::bigint
  into v_total_fee,v_success_fee,v_failed_fee,v_success_gmv,
       v_success_orders,v_failed_orders,v_month_fee
  from public.platform_fee_ledger p
  left join public.order_escrows e on e.order_id=p.order_id;

  select
    coalesce(sum(amount) filter (where status='pending'),0)::bigint,
    coalesce(sum(amount) filter (where status='paid'),0)::bigint
  into v_pending_payout,v_paid_payout
  from public.platform_payout_requests;

  select coalesce(sum(gross_amount),0)::bigint
  into v_held_amount
  from public.order_escrows
  where status in ('held','awaiting_admin_release','disputed');

  select coalesce(sum(penalty_amount),0)::bigint
  into v_total_penalties
  from public.chogame_account_penalties;

  return jsonb_build_object(
    'total_platform_revenue',v_total_fee,
    'successful_transaction_fees',v_success_fee,
    'failed_transaction_fees',v_failed_fee,
    'successful_transaction_value',v_success_gmv,
    'successful_order_count',v_success_orders,
    'failed_order_fee_count',v_failed_orders,
    'current_month_platform_revenue',v_month_fee,
    'currently_held_amount',v_held_amount,
    'pending_platform_payout',v_pending_payout,
    'paid_platform_payout',v_paid_payout,
    'available_platform_payout',v_total_fee-v_pending_payout-v_paid_payout,
    'total_penalties',v_total_penalties,
    'currency','VND',
    'calculated_at',now()
  );
end;
$function$;

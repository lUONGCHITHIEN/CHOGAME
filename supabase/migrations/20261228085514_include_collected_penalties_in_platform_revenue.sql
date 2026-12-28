CREATE OR REPLACE FUNCTION public.chogame_admin_get_revenue_summary()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_commission_revenue bigint := 0;
  v_collected_penalties bigint := 0;
  v_total_penalties bigint := 0;
  v_outstanding_penalties bigint := 0;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền xem báo cáo doanh thu.';
  END IF;

  SELECT coalesce(sum(fee_amount), 0)::bigint
  INTO v_commission_revenue
  FROM public.platform_fee_ledger;

  SELECT
    coalesce(sum(collected_amount), 0)::bigint,
    coalesce(sum(penalty_amount), 0)::bigint,
    coalesce(sum(outstanding_amount), 0)::bigint
  INTO v_collected_penalties, v_total_penalties, v_outstanding_penalties
  FROM public.chogame_account_penalties;

  RETURN jsonb_build_object(
    'total_platform_revenue', v_commission_revenue + v_collected_penalties,
    'total_commission_revenue', v_commission_revenue,
    'total_collected_penalties', v_collected_penalties,
    'total_penalties', v_total_penalties,
    'total_outstanding_penalties', v_outstanding_penalties,
    'currency', 'VND',
    'calculated_at', now()
  );
END;
$function$;

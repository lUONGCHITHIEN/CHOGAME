CREATE OR REPLACE FUNCTION public.chogame_seed_order_payout()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  INSERT INTO public.chogame_order_payouts(
    order_id,seller_id,gross_amount,commission_percent,commission_amount,seller_amount,status
  ) VALUES(
    NEW.order_id,NEW.seller_id,NEW.gross_amount,NEW.commission_percent,
    NEW.commission_amount,NEW.seller_amount,'pending'
  )
  ON CONFLICT(order_id) DO NOTHING;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_set_order_payout_method()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF NEW.status='paid' THEN
    NEW.settlement_method :=
      CASE WHEN NULLIF(btrim(NEW.proof_path),'') IS NOT NULL
        THEN 'bank_transfer' ELSE COALESCE(NEW.settlement_method,'internal_wallet') END;
    NEW.settled_at:=COALESCE(NEW.settled_at,NEW.confirmed_at,now());
  ELSIF NEW.status='wallet_credited' THEN
    NEW.settlement_method:='internal_wallet';
    NEW.settled_at:=COALESCE(NEW.settled_at,now());
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.chogame_seed_order_payout() FROM PUBLIC,anon,authenticated;
REVOKE EXECUTE ON FUNCTION public.chogame_set_order_payout_method() FROM PUBLIC,anon,authenticated;

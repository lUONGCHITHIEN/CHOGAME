ALTER TABLE public.chogame_order_payouts
  DROP CONSTRAINT IF EXISTS chogame_order_payouts_status_check;

ALTER TABLE public.chogame_order_payouts
  ADD CONSTRAINT chogame_order_payouts_status_check
  CHECK (status IN ('pending','paid','wallet_credited','cancelled'));

ALTER TABLE public.chogame_order_payouts
  ADD COLUMN IF NOT EXISTS settlement_method text,
  ADD COLUMN IF NOT EXISTS settled_at timestamptz;

ALTER TABLE public.chogame_order_payouts
  ADD CONSTRAINT chogame_order_payouts_settlement_method_check
  CHECK (settlement_method IS NULL OR settlement_method IN ('bank_transfer','internal_wallet'));

CREATE OR REPLACE FUNCTION public.chogame_set_order_payout_method()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.status = 'paid' AND NULLIF(btrim(NEW.proof_path),'') IS NOT NULL THEN
    NEW.settlement_method := 'bank_transfer';
    NEW.settled_at := COALESCE(NEW.settled_at, NEW.confirmed_at, now());
  ELSIF NEW.status = 'wallet_credited' THEN
    NEW.settlement_method := 'internal_wallet';
    NEW.settled_at := COALESCE(NEW.settled_at, now());
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.chogame_set_order_payout_method() FROM PUBLIC,anon,authenticated;

DROP TRIGGER IF EXISTS chogame_set_order_payout_method_before_write
  ON public.chogame_order_payouts;
CREATE TRIGGER chogame_set_order_payout_method_before_write
BEFORE INSERT OR UPDATE OF status,proof_path,confirmed_at,settled_at
ON public.chogame_order_payouts
FOR EACH ROW
EXECUTE FUNCTION public.chogame_set_order_payout_method();

-- Reconcile the old settlement flow: if the seller's wallet ledger already
-- contains the exact seller-net credit for a released order, this is an
-- internal wallet credit, not a pending bank transfer. Never pay it twice.
WITH legacy_credits AS (
  SELECT DISTINCT ON (p.id)
    p.id AS payout_id,
    l.created_at AS credited_at
  FROM public.chogame_order_payouts p
  JOIN public.order_escrows e ON e.order_id=p.order_id AND e.status='released'
  JOIN public.wallet_ledger l
    ON l.user_id=p.seller_id
   AND l.reference_type='order'
   AND l.reference_id=p.order_id
   AND l.entry_type='escrow_release'
   AND l.direction='credit'
   AND l.amount=p.seller_amount
  WHERE p.status='pending'
  ORDER BY p.id,l.created_at DESC,l.id DESC
)
UPDATE public.chogame_order_payouts p
SET status='wallet_credited',
    settlement_method='internal_wallet',
    settled_at=legacy_credits.credited_at,
    updated_at=now()
FROM legacy_credits
WHERE p.id=legacy_credits.payout_id;

-- Existing proof-backed payouts are explicitly labelled as bank transfers.
UPDATE public.chogame_order_payouts
SET settlement_method='bank_transfer',
    settled_at=COALESCE(settled_at,confirmed_at,updated_at)
WHERE status='paid' AND NULLIF(btrim(proof_path),'') IS NOT NULL;

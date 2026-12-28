CREATE OR REPLACE FUNCTION public.chogame_finalize_expired_auctions()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_auction public.chogame_auctions%rowtype;
  v_product public.products%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_settings public.chogame_platform_settings%rowtype;
  v_order_id uuid;
  v_fee bigint;
  v_seller_amount bigint;
  v_processed integer := 0;
BEGIN
  SELECT * INTO v_settings
  FROM public.chogame_platform_settings
  WHERE id=1;

  FOR v_auction IN
    SELECT a.*
    FROM public.chogame_auctions a
    JOIN public.products p ON p.id=a.product_id
    WHERE
      (a.status='active' AND a.ends_at<=clock_timestamp())
      OR
      (a.status='active' AND p.status<>'approved')
      OR
      (a.status='waiting_first_bid' AND p.status NOT IN ('approved','pending'))
    ORDER BY COALESCE(a.ends_at,a.created_at)
    FOR UPDATE OF a SKIP LOCKED
  LOOP
    SELECT * INTO v_product
    FROM public.products
    WHERE id=v_auction.product_id
    FOR UPDATE;

    IF NOT FOUND OR v_product.status<>'approved' THEN
      IF v_auction.highest_bidder_id IS NOT NULL AND v_auction.bid_count>0 THEN
        UPDATE public.wallet_accounts
        SET available_balance=available_balance+v_auction.current_price,
            held_balance=held_balance-v_auction.current_price,
            updated_at=now()
        WHERE user_id=v_auction.highest_bidder_id
          AND held_balance>=v_auction.current_price
        RETURNING * INTO v_wallet;

        IF NOT FOUND THEN
          RAISE EXCEPTION 'Không thể hoàn khoản giữ giá của phiên đấu giá %.',v_auction.id;
        END IF;

        INSERT INTO public.wallet_ledger(
          user_id,entry_type,direction,amount,available_after,held_after,
          withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
        )
        VALUES(
          v_auction.highest_bidder_id,'auction_bid_release','release',v_auction.current_price,
          v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,
          'auction',v_auction.id,'auction-cancel-release:'||v_auction.id::text,
          'Hoàn khoản giữ giá do tin đấu giá bị gỡ trước khi kết thúc'
        );
      END IF;

      UPDATE public.chogame_auctions
      SET status='cancelled',ended_at=now(),updated_at=now()
      WHERE id=v_auction.id;
      v_processed:=v_processed+1;
      CONTINUE;
    END IF;

    IF v_auction.status<>'active' OR v_auction.highest_bidder_id IS NULL OR v_auction.bid_count=0 THEN
      UPDATE public.chogame_auctions
      SET status='cancelled',ended_at=now(),updated_at=now()
      WHERE id=v_auction.id;
      v_processed:=v_processed+1;
      CONTINUE;
    END IF;

    SELECT * INTO v_wallet
    FROM public.wallet_accounts
    WHERE user_id=v_auction.highest_bidder_id
    FOR UPDATE;

    IF NOT FOUND OR v_wallet.held_balance<v_auction.current_price THEN
      RAISE EXCEPTION 'Số dư giữ không đủ để chốt phiên đấu giá %; cần Admin đối soát.',v_auction.id;
    END IF;

    v_fee:=round(v_auction.current_price*COALESCE(v_settings.commission_percent,5.00)/100.0)::bigint;
    v_seller_amount:=v_auction.current_price-v_fee;

    INSERT INTO public.orders(
      product_id,buyer_id,seller_id,amount,transfer_content,status,
      paid_confirmed_at,handover_deadline_at
    )
    VALUES(
      v_product.id,v_auction.highest_bidder_id,v_product.seller_id,
      v_auction.current_price,'','paid_confirmed',now(),now()+interval '24 hours'
    )
    RETURNING id INTO v_order_id;

    INSERT INTO public.order_escrows(
      order_id,buyer_id,seller_id,gross_amount,commission_percent,
      commission_amount,seller_amount,status
    )
    VALUES(
      v_order_id,v_auction.highest_bidder_id,v_product.seller_id,
      v_auction.current_price,COALESCE(v_settings.commission_percent,5.00),
      v_fee,v_seller_amount,'held'
    );

    UPDATE public.chogame_auctions
    SET status='ended',ended_at=now(),order_id=v_order_id,updated_at=now()
    WHERE id=v_auction.id;

    UPDATE public.products
    SET status='sold'
    WHERE id=v_product.id AND status='approved';

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Không thể khóa tin đấu giá sau khi chốt người thắng.';
    END IF;

    v_processed:=v_processed+1;
  END LOOP;

  RETURN v_processed;
END;
$function$;

-- Restore only the accidental pre-bid cancellation after verifying no bidder,
-- bids, timer, or generated order exists on this approved auction listing.
UPDATE public.chogame_auctions a
SET status='waiting_first_bid',
    ended_at=NULL,
    updated_at=now()
FROM public.products p
WHERE p.id=a.product_id
  AND p.product_code='CG-SP-981980F3'
  AND p.status='approved'
  AND p.listing_type='auction'
  AND a.status='cancelled'
  AND a.bid_count=0
  AND a.highest_bidder_id IS NULL
  AND a.started_at IS NULL
  AND a.ends_at IS NULL
  AND a.order_id IS NULL
  AND NOT EXISTS (
    SELECT 1 FROM public.chogame_auction_bids b WHERE b.auction_id=a.id
  );

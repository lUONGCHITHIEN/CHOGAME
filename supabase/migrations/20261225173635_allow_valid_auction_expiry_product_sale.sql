CREATE OR REPLACE FUNCTION public.chogame_guard_auction_product_edit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $$
DECLARE
  v_auction public.chogame_auctions%rowtype;
  v_is_admin boolean := COALESCE(public.chogame_is_admin(),false);
BEGIN
  IF OLD.listing_type <> 'auction' OR auth.uid() IS NULL OR v_is_admin THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_auction
  FROM public.chogame_auctions
  WHERE product_id=OLD.id
  FOR UPDATE;

  IF NOT FOUND THEN RETURN NEW; END IF;

  IF v_auction.status='ended'
     AND v_auction.order_id IS NOT NULL
     AND NEW.status='sold' THEN
    RETURN NEW;
  END IF;

  IF v_auction.bid_count > 0 OR v_auction.status IN ('active','ended') THEN
    IF NEW.game_name IS DISTINCT FROM OLD.game_name
       OR NEW.description IS DISTINCT FROM OLD.description
       OR NEW.price IS DISTINCT FROM OLD.price
       OR NEW.image_urls IS DISTINCT FROM OLD.image_urls
       OR NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION 'Phiên đấu giá đã có người tham gia hoặc đã kết thúc. Người bán không thể sửa hay gỡ tin này.';
    END IF;
  END IF;

  IF v_auction.status='waiting_first_bid'
     AND v_auction.bid_count=0
     AND NEW.price IS DISTINCT FROM OLD.price THEN
    UPDATE public.chogame_auctions
    SET starting_price=round(NEW.price)::bigint,
        current_price=round(NEW.price)::bigint,
        updated_at=now()
    WHERE id=v_auction.id;
  END IF;

  RETURN NEW;
END;
$$;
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

  IF v_auction.bid_count > 0 OR v_auction.status IN ('active','ended') THEN
    IF NEW.game_name IS DISTINCT FROM OLD.game_name
       OR NEW.description IS DISTINCT FROM OLD.description
       OR NEW.price IS DISTINCT FROM OLD.price
       OR NEW.image_urls IS DISTINCT FROM OLD.image_urls
       OR NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION 'Phiên đấu giá đã có người tham gia hoặc đã kết thúc. Người bán không thể sửa hay gỡ tin này.';
    END IF;
  END IF;

  IF v_auction.status='waiting_first_bid' AND v_auction.bid_count=0
     AND NEW.price IS DISTINCT FROM OLD.price THEN
    UPDATE public.chogame_auctions
    SET starting_price=round(NEW.price)::bigint,current_price=round(NEW.price)::bigint,updated_at=now()
    WHERE id=v_auction.id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS chogame_guard_auction_product_edit ON public.products;
CREATE TRIGGER chogame_guard_auction_product_edit
BEFORE UPDATE ON public.products
FOR EACH ROW EXECUTE FUNCTION public.chogame_guard_auction_product_edit();

CREATE OR REPLACE FUNCTION public.chogame_update_product(
  p_product_id uuid,p_game_name text,p_description text,p_price bigint
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $$
DECLARE
  v_product public.products%rowtype;
  v_uid uuid:=auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF nullif(trim(p_game_name),'') IS NULL OR length(trim(p_game_name))>100 THEN
    RAISE EXCEPTION 'Tên game không hợp lệ.';
  END IF;
  IF nullif(trim(p_description),'') IS NULL OR length(trim(p_description))<10 OR length(trim(p_description))>5000 THEN
    RAISE EXCEPTION 'Mô tả phải từ 10 đến 5.000 ký tự.';
  END IF;
  IF p_price IS NULL OR p_price<=0 THEN RAISE EXCEPTION 'Giá phải lớn hơn 0.'; END IF;
  SELECT * INTO v_product FROM public.products WHERE id=p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Không tìm thấy sản phẩm.'; END IF;
  IF v_product.seller_id<>v_uid AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Bạn không có quyền sửa sản phẩm này.';
  END IF;
  IF v_product.status='sold' THEN RAISE EXCEPTION 'Sản phẩm đã bán không thể chỉnh sửa.'; END IF;

  IF v_product.listing_type='auction' AND EXISTS (
    SELECT 1 FROM public.chogame_auctions a WHERE a.product_id=p_product_id
      AND (a.bid_count>0 OR a.status IN ('active','ended'))
  ) AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Phiên đấu giá đã có người tham gia. Không thể sửa tin đang đấu giá.';
  END IF;

  UPDATE public.products
  SET game_name=trim(p_game_name),description=trim(p_description),price=p_price,
      status='pending',rejection_reason=NULL
  WHERE id=p_product_id;
END;
$$;
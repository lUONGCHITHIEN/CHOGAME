CREATE OR REPLACE FUNCTION public.chogame_admin_list_auctions()
RETURNS TABLE(
  auction_id uuid,
  product_id uuid,
  product_code text,
  game_name text,
  product_status text,
  image_urls text[],
  seller_name text,
  starting_price bigint,
  current_price bigint,
  min_increment bigint,
  countdown_minutes smallint,
  auction_status text,
  highest_bidder_name text,
  bid_count integer,
  started_at timestamptz,
  ends_at timestamptz,
  ended_at timestamptz,
  order_id uuid,
  order_code text,
  order_status text,
  created_at timestamptz,
  bid_history jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF NOT COALESCE(public.chogame_is_admin(),false) THEN
    RAISE EXCEPTION 'Chỉ Admin mới được xem dữ liệu đấu giá.';
  END IF;

  RETURN QUERY
  SELECT
    a.id,
    a.product_id,
    p.product_code,
    p.game_name,
    p.status,
    p.image_urls,
    COALESCE(seller.full_name,'Chưa cập nhật'),
    a.starting_price,
    a.current_price,
    a.min_increment,
    a.countdown_minutes,
    a.status,
    CASE WHEN a.highest_bidder_id IS NULL THEN NULL
         ELSE COALESCE(leader.full_name,'Thành viên') END,
    a.bid_count,
    a.started_at,
    a.ends_at,
    a.ended_at,
    a.order_id,
    o.order_code,
    o.status,
    a.created_at,
    COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'amount',recent.amount,
          'created_at',recent.created_at,
          'bidder_name',COALESCE(recent.bidder_name,'Thành viên')
        )
        ORDER BY recent.created_at DESC,recent.bid_no DESC
      )
      FROM (
        SELECT b.amount,b.created_at,b.bid_no,bidder.full_name AS bidder_name
        FROM public.chogame_auction_bids b
        LEFT JOIN public.profiles bidder ON bidder.id=b.bidder_id
        WHERE b.auction_id=a.id
        ORDER BY b.bid_no DESC
        LIMIT 20
      ) recent
    ),'[]'::jsonb)
  FROM public.chogame_auctions a
  JOIN public.products p ON p.id=a.product_id
  LEFT JOIN public.profiles seller ON seller.id=p.seller_id
  LEFT JOIN public.profiles leader ON leader.id=a.highest_bidder_id
  LEFT JOIN public.orders o ON o.id=a.order_id
  ORDER BY
    CASE a.status
      WHEN 'active' THEN 0
      WHEN 'waiting_first_bid' THEN 1
      WHEN 'ended' THEN 2
      ELSE 3
    END,
    COALESCE(a.ends_at,a.ended_at,a.created_at) ASC;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_list_auctions() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_auctions() TO authenticated;
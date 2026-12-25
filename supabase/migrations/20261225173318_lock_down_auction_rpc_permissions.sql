REVOKE ALL ON FUNCTION public.chogame_place_auction_bid(uuid,bigint) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_place_auction_bid(uuid,bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_finalize_expired_auctions() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_finalize_expired_auctions() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_seed_auction_for_product() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.chogame_guard_auction_product_sale() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.chogame_guard_auction_listing_fields() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.chogame_guard_auction_product_edit() FROM PUBLIC,anon,authenticated;
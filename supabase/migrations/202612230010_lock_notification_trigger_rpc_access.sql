
DROP TRIGGER IF EXISTS chogame_notify_transaction_insert ON public.transactions;
DROP TRIGGER IF EXISTS chogame_notify_transaction_update ON public.transactions;

REVOKE ALL ON FUNCTION public.chogame_notify_deposit_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.chogame_notify_order_events() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.chogame_notify_product_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.chogame_notify_product_new() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.chogame_notify_profile_new() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.chogame_notify_transaction_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.chogame_notify_transaction_events() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.chogame_notify_withdrawal_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.chogame_notify_withdrawal_insert() FROM PUBLIC, anon, authenticated;

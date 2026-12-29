-- Remove default PUBLIC execution from admin-only payment RPCs and trigger helpers.
revoke all on function public.chogame_admin_complete_withdrawal(uuid,text,text) from public,anon;
grant execute on function public.chogame_admin_complete_withdrawal(uuid,text,text) to authenticated;

revoke all on function public.chogame_admin_list_deposits_with_proof() from public,anon;
grant execute on function public.chogame_admin_list_deposits_with_proof() to authenticated;

revoke all on function public.chogame_admin_list_withdrawals_with_proof() from public,anon;
grant execute on function public.chogame_admin_list_withdrawals_with_proof() to authenticated;

revoke all on function public.chogame_report_deposit_paid(uuid,text) from public,anon;
grant execute on function public.chogame_report_deposit_paid(uuid,text) to authenticated;

revoke all on function public.chogame_guard_product_listing_penalty() from public,anon,authenticated;
revoke all on function public.chogame_notification_push_webhook() from public,anon,authenticated;

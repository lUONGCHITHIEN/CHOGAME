
CREATE OR REPLACE FUNCTION public.chogame_admin_get_member_activity(p_member_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  IF p_member_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=p_member_id AND p.role<>'admin') THEN
    RAISE EXCEPTION 'Không tìm thấy hồ sơ thành viên.';
  END IF;
  SELECT jsonb_build_object(
    'member',(SELECT jsonb_build_object('user_id',p.id,'full_name',p.full_name,'phone',p.phone,'zalo_phone',p.zalo_phone,'bank_name',p.bank_name,'bank_account',p.bank_account,'bank_holder',p.bank_holder,'role',p.role,'created_at',p.created_at) FROM public.profiles p WHERE p.id=p_member_id),
    'wallet',COALESCE((SELECT jsonb_build_object('available_balance',w.available_balance,'held_balance',w.held_balance,'withdrawal_pending_balance',w.withdrawal_pending_balance,'currency',w.currency,'updated_at',w.updated_at) FROM public.wallet_accounts w WHERE w.user_id=p_member_id),jsonb_build_object('available_balance',0,'held_balance',0,'withdrawal_pending_balance',0,'currency','VND')),
    'wallet_ledger',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',l.id,'entry_type',l.entry_type,'direction',l.direction,'amount',l.amount,'available_after',l.available_after,'held_after',l.held_after,'withdrawal_pending_after',l.withdrawal_pending_after,'reference_type',l.reference_type,'reference_id',l.reference_id,'description',l.description,'created_at',l.created_at) ORDER BY l.created_at DESC,l.id DESC) FROM public.wallet_ledger l WHERE l.user_id=p_member_id),'[]'::jsonb),
    'deposits',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',d.id,'request_code',d.request_code,'amount',d.amount,'status',d.status,'provider',d.provider,'provider_reference',d.provider_reference,'admin_note',d.admin_note,'transfer_content',d.transfer_content,'bank_code',d.bank_code,'bank_account',d.bank_account,'account_name',d.account_name,'payer_full_name',d.payer_full_name,'payer_phone',d.payer_phone,'created_at',d.created_at,'reported_at',d.reported_at,'confirmed_at',d.confirmed_at,'confirmed_by',d.confirmed_by) ORDER BY d.created_at DESC,d.id DESC) FROM public.deposit_requests d WHERE d.user_id=p_member_id),'[]'::jsonb),
    'withdrawals',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',w.id,'request_code',w.request_code,'amount',w.amount,'status',w.status,'bank_name',w.bank_name,'bank_account',w.bank_account,'bank_holder',w.bank_holder,'payout_provider',w.payout_provider,'provider_reference',w.provider_reference,'admin_note',w.admin_note,'created_at',w.created_at,'approved_at',w.approved_at,'approved_by',w.approved_by,'processed_at',w.processed_at,'processed_by',w.processed_by) ORDER BY w.created_at DESC,w.id DESC) FROM public.withdrawal_requests w WHERE w.user_id=p_member_id),'[]'::jsonb),
    'orders',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',o.id,'order_code',o.order_code,'product_id',o.product_id,'product_code',COALESCE(p.product_code,ca.product_code),'game_name',COALESCE(p.game_name,ca.game_name,'Sản phẩm đã lưu'),'listing_type',p.listing_type,'amount',o.amount,'status',o.status,'created_at',o.created_at,'buyer_reported_at',o.buyer_reported_at,'paid_confirmed_at',o.paid_confirmed_at,'handover_deadline_at',o.handover_deadline_at,'role',CASE WHEN o.buyer_id=p_member_id THEN 'buyer' ELSE 'seller' END,'counterparty_name',CASE WHEN o.buyer_id=p_member_id THEN seller.full_name ELSE buyer.full_name END,'escrow',CASE WHEN e.id IS NULL THEN NULL ELSE jsonb_build_object('status',e.status,'gross_amount',e.gross_amount,'commission_amount',e.commission_amount,'seller_amount',e.seller_amount,'buyer_confirmed',e.buyer_confirmed,'seller_confirmed',e.seller_confirmed,'buyer_confirmed_at',e.buyer_confirmed_at,'seller_confirmed_at',e.seller_confirmed_at,'released_at',e.released_at,'refunded_at',e.refunded_at,'admin_note',e.admin_note) END) ORDER BY o.created_at DESC,o.id DESC)
      FROM public.orders o LEFT JOIN public.products p ON p.id=o.product_id LEFT JOIN public.chogame_completed_products_archive ca ON ca.order_id=o.id LEFT JOIN public.order_escrows e ON e.order_id=o.id LEFT JOIN public.profiles buyer ON buyer.id=o.buyer_id LEFT JOIN public.profiles seller ON seller.id=o.seller_id WHERE o.buyer_id=p_member_id OR o.seller_id=p_member_id),'[]'::jsonb),
    'payouts',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',po.id,'order_id',po.order_id,'gross_amount',po.gross_amount,'commission_amount',po.commission_amount,'seller_amount',po.seller_amount,'status',po.status,'bank_name',po.bank_name,'bank_account',po.bank_account,'bank_holder',po.bank_holder,'proof_path',po.proof_path,'confirmed_at',po.confirmed_at,'created_at',po.created_at) ORDER BY po.created_at DESC,po.id DESC) FROM public.chogame_order_payouts po WHERE po.seller_id=p_member_id),'[]'::jsonb),
    'support_tickets',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',t.id,'ticket_code',t.ticket_code,'subject',t.subject,'status',t.status,'created_at',t.created_at,'updated_at',t.updated_at,'last_message_at',t.last_message_at,'resolution_code',t.resolution_code,'resolution_summary',t.resolution_summary,'resolved_at',t.resolved_at,'rejection_reason',t.rejection_reason,'resolution_due_at',t.resolution_due_at,'last_message',COALESCE(last_msg.body,''),'last_sender_role',last_msg.sender_role,'unread_count',(SELECT count(*) FROM public.chogame_support_messages m WHERE m.ticket_id=t.id AND m.sender_role='user' AND m.read_at IS NULL),'archive',CASE WHEN a.id IS NULL THEN NULL ELSE jsonb_build_object('resolution_code',a.resolution_code,'outcome',a.outcome,'confirmed_at',a.confirmed_at,'rejection_reason',a.rejection_reason) END) ORDER BY COALESCE(t.last_message_at,t.created_at) DESC,t.id DESC)
      FROM public.chogame_support_tickets t LEFT JOIN LATERAL (SELECT m.body,m.sender_role FROM public.chogame_support_messages m WHERE m.ticket_id=t.id ORDER BY m.created_at DESC LIMIT 1) last_msg ON true LEFT JOIN public.chogame_support_resolution_archive a ON a.ticket_id=t.id WHERE t.user_id=p_member_id),'[]'::jsonb),
    'notifications',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',n.id,'title',n.title,'body',n.body,'notification_type',n.notification_type,'reference_id',n.reference_id,'created_at',n.created_at,'read_at',n.read_at) ORDER BY n.created_at DESC,n.id DESC) FROM public.chogame_notifications n WHERE n.recipient_role='user' AND n.recipient_user_id=p_member_id),'[]'::jsonb),
    'penalties',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',p.id,'order_id',p.order_id,'penalty_type',p.penalty_type,'base_amount',p.base_amount,'penalty_amount',p.penalty_amount,'collected_amount',p.collected_amount,'outstanding_amount',p.outstanding_amount,'status',p.status,'reason',p.reason,'created_at',p.created_at) ORDER BY p.created_at DESC,p.id DESC) FROM public.chogame_account_penalties p WHERE p.user_id=p_member_id),'[]'::jsonb),
    'transactions',COALESCE((SELECT jsonb_agg(jsonb_build_object('id',tr.id,'order_id',tr.order_id,'amount',tr.amount,'payment_method',tr.payment_method,'status',tr.status,'admin_note',tr.admin_note,'created_at',tr.created_at) ORDER BY tr.created_at DESC,tr.id DESC) FROM public.transactions tr JOIN public.orders o ON o.id=tr.order_id WHERE o.buyer_id=p_member_id OR o.seller_id=p_member_id),'[]'::jsonb)
  ) INTO v_result;
  RETURN COALESCE(v_result,'{}'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.chogame_admin_get_member_activity(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_get_member_activity(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_notification_history(p_limit integer DEFAULT 100,p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid,title text,body text,notification_type text,recipient_role text,reference_id uuid,created_at timestamptz,read_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền xem lịch sử thông báo quản trị.'; END IF;
  RETURN QUERY SELECT n.id,n.title,n.body,n.notification_type,n.recipient_role,n.reference_id,n.created_at,n.read_at
  FROM public.chogame_notifications n WHERE n.recipient_role='admin'
  ORDER BY n.created_at DESC,n.id DESC
  LIMIT GREATEST(1,LEAST(COALESCE(p_limit,100),100)) OFFSET GREATEST(0,COALESCE(p_offset,0));
END;
$$;
REVOKE ALL ON FUNCTION public.chogame_admin_list_notification_history(integer,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_notification_history(integer,integer) TO authenticated;

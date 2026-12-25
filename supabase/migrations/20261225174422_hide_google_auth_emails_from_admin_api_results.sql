CREATE OR REPLACE FUNCTION public.chogame_admin_list_members()
RETURNS TABLE(
  user_id uuid,email text,email_confirmed_at timestamptz,
  full_name text,phone text,zalo_phone text,
  bank_name text,bank_account text,bank_holder text,role text,created_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT p.id,NULL::text,u.email_confirmed_at,p.full_name,p.phone,p.zalo_phone,
         p.bank_name,p.bank_account,p.bank_holder,p.role,p.created_at
  FROM public.profiles p
  LEFT JOIN auth.users u ON u.id=p.id
  ORDER BY p.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_orders()
RETURNS TABLE(
  id uuid,order_code text,product_id uuid,game_name text,amount bigint,
  transfer_content text,status text,created_at timestamptz,
  buyer_id uuid,buyer_email text,buyer_name text,
  seller_id uuid,seller_email text,seller_name text,seller_phone text,
  handover_deadline_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT o.id,o.order_code,o.product_id,
    COALESCE(pr.game_name,'Sản phẩm đã gỡ')::text,o.amount::bigint,
    o.transfer_content,o.status,o.created_at,o.buyer_id,
    NULL::text,bp.full_name,o.seller_id,NULL::text,sp.full_name,sp.phone,
    o.handover_deadline_at
  FROM public.orders o
  LEFT JOIN public.products pr ON pr.id=o.product_id
  LEFT JOIN public.profiles bp ON bp.id=o.buyer_id
  LEFT JOIN public.profiles sp ON sp.id=o.seller_id
  ORDER BY o.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_deposits()
RETURNS TABLE(
  id uuid,request_code text,transfer_content text,user_id uuid,email text,
  full_name text,phone text,amount bigint,provider text,status text,
  provider_reference text,created_at timestamptz,confirmed_at timestamptz,
  admin_note text,reported_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT d.id,d.request_code,d.transfer_content,d.user_id,NULL::text,
    COALESCE(d.payer_full_name,p.full_name),
    COALESCE(d.payer_phone,p.phone),d.amount,d.provider,d.status,
    d.provider_reference,d.created_at,d.confirmed_at,d.admin_note,d.reported_at
  FROM public.deposit_requests d
  LEFT JOIN public.profiles p ON p.id=d.user_id
  ORDER BY d.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_withdrawals()
RETURNS TABLE(
  id uuid,request_code text,user_id uuid,email text,full_name text,
  phone text,zalo_phone text,amount bigint,bank_name text,bank_account text,
  bank_holder text,status text,payout_provider text,provider_reference text,
  created_at timestamptz,processed_at timestamptz,admin_note text,approved_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT w.id,w.request_code,w.user_id,NULL::text,p.full_name,
    p.phone,p.zalo_phone,w.amount,w.bank_name,w.bank_account,
    w.bank_holder,w.status,w.payout_provider,w.provider_reference,
    w.created_at,w.processed_at,w.admin_note,w.approved_at
  FROM public.withdrawal_requests w
  LEFT JOIN public.profiles p ON p.id=w.user_id
  ORDER BY w.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_support_tickets()
RETURNS TABLE(
  id uuid,ticket_code text,user_id uuid,email text,full_name text,phone text,
  subject text,status text,created_at timestamptz,updated_at timestamptz,
  last_message_at timestamptz,last_message text,last_sender_role text,
  unread_count bigint,resolution_code text,resolution_summary text,
  resolved_at timestamptz,rejection_reason text
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT t.id,t.ticket_code,t.user_id,NULL::text,p.full_name,p.phone,
    t.subject,t.status,t.created_at,t.updated_at,t.last_message_at,
    COALESCE(last_msg.body,''),last_msg.sender_role,
    (SELECT count(*) FROM public.chogame_support_messages m
      WHERE m.ticket_id=t.id AND m.sender_role='user' AND m.read_at IS NULL),
    t.resolution_code,t.resolution_summary,t.resolved_at,t.rejection_reason
  FROM public.chogame_support_tickets t
  LEFT JOIN public.profiles p ON p.id=t.user_id
  LEFT JOIN LATERAL (
    SELECT sm.body,sm.sender_role FROM public.chogame_support_messages sm
    WHERE sm.ticket_id=t.id ORDER BY sm.created_at DESC LIMIT 1
  ) last_msg ON true
  ORDER BY CASE WHEN t.status IN ('open','answered') THEN 0 ELSE 1 END,
           t.last_message_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_support_archives()
RETURNS TABLE(
  id uuid,resolution_code text,ticket_id uuid,ticket_code text,user_id uuid,
  email text,full_name text,phone text,subject text,resolution_summary text,
  resolved_by uuid,confirmed_at timestamptz,outcome text,rejection_reason text
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT a.id,a.resolution_code,a.ticket_id,a.ticket_code,a.user_id,
    NULL::text,p.full_name,p.phone,a.subject,a.resolution_summary,
    a.resolved_by,a.confirmed_at,a.outcome,a.rejection_reason
  FROM public.chogame_support_resolution_archive a
  LEFT JOIN public.profiles p ON p.id=a.user_id
  ORDER BY a.confirmed_at DESC LIMIT 500;
END;
$$;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_completed_products()
RETURNS SETOF public.chogame_completed_products_archive
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp'
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền xem hồ sơ sản phẩm đã hoàn tất.';
  END IF;
  RETURN QUERY
  SELECT (
    jsonb_populate_record(
      NULL::public.chogame_completed_products_archive,
      to_jsonb(a) || jsonb_build_object('buyer_email',NULL,'seller_email',NULL)
    )
  ).*
  FROM public.chogame_completed_products_archive a
  ORDER BY a.completed_at DESC LIMIT 1000;
END;
$$;

REVOKE ALL ON FUNCTION public.chogame_admin_terminate_order_violation(uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_terminate_order_violation(uuid,text,text) TO authenticated;
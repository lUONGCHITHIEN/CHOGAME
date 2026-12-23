
-- Product soft-delete and moderation archive.
ALTER TABLE public.products
  DROP CONSTRAINT IF EXISTS products_status_check;
ALTER TABLE public.products
  ADD CONSTRAINT products_status_check
  CHECK (status = ANY (ARRAY['pending','approved','rejected','sold','hidden','removed']));

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS deleted_at timestamptz,
  ADD COLUMN IF NOT EXISTS deletion_reason text,
  ADD COLUMN IF NOT EXISTS deleted_by uuid REFERENCES auth.users(id);

CREATE TABLE IF NOT EXISTS public.chogame_product_moderation_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL,
  product_code text NOT NULL,
  seller_id uuid NOT NULL REFERENCES auth.users(id),
  action text NOT NULL CHECK (action IN ('approved','rejected','seller_deleted','admin_removed')),
  reason text,
  actor_id uuid REFERENCES auth.users(id),
  product_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS chogame_product_moderation_logs_code_idx
  ON public.chogame_product_moderation_logs(product_code,created_at DESC);
ALTER TABLE public.chogame_product_moderation_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chogame_product_moderation_logs FROM PUBLIC,anon,authenticated;

-- Allow the seller-only soft-delete RPC to mark their own product as removed.
CREATE OR REPLACE FUNCTION public.chogame_guard_product_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT COALESCE(public.is_admin(),false) THEN
    IF NEW.seller_id IS DISTINCT FROM OLD.seller_id THEN
      RAISE EXCEPTION 'Không được thay đổi người bán của sản phẩm.';
    END IF;
    IF OLD.status='sold' AND NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION 'Sản phẩm đã bán không thể thay đổi trạng thái.';
    END IF;
    IF NEW.status NOT IN ('pending','hidden','removed','sold') THEN
      RAISE EXCEPTION 'Người bán không thể tự duyệt hoặc thay đổi trạng thái sản phẩm.';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_seller_delete_product(p_product_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_product public.products%rowtype;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id=p_product_id
  FOR UPDATE;

  IF NOT FOUND OR v_product.seller_id<>v_uid THEN
    RAISE EXCEPTION 'Không tìm thấy tin đăng hoặc bạn không có quyền xóa.';
  END IF;
  IF v_product.status='sold' THEN
    RAISE EXCEPTION 'Tin đã bán không thể xóa.';
  END IF;
  IF v_product.status='removed' THEN
    RAISE EXCEPTION 'Tin này đã được xóa.';
  END IF;

  UPDATE public.products
  SET status='removed',
      deleted_at=now(),
      deleted_by=v_uid,
      deletion_reason='Người bán chủ động xóa tin'
  WHERE id=p_product_id;

  INSERT INTO public.chogame_product_moderation_logs(
    product_id,product_code,seller_id,action,reason,actor_id,product_snapshot
  )
  VALUES(
    v_product.id,v_product.product_code,v_product.seller_id,
    'seller_deleted','Người bán chủ động xóa tin',v_uid,to_jsonb(v_product)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_admin_remove_product(
  p_product_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_product public.products%rowtype;
  v_reason text := BTRIM(COALESCE(p_reason,''));
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF char_length(v_reason)<5 OR char_length(v_reason)>1000 THEN
    RAISE EXCEPTION 'Lý do xóa phải từ 5 đến 1.000 ký tự.';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id=p_product_id
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'Không tìm thấy tin đăng.'; END IF;
  IF v_product.status='sold' THEN RAISE EXCEPTION 'Không xóa tin đã bán; cần xử lý qua hồ sơ đơn hàng.'; END IF;
  IF v_product.status='removed' THEN RAISE EXCEPTION 'Tin này đã được xóa.'; END IF;

  UPDATE public.products
  SET status='removed',
      rejection_reason=v_reason,
      deletion_reason=v_reason,
      deleted_at=now(),
      deleted_by=auth.uid()
  WHERE id=p_product_id;

  INSERT INTO public.chogame_product_moderation_logs(
    product_id,product_code,seller_id,action,reason,actor_id,product_snapshot
  )
  VALUES(
    v_product.id,v_product.product_code,v_product.seller_id,
    'admin_removed',v_reason,auth.uid(),to_jsonb(v_product)
  );

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  )
  VALUES(
    v_product.seller_id,'user','Tin đăng đã bị quản trị viên xóa',
    'Tin '||COALESCE(v_product.product_code,'sản phẩm')||' đã bị gỡ khỏi sàn. Lý do: '||v_reason,
    'product_removed',v_product.id
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_seller_delete_product(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_seller_delete_product(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_remove_product(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_remove_product(uuid,text) TO authenticated;

-- Notify sellers if Admin removes a product through the normal moderation path.
CREATE OR REPLACE FUNCTION public.chogame_notify_product_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('approved','rejected') THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(
      NEW.seller_id,'user',
      CASE NEW.status WHEN 'approved' THEN 'Sản phẩm đã được duyệt' ELSE 'Sản phẩm bị từ chối' END,
      CASE NEW.status WHEN 'approved' THEN 'Tin '||COALESCE(NEW.product_code,'sản phẩm')||' đã được duyệt và có thể hiển thị.'
                      ELSE 'Tin '||COALESCE(NEW.product_code,'sản phẩm')||' bị từ chối: '||COALESCE(NEW.rejection_reason,'Vui lòng kiểm tra lại.') END,
      'product_'||NEW.status,NEW.id
    );
  END IF;
  RETURN NEW;
END;
$function$;

-- Support rejection archive, separated from member-confirmed resolution history.
ALTER TABLE public.chogame_support_tickets
  ADD COLUMN IF NOT EXISTS rejection_reason text;
ALTER TABLE public.chogame_support_resolution_archive
  ADD COLUMN IF NOT EXISTS outcome text NOT NULL DEFAULT 'confirmed',
  ADD COLUMN IF NOT EXISTS rejection_reason text;
ALTER TABLE public.chogame_support_resolution_archive
  DROP CONSTRAINT IF EXISTS chogame_support_resolution_archive_outcome_check;
ALTER TABLE public.chogame_support_resolution_archive
  ADD CONSTRAINT chogame_support_resolution_archive_outcome_check
  CHECK (outcome IN ('confirmed','rejected'));

CREATE OR REPLACE FUNCTION public.chogame_admin_reject_support_ticket(
  p_ticket_id uuid,
  p_reason text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_ticket public.chogame_support_tickets%rowtype;
  v_reason text := BTRIM(COALESCE(p_reason,''));
  v_code text;
  v_snapshot jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF char_length(v_reason)<5 OR char_length(v_reason)>1000 THEN
    RAISE EXCEPTION 'Lý do từ chối phải từ 5 đến 1.000 ký tự.';
  END IF;

  SELECT * INTO v_ticket FROM public.chogame_support_tickets
  WHERE id=p_ticket_id FOR UPDATE;

  IF NOT FOUND OR v_ticket.status IN ('resolved','rejected','closed') THEN
    RAISE EXCEPTION 'Phiếu không tồn tại hoặc đã được xử lý.';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'sender_role',m.sender_role,
    'body',m.body,
    'created_at',m.created_at,
    'attachment_path',m.attachment_path,
    'attachment_name',m.attachment_name
  ) ORDER BY m.created_at),'[]'::jsonb)
  INTO v_snapshot
  FROM public.chogame_support_messages m
  WHERE m.ticket_id=p_ticket_id;

  v_code := 'CG-CS-TC-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));

  UPDATE public.chogame_support_tickets
  SET status='rejected',
      rejection_reason=v_reason,
      resolution_code=v_code,
      resolution_summary='Phiếu bị từ chối: '||v_reason,
      resolved_at=now(),
      updated_at=now()
  WHERE id=p_ticket_id;

  INSERT INTO public.chogame_support_resolution_archive(
    resolution_code,ticket_id,ticket_code,user_id,subject,resolution_summary,
    conversation_snapshot,resolved_by,confirmed_at,outcome,rejection_reason
  )
  VALUES(
    v_code,v_ticket.id,v_ticket.ticket_code,v_ticket.user_id,v_ticket.subject,
    'Phiếu bị từ chối: '||v_reason,v_snapshot,auth.uid(),now(),'rejected',v_reason
  );

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  )
  VALUES(
    v_ticket.user_id,'user','Phản ánh CSKH bị từ chối',
    'Phiếu '||v_ticket.ticket_code||' bị từ chối. Lý do: '||v_reason||' · Mã lưu trữ: '||v_code,
    'support_rejected',p_ticket_id
  );
  RETURN v_code;
END;
$function$;

DROP FUNCTION IF EXISTS public.chogame_support_list_my_tickets();
CREATE FUNCTION public.chogame_support_list_my_tickets()
RETURNS TABLE(
  id uuid,ticket_code text,subject text,status text,
  created_at timestamptz,updated_at timestamptz,last_message_at timestamptz,
  last_message text,unread_count bigint,resolution_code text,
  resolution_summary text,resolved_at timestamptz,rejection_reason text
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid();
BEGIN
  IF v_uid IS NULL OR public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền thành viên.'; END IF;
  RETURN QUERY
  SELECT t.id,t.ticket_code,t.subject,t.status,t.created_at,t.updated_at,t.last_message_at,
    COALESCE((SELECT m.body FROM public.chogame_support_messages m WHERE m.ticket_id=t.id ORDER BY m.created_at DESC LIMIT 1),''),
    (SELECT count(*) FROM public.chogame_support_messages m WHERE m.ticket_id=t.id AND m.sender_role='admin' AND m.read_at IS NULL),
    t.resolution_code,t.resolution_summary,t.resolved_at,t.rejection_reason
  FROM public.chogame_support_tickets t
  WHERE t.user_id=v_uid
  ORDER BY t.last_message_at DESC;
END;
$function$;

DROP FUNCTION IF EXISTS public.chogame_admin_list_support_tickets();
CREATE FUNCTION public.chogame_admin_list_support_tickets()
RETURNS TABLE(
  id uuid,ticket_code text,user_id uuid,email text,full_name text,phone text,
  subject text,status text,created_at timestamptz,updated_at timestamptz,
  last_message_at timestamptz,last_message text,last_sender_role text,
  unread_count bigint,resolution_code text,resolution_summary text,
  resolved_at timestamptz,rejection_reason text
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT t.id,t.ticket_code,t.user_id,u.email::text,p.full_name,p.phone,
    t.subject,t.status,t.created_at,t.updated_at,t.last_message_at,
    COALESCE(last_msg.body,''),last_msg.sender_role,
    (SELECT count(*) FROM public.chogame_support_messages m WHERE m.ticket_id=t.id AND m.sender_role='user' AND m.read_at IS NULL),
    t.resolution_code,t.resolution_summary,t.resolved_at,t.rejection_reason
  FROM public.chogame_support_tickets t
  LEFT JOIN auth.users u ON u.id=t.user_id
  LEFT JOIN public.profiles p ON p.id=t.user_id
  LEFT JOIN LATERAL (
    SELECT sm.body,sm.sender_role FROM public.chogame_support_messages sm
    WHERE sm.ticket_id=t.id ORDER BY sm.created_at DESC LIMIT 1
  ) last_msg ON true
  ORDER BY CASE WHEN t.status IN ('open','answered') THEN 0 ELSE 1 END,t.last_message_at DESC;
END;
$function$;

DROP FUNCTION IF EXISTS public.chogame_admin_list_support_archives();
CREATE FUNCTION public.chogame_admin_list_support_archives()
RETURNS TABLE(
  id uuid,resolution_code text,ticket_id uuid,ticket_code text,user_id uuid,
  email text,full_name text,phone text,subject text,resolution_summary text,
  resolved_by uuid,confirmed_at timestamptz,outcome text,rejection_reason text
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  RETURN QUERY
  SELECT a.id,a.resolution_code,a.ticket_id,a.ticket_code,a.user_id,
    u.email::text,p.full_name,p.phone,a.subject,a.resolution_summary,
    a.resolved_by,a.confirmed_at,a.outcome,a.rejection_reason
  FROM public.chogame_support_resolution_archive a
  LEFT JOIN auth.users u ON u.id=a.user_id
  LEFT JOIN public.profiles p ON p.id=a.user_id
  ORDER BY a.confirmed_at DESC LIMIT 500;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_reject_support_ticket(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_reject_support_ticket(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_list_my_tickets() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_list_my_tickets() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_list_support_tickets() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_support_tickets() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_list_support_archives() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_support_archives() TO authenticated;

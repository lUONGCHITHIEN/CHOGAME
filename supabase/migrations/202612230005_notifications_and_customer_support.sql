
CREATE TABLE IF NOT EXISTS public.chogame_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  recipient_user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE,
  recipient_role text NOT NULL CHECK (recipient_role IN ('user','admin')),
  title text NOT NULL,
  body text NOT NULL,
  notification_type text NOT NULL,
  reference_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at timestamptz,
  CONSTRAINT chogame_notifications_recipient_check CHECK (
    (recipient_role = 'admin' AND recipient_user_id IS NULL)
    OR (recipient_role = 'user' AND recipient_user_id IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS chogame_notifications_user_created_idx
  ON public.chogame_notifications(recipient_user_id, created_at DESC)
  WHERE recipient_role = 'user';
CREATE INDEX IF NOT EXISTS chogame_notifications_admin_created_idx
  ON public.chogame_notifications(created_at DESC)
  WHERE recipient_role = 'admin';

ALTER TABLE public.chogame_notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chogame_notifications FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.chogame_support_tickets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_code text NOT NULL UNIQUE DEFAULT (
    'CG-CS-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10))
  ),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  subject text NOT NULL CHECK (char_length(subject) BETWEEN 4 AND 120),
  status text NOT NULL DEFAULT 'open'
    CHECK (status IN ('open','answered','closed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  last_message_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS chogame_support_tickets_user_idx
  ON public.chogame_support_tickets(user_id, last_message_at DESC);
CREATE INDEX IF NOT EXISTS chogame_support_tickets_activity_idx
  ON public.chogame_support_tickets(last_message_at DESC);

CREATE TABLE IF NOT EXISTS public.chogame_support_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_id uuid NOT NULL REFERENCES public.chogame_support_tickets(id) ON DELETE CASCADE,
  sender_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  sender_role text NOT NULL CHECK (sender_role IN ('user','admin')),
  body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 4000),
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at timestamptz
);
CREATE INDEX IF NOT EXISTS chogame_support_messages_ticket_idx
  ON public.chogame_support_messages(ticket_id, created_at);
ALTER TABLE public.chogame_support_tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chogame_support_messages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chogame_support_tickets FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.chogame_support_messages FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.chogame_list_notifications(p_limit integer DEFAULT 30)
RETURNS TABLE(
  id uuid, title text, body text, notification_type text,
  reference_id uuid, created_at timestamptz, read_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF public.chogame_is_admin() THEN
    RETURN QUERY
      SELECT n.id,n.title,n.body,n.notification_type,n.reference_id,n.created_at,n.read_at
      FROM public.chogame_notifications n
      WHERE n.recipient_role='admin'
      ORDER BY n.created_at DESC
      LIMIT GREATEST(1,LEAST(COALESCE(p_limit,30),100));
  ELSE
    RETURN QUERY
      SELECT n.id,n.title,n.body,n.notification_type,n.reference_id,n.created_at,n.read_at
      FROM public.chogame_notifications n
      WHERE n.recipient_role='user' AND n.recipient_user_id=v_uid
      ORDER BY n.created_at DESC
      LIMIT GREATEST(1,LEAST(COALESCE(p_limit,30),100));
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_mark_notification_read(p_notification_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF public.chogame_is_admin() THEN
    UPDATE public.chogame_notifications
    SET read_at=COALESCE(read_at,now())
    WHERE id=p_notification_id AND recipient_role='admin';
  ELSE
    UPDATE public.chogame_notifications
    SET read_at=COALESCE(read_at,now())
    WHERE id=p_notification_id AND recipient_role='user' AND recipient_user_id=v_uid;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_mark_all_notifications_read()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF public.chogame_is_admin() THEN
    UPDATE public.chogame_notifications SET read_at=now()
    WHERE recipient_role='admin' AND read_at IS NULL;
  ELSE
    UPDATE public.chogame_notifications SET read_at=now()
    WHERE recipient_role='user' AND recipient_user_id=v_uid AND read_at IS NULL;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_create_ticket(p_subject text, p_message text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_ticket_id uuid;
  v_subject text := BTRIM(COALESCE(p_subject,''));
  v_message text := BTRIM(COALESCE(p_message,''));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF public.chogame_is_admin() THEN RAISE EXCEPTION 'Admin không thể tạo phiếu hỗ trợ thành viên.'; END IF;
  IF char_length(v_subject)<4 OR char_length(v_subject)>120 THEN RAISE EXCEPTION 'Tiêu đề phải từ 4 đến 120 ký tự.'; END IF;
  IF char_length(v_message)<1 OR char_length(v_message)>4000 THEN RAISE EXCEPTION 'Nội dung phải từ 1 đến 4.000 ký tự.'; END IF;

  INSERT INTO public.chogame_support_tickets(user_id,subject)
  VALUES(v_uid,v_subject)
  RETURNING id INTO v_ticket_id;

  INSERT INTO public.chogame_support_messages(ticket_id,sender_id,sender_role,body)
  VALUES(v_ticket_id,v_uid,'user',v_message);

  INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
  VALUES('admin','Phiếu CSKH mới','Có thành viên vừa gửi yêu cầu hỗ trợ: '||v_subject,'support_new_ticket',v_ticket_id);

  RETURN v_ticket_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_send_message(p_ticket_id uuid, p_message text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_is_admin boolean;
  v_ticket public.chogame_support_tickets%rowtype;
  v_role text;
  v_message_id uuid;
  v_text text := BTRIM(COALESCE(p_message,''));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF char_length(v_text)<1 OR char_length(v_text)>4000 THEN RAISE EXCEPTION 'Tin nhắn phải từ 1 đến 4.000 ký tự.'; END IF;
  v_is_admin := public.chogame_is_admin();
  v_role := CASE WHEN v_is_admin THEN 'admin' ELSE 'user' END;

  SELECT * INTO v_ticket
  FROM public.chogame_support_tickets
  WHERE id=p_ticket_id
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu hỗ trợ không tồn tại.'; END IF;
  IF NOT v_is_admin AND v_ticket.user_id<>v_uid THEN RAISE EXCEPTION 'Bạn không có quyền xem phiếu hỗ trợ này.'; END IF;
  IF v_ticket.status='closed' AND NOT v_is_admin THEN RAISE EXCEPTION 'Phiếu đã đóng. Vui lòng tạo phiếu hỗ trợ mới.'; END IF;

  INSERT INTO public.chogame_support_messages(ticket_id,sender_id,sender_role,body)
  VALUES(p_ticket_id,v_uid,v_role,v_text)
  RETURNING id INTO v_message_id;

  UPDATE public.chogame_support_tickets
  SET status=CASE WHEN v_is_admin THEN 'answered' ELSE 'open' END,
      updated_at=now(),last_message_at=now()
  WHERE id=p_ticket_id;

  IF v_is_admin THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(v_ticket.user_id,'user','CSKH đã phản hồi','Quản trị viên đã trả lời phiếu '||v_ticket.ticket_code||'.','support_reply',p_ticket_id);
  ELSE
    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Thành viên phản hồi CSKH','Có tin nhắn mới trong phiếu '||v_ticket.ticket_code||'.','support_user_reply',p_ticket_id);
  END IF;

  RETURN v_message_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_close_ticket(p_ticket_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  UPDATE public.chogame_support_tickets SET status='closed',updated_at=now()
  WHERE id=p_ticket_id AND status<>'closed';
  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu không tồn tại hoặc đã đóng.'; END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_list_my_tickets()
RETURNS TABLE(
  id uuid,ticket_code text,subject text,status text,
  created_at timestamptz,updated_at timestamptz,last_message_at timestamptz,
  last_message text,unread_count bigint
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền thành viên.'; END IF;
  RETURN QUERY
  SELECT t.id,t.ticket_code,t.subject,t.status,t.created_at,t.updated_at,t.last_message_at,
         COALESCE((SELECT m.body FROM public.chogame_support_messages m WHERE m.ticket_id=t.id ORDER BY m.created_at DESC LIMIT 1),''),
         (SELECT count(*) FROM public.chogame_support_messages m WHERE m.ticket_id=t.id AND m.sender_role='admin' AND m.read_at IS NULL)
  FROM public.chogame_support_tickets t
  WHERE t.user_id=v_uid
  ORDER BY t.last_message_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_admin_list_support_tickets()
RETURNS TABLE(
  id uuid,ticket_code text,user_id uuid,email text,full_name text,phone text,
  subject text,status text,created_at timestamptz,updated_at timestamptz,
  last_message_at timestamptz,last_message text,last_sender_role text,unread_count bigint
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
         (SELECT count(*) FROM public.chogame_support_messages m WHERE m.ticket_id=t.id AND m.sender_role='user' AND m.read_at IS NULL)
  FROM public.chogame_support_tickets t
  LEFT JOIN auth.users u ON u.id=t.user_id
  LEFT JOIN public.profiles p ON p.id=t.user_id
  LEFT JOIN LATERAL (
    SELECT sm.body,sm.sender_role
    FROM public.chogame_support_messages sm
    WHERE sm.ticket_id=t.id
    ORDER BY sm.created_at DESC
    LIMIT 1
  ) last_msg ON true
  ORDER BY t.last_message_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_get_messages(p_ticket_id uuid)
RETURNS TABLE(
  id uuid,sender_id uuid,sender_role text,body text,created_at timestamptz,read_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_is_admin boolean;
  v_owner uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  v_is_admin := public.chogame_is_admin();
  SELECT user_id INTO v_owner FROM public.chogame_support_tickets WHERE id=p_ticket_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu hỗ trợ không tồn tại.'; END IF;
  IF NOT v_is_admin AND v_owner<>v_uid THEN RAISE EXCEPTION 'Bạn không có quyền xem hội thoại này.'; END IF;

  UPDATE public.chogame_support_messages
  SET read_at=now()
  WHERE ticket_id=p_ticket_id AND sender_role<>CASE WHEN v_is_admin THEN 'admin' ELSE 'user' END AND read_at IS NULL;

  RETURN QUERY
  SELECT m.id,m.sender_id,m.sender_role,m.body,m.created_at,m.read_at
  FROM public.chogame_support_messages m
  WHERE m.ticket_id=p_ticket_id
  ORDER BY m.created_at;
END;
$function$;

-- Notification events: manual deposits and withdrawals.
CREATE OR REPLACE FUNCTION public.chogame_notify_deposit_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NEW.status='reported' THEN
      INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
      VALUES('admin','Thành viên đã báo chuyển khoản','Phiếu '||COALESCE(NEW.request_code,'nạp tiền')||' đang chờ đối soát.','deposit_reported',NEW.id);
    ELSIF NEW.status IN ('confirmed','rejected') THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(NEW.user_id,'user',
        CASE WHEN NEW.status='confirmed' THEN 'Nạp tiền thành công' ELSE 'Phiếu nạp bị từ chối' END,
        CASE WHEN NEW.status='confirmed' THEN 'Phiếu '||COALESCE(NEW.request_code,'nạp tiền')||' đã được Admin xác nhận và cộng vào ví.'
             ELSE 'Phiếu '||COALESCE(NEW.request_code,'nạp tiền')||' bị từ chối: '||COALESCE(NEW.admin_note,'Vui lòng liên hệ CSKH.') END,
        CASE WHEN NEW.status='confirmed' THEN 'deposit_confirmed' ELSE 'deposit_rejected' END,NEW.id);
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS chogame_notify_deposit_change ON public.deposit_requests;
CREATE TRIGGER chogame_notify_deposit_change
AFTER UPDATE OF status ON public.deposit_requests
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_deposit_change();

CREATE OR REPLACE FUNCTION public.chogame_notify_withdrawal_insert()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
  VALUES('admin','Yêu cầu rút tiền mới','Yêu cầu '||COALESCE(NEW.request_code,'rút tiền')||' · '||NEW.amount::text||' đ đang chờ duyệt.','withdrawal_new',NEW.id);
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS chogame_notify_withdrawal_insert ON public.withdrawal_requests;
CREATE TRIGGER chogame_notify_withdrawal_insert
AFTER INSERT ON public.withdrawal_requests
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_withdrawal_insert();

CREATE OR REPLACE FUNCTION public.chogame_notify_withdrawal_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('approved','paid','rejected') THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(NEW.user_id,'user',
      CASE NEW.status WHEN 'approved' THEN 'Yêu cầu rút đã được duyệt'
                      WHEN 'paid' THEN 'Đã chuyển tiền rút'
                      ELSE 'Yêu cầu rút bị từ chối' END,
      CASE NEW.status WHEN 'approved' THEN 'Yêu cầu '||COALESCE(NEW.request_code,'rút tiền')||' đã được duyệt. Admin sẽ xử lý chuyển khoản.'
                      WHEN 'paid' THEN 'Yêu cầu '||COALESCE(NEW.request_code,'rút tiền')||' đã được Admin xác nhận chuyển khoản.'
                      ELSE 'Yêu cầu '||COALESCE(NEW.request_code,'rút tiền')||' bị từ chối: '||COALESCE(NEW.admin_note,'Vui lòng liên hệ CSKH.') END,
      'withdrawal_'||NEW.status,NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS chogame_notify_withdrawal_change ON public.withdrawal_requests;
CREATE TRIGGER chogame_notify_withdrawal_change
AFTER UPDATE OF status ON public.withdrawal_requests
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_withdrawal_change();

-- Product moderation results notify the seller.
CREATE OR REPLACE FUNCTION public.chogame_notify_product_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('approved','rejected') THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(NEW.seller_id,'user',
      CASE NEW.status WHEN 'approved' THEN 'Sản phẩm đã được duyệt' ELSE 'Sản phẩm cần chỉnh sửa' END,
      CASE NEW.status WHEN 'approved' THEN 'Tin '||COALESCE(NEW.product_code,'sản phẩm')||' đã được duyệt và có thể hiển thị.'
                      ELSE 'Tin '||COALESCE(NEW.product_code,'sản phẩm')||' bị từ chối: '||COALESCE(NEW.rejection_reason,'Vui lòng kiểm tra lại.') END,
      'product_'||NEW.status,NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS chogame_notify_product_change ON public.products;
CREATE TRIGGER chogame_notify_product_change
AFTER UPDATE OF status ON public.products
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_product_change();

-- Notify sellers when an order is created, and both sides when its status changes.
CREATE OR REPLACE FUNCTION public.chogame_notify_order_events()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF TG_OP='INSERT' THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(NEW.seller_id,'user','Có đơn hàng mới',
      'Sản phẩm của bạn vừa có đơn '||COALESCE(NEW.order_code,'mới')||'.','order_new',NEW.id);
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(NEW.buyer_id,'user','Đơn hàng cập nhật',
      'Đơn '||COALESCE(NEW.order_code,'hàng')||' chuyển sang trạng thái '||NEW.status||'.','order_update',NEW.id);
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(NEW.seller_id,'user','Đơn hàng cập nhật',
      'Đơn '||COALESCE(NEW.order_code,'hàng')||' chuyển sang trạng thái '||NEW.status||'.','order_update',NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS chogame_notify_order_insert ON public.orders;
CREATE TRIGGER chogame_notify_order_insert
AFTER INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_order_events();
DROP TRIGGER IF EXISTS chogame_notify_order_update ON public.orders;
CREATE TRIGGER chogame_notify_order_update
AFTER UPDATE OF status ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_order_events();

REVOKE ALL ON FUNCTION public.chogame_list_notifications(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_list_notifications(integer) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_mark_notification_read(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_mark_notification_read(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_mark_all_notifications_read() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_mark_all_notifications_read() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_create_ticket(text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_create_ticket(text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_send_message(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_send_message(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_close_ticket(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_close_ticket(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_list_my_tickets() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_list_my_tickets() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_list_support_tickets() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_support_tickets() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_get_messages(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_get_messages(uuid) TO authenticated;

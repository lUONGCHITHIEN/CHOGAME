
-- Store object paths relative to the private bucket, not prefixed by the bucket name.
CREATE OR REPLACE FUNCTION public.chogame_support_create_ticket(
  p_subject text,
  p_message text,
  p_attachment_path text DEFAULT NULL,
  p_attachment_name text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_ticket_id uuid;
  v_subject text := BTRIM(COALESCE(p_subject,''));
  v_message text := BTRIM(COALESCE(p_message,''));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF public.chogame_is_admin() THEN RAISE EXCEPTION 'Admin không thể tạo phiếu phản ánh thành viên.'; END IF;
  IF char_length(v_subject)<4 OR char_length(v_subject)>120 THEN RAISE EXCEPTION 'Tiêu đề phải từ 4 đến 120 ký tự.'; END IF;
  IF char_length(v_message)<1 OR char_length(v_message)>4000 THEN RAISE EXCEPTION 'Nội dung phải từ 1 đến 4.000 ký tự.'; END IF;

  IF p_attachment_path IS NOT NULL AND split_part(p_attachment_path,'/',1)<>v_uid::text THEN
    RAISE EXCEPTION 'Tệp đính kèm không hợp lệ.';
  END IF;

  INSERT INTO public.chogame_support_tickets(user_id,subject)
  VALUES(v_uid,v_subject)
  RETURNING id INTO v_ticket_id;

  INSERT INTO public.chogame_support_messages(
    ticket_id,sender_id,sender_role,body,attachment_path,attachment_name
  )
  VALUES(v_ticket_id,v_uid,'user',v_message,p_attachment_path,p_attachment_name);

  INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
  VALUES('admin','Phản ánh CSKH mới',
    'Có phản ánh mới '||(SELECT ticket_code FROM public.chogame_support_tickets WHERE id=v_ticket_id)||': '||v_subject,
    'support_new_ticket',v_ticket_id);

  RETURN v_ticket_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_send_message(
  p_ticket_id uuid,
  p_message text,
  p_attachment_path text DEFAULT NULL,
  p_attachment_name text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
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

  SELECT * INTO v_ticket FROM public.chogame_support_tickets WHERE id=p_ticket_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu hỗ trợ không tồn tại.'; END IF;
  IF NOT v_is_admin AND v_ticket.user_id<>v_uid THEN RAISE EXCEPTION 'Bạn không có quyền xem phiếu hỗ trợ này.'; END IF;
  IF v_ticket.status IN ('closed','resolved') THEN RAISE EXCEPTION 'Phiếu đã hoàn tất. Vui lòng tạo phiếu mới nếu cần hỗ trợ tiếp.'; END IF;
  IF p_attachment_path IS NOT NULL AND split_part(p_attachment_path,'/',1)<>v_uid::text THEN
    RAISE EXCEPTION 'Tệp đính kèm không hợp lệ.';
  END IF;

  INSERT INTO public.chogame_support_messages(ticket_id,sender_id,sender_role,body,attachment_path,attachment_name)
  VALUES(p_ticket_id,v_uid,v_role,v_text,p_attachment_path,p_attachment_name)
  RETURNING id INTO v_message_id;

  UPDATE public.chogame_support_tickets
  SET status=CASE WHEN v_is_admin THEN 'answered' ELSE 'open' END,
      updated_at=now(),last_message_at=now()
  WHERE id=p_ticket_id;

  IF v_is_admin THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(v_ticket.user_id,'user','CSKH đã phản hồi',
      'Quản trị viên đã trả lời phiếu '||v_ticket.ticket_code||'.','support_reply',p_ticket_id);
  ELSE
    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Thành viên phản hồi CSKH',
      'Có tin nhắn mới trong phiếu '||v_ticket.ticket_code||'.','support_user_reply',p_ticket_id);
  END IF;
  RETURN v_message_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_notify_transaction_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders%rowtype;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id=NEW.order_id;
  IF TG_OP='INSERT' THEN
    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Giao dịch sàn mới',
      'Đơn '||COALESCE(v_order.order_code,NEW.order_id::text)||' có giao dịch '||NEW.status||'.',
      'transaction_new_admin',NEW.id);
  END IF;

  IF TG_OP='INSERT' OR NEW.status IS DISTINCT FROM OLD.status THEN
    IF v_order.buyer_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(v_order.buyer_id,'user','Giao dịch đơn hàng cập nhật',
        'Giao dịch của đơn '||COALESCE(v_order.order_code,NEW.order_id::text)||' có trạng thái '||NEW.status||'.',
        'transaction_update',NEW.order_id);
    END IF;
    IF v_order.seller_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(v_order.seller_id,'user','Giao dịch đơn hàng cập nhật',
        'Giao dịch của đơn '||COALESCE(v_order.order_code,NEW.order_id::text)||' có trạng thái '||NEW.status||'.',
        'transaction_update',NEW.order_id);
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS chogame_notify_transaction_insert ON public.transactions;
CREATE TRIGGER chogame_notify_transaction_insert
AFTER INSERT ON public.transactions
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_transaction_change();

DROP TRIGGER IF EXISTS chogame_notify_transaction_update ON public.transactions;
CREATE TRIGGER chogame_notify_transaction_update
AFTER UPDATE OF status ON public.transactions
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_transaction_change();

REVOKE ALL ON FUNCTION public.chogame_support_create_ticket(text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_create_ticket(text,text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_send_message(uuid,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_send_message(uuid,text,text,text) TO authenticated;

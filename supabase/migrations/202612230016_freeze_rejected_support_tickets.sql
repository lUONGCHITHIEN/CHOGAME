
CREATE OR REPLACE FUNCTION public.chogame_support_send_message(
  p_ticket_id uuid,
  p_message text,
  p_attachment_path text DEFAULT NULL,
  p_attachment_name text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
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
  IF char_length(v_text)<1 OR char_length(v_text)>4000 THEN
    RAISE EXCEPTION 'Tin nhắn phải từ 1 đến 4.000 ký tự.';
  END IF;

  v_is_admin := public.chogame_is_admin();
  v_role := CASE WHEN v_is_admin THEN 'admin' ELSE 'user' END;

  SELECT * INTO v_ticket
  FROM public.chogame_support_tickets
  WHERE id=p_ticket_id
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu hỗ trợ không tồn tại.'; END IF;
  IF NOT v_is_admin AND v_ticket.user_id<>v_uid THEN
    RAISE EXCEPTION 'Bạn không có quyền xem phiếu hỗ trợ này.';
  END IF;
  IF v_ticket.status IN ('closed','resolved','rejected') THEN
    RAISE EXCEPTION 'Phiếu đã kết thúc. Vui lòng tạo phiếu mới nếu cần hỗ trợ tiếp.';
  END IF;
  IF p_attachment_path IS NOT NULL AND split_part(p_attachment_path,'/',1)<>v_uid::text THEN
    RAISE EXCEPTION 'Tệp đính kèm không hợp lệ.';
  END IF;

  INSERT INTO public.chogame_support_messages(
    ticket_id,sender_id,sender_role,body,attachment_path,attachment_name
  )
  VALUES(p_ticket_id,v_uid,v_role,v_text,p_attachment_path,p_attachment_name)
  RETURNING id INTO v_message_id;

  IF v_is_admin THEN
    UPDATE public.chogame_support_tickets
    SET status='answered',
        resolution_summary=NULL,
        resolution_code=NULL,
        resolved_at=NULL,
        resolved_by=NULL,
        rejection_reason=NULL,
        updated_at=now(),
        last_message_at=now()
    WHERE id=p_ticket_id;

    INSERT INTO public.chogame_notifications(
      recipient_user_id,recipient_role,title,body,notification_type,reference_id
    )
    VALUES(
      v_ticket.user_id,'user','CSKH đã phản hồi',
      'Quản trị viên đã trả lời phiếu '||v_ticket.ticket_code||'.',
      'support_reply',p_ticket_id
    );
  ELSE
    UPDATE public.chogame_support_tickets
    SET status='open',
        resolution_summary=NULL,
        resolution_code=NULL,
        resolved_at=NULL,
        resolved_by=NULL,
        rejection_reason=NULL,
        updated_at=now(),
        last_message_at=now()
    WHERE id=p_ticket_id;

    INSERT INTO public.chogame_notifications(
      recipient_role,title,body,notification_type,reference_id
    )
    VALUES(
      'admin','Thành viên phản hồi CSKH',
      'Có tin nhắn mới trong phiếu '||v_ticket.ticket_code||'.',
      'support_user_reply',p_ticket_id
    );
  END IF;

  RETURN v_message_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_support_send_message(uuid,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_send_message(uuid,text,text,text) TO authenticated;


CREATE TABLE IF NOT EXISTS public.chogame_support_resolution_archive (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  resolution_code text NOT NULL UNIQUE,
  ticket_id uuid NOT NULL REFERENCES public.chogame_support_tickets(id),
  ticket_code text NOT NULL,
  user_id uuid NOT NULL REFERENCES auth.users(id),
  subject text NOT NULL,
  resolution_summary text NOT NULL,
  conversation_snapshot jsonb NOT NULL DEFAULT '[]'::jsonb,
  resolved_by uuid REFERENCES auth.users(id),
  confirmed_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS chogame_support_resolution_code_idx
  ON public.chogame_support_resolution_archive(resolution_code);
CREATE INDEX IF NOT EXISTS chogame_support_resolution_ticket_idx
  ON public.chogame_support_resolution_archive(ticket_id, confirmed_at DESC);
ALTER TABLE public.chogame_support_resolution_archive ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chogame_support_resolution_archive FROM PUBLIC, anon, authenticated;

-- Admin writes a proposed final result; the ticket remains "answered"
-- until the member confirms that the issue is actually solved.
CREATE OR REPLACE FUNCTION public.chogame_support_resolve_ticket(
  p_ticket_id uuid,
  p_resolution_summary text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ticket public.chogame_support_tickets%rowtype;
  v_summary text := BTRIM(COALESCE(p_resolution_summary,''));
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF char_length(v_summary)<5 OR char_length(v_summary)>4000 THEN
    RAISE EXCEPTION 'Nội dung xử lý phải từ 5 đến 4.000 ký tự.';
  END IF;

  SELECT * INTO v_ticket
  FROM public.chogame_support_tickets
  WHERE id=p_ticket_id
  FOR UPDATE;

  IF NOT FOUND OR v_ticket.status IN ('closed','resolved') THEN
    RAISE EXCEPTION 'Phiếu không tồn tại hoặc đã hoàn tất.';
  END IF;

  UPDATE public.chogame_support_tickets
  SET status='answered',
      resolution_code=NULL,
      resolution_summary=v_summary,
      resolved_at=NULL,
      resolved_by=auth.uid(),
      updated_at=now(),
      last_message_at=now()
  WHERE id=p_ticket_id;

  INSERT INTO public.chogame_support_messages(ticket_id,sender_id,sender_role,body)
  VALUES(
    p_ticket_id,auth.uid(),'admin',
    'KẾT QUẢ XỬ LÝ ĐỀ XUẤT: '||v_summary||E'\n\nNếu vấn đề đã được giải quyết, vui lòng bấm "Xác nhận đã xử lý" trong phiếu CSKH. Nếu chưa, hãy gửi thêm phản hồi.'
  );

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  )
  VALUES(
    v_ticket.user_id,'user','Quản trị viên đã gửi kết quả xử lý',
    'Phiếu '||v_ticket.ticket_code||' đã có kết quả xử lý. Hãy kiểm tra nội dung và xác nhận nếu vấn đề đã được giải quyết.',
    'support_resolution_pending',p_ticket_id
  );

  RETURN 'WAITING_MEMBER_CONFIRMATION';
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_confirm_resolution(p_ticket_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_ticket public.chogame_support_tickets%rowtype;
  v_code text;
  v_snapshot jsonb;
  v_admin_id uuid;
BEGIN
  IF v_uid IS NULL OR public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Chỉ thành viên gửi phản ánh mới được xác nhận kết quả.';
  END IF;

  SELECT * INTO v_ticket
  FROM public.chogame_support_tickets
  WHERE id=p_ticket_id
  FOR UPDATE;

  IF NOT FOUND OR v_ticket.user_id<>v_uid THEN
    RAISE EXCEPTION 'Phiếu hỗ trợ không tồn tại hoặc không thuộc tài khoản này.';
  END IF;
  IF v_ticket.status<>'answered' OR NULLIF(BTRIM(v_ticket.resolution_summary),'') IS NULL THEN
    RAISE EXCEPTION 'Admin chưa gửi kết quả xử lý để bạn xác nhận.';
  END IF;

  SELECT m.sender_id INTO v_admin_id
  FROM public.chogame_support_messages m
  WHERE m.ticket_id=p_ticket_id AND m.sender_role='admin'
  ORDER BY m.created_at DESC
  LIMIT 1;

  IF v_admin_id IS NULL THEN
    RAISE EXCEPTION 'Chưa tìm thấy phản hồi của quản trị viên.';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'sender_role',m.sender_role,
        'body',m.body,
        'created_at',m.created_at,
        'attachment_path',m.attachment_path,
        'attachment_name',m.attachment_name
      ) ORDER BY m.created_at
    ),
    '[]'::jsonb
  )
  INTO v_snapshot
  FROM public.chogame_support_messages m
  WHERE m.ticket_id=p_ticket_id;

  v_code := 'CG-XULY-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));

  UPDATE public.chogame_support_tickets
  SET status='resolved',
      resolution_code=v_code,
      resolved_at=now(),
      resolved_by=v_admin_id,
      updated_at=now()
  WHERE id=p_ticket_id;

  INSERT INTO public.chogame_support_resolution_archive(
    resolution_code,ticket_id,ticket_code,user_id,subject,
    resolution_summary,conversation_snapshot,resolved_by,confirmed_at
  )
  VALUES(
    v_code,v_ticket.id,v_ticket.ticket_code,v_ticket.user_id,v_ticket.subject,
    v_ticket.resolution_summary,v_snapshot,v_admin_id,now()
  );

  INSERT INTO public.chogame_notifications(
    recipient_role,title,body,notification_type,reference_id
  )
  VALUES(
    'admin','Thành viên xác nhận đã xử lý xong',
    'Phiếu '||v_ticket.ticket_code||' đã được xác nhận hoàn tất. Mã lưu trữ: '||v_code||'.',
    'support_member_confirmed',p_ticket_id
  );

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  )
  VALUES(
    v_uid,'user','Đã lưu hồ sơ xử lý thành công',
    'Mã hồ sơ xử lý của bạn: '||v_code||'. Hãy lưu mã này để tra cứu khi cần.',
    'support_resolution_archived',p_ticket_id
  );

  RETURN v_code;
END;
$function$;

-- A member reply means the proposed fix did not fully resolve the issue.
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

  SELECT * INTO v_ticket
  FROM public.chogame_support_tickets
  WHERE id=p_ticket_id
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu hỗ trợ không tồn tại.'; END IF;
  IF NOT v_is_admin AND v_ticket.user_id<>v_uid THEN RAISE EXCEPTION 'Bạn không có quyền xem phiếu hỗ trợ này.'; END IF;
  IF v_ticket.status IN ('closed','resolved') THEN RAISE EXCEPTION 'Phiếu đã hoàn tất. Vui lòng tạo phiếu mới nếu cần hỗ trợ tiếp.'; END IF;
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
    SET status='answered',resolution_summary=NULL,resolution_code=NULL,
        resolved_at=NULL,resolved_by=NULL,updated_at=now(),last_message_at=now()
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
    SET status='open',resolution_summary=NULL,resolution_code=NULL,
        resolved_at=NULL,resolved_by=NULL,updated_at=now(),last_message_at=now()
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

CREATE OR REPLACE FUNCTION public.chogame_admin_list_support_archives()
RETURNS TABLE(
  id uuid,
  resolution_code text,
  ticket_id uuid,
  ticket_code text,
  user_id uuid,
  email text,
  full_name text,
  phone text,
  subject text,
  resolution_summary text,
  resolved_by uuid,
  confirmed_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  RETURN QUERY
  SELECT a.id,a.resolution_code,a.ticket_id,a.ticket_code,a.user_id,
         u.email::text,p.full_name,p.phone,a.subject,a.resolution_summary,
         a.resolved_by,a.confirmed_at
  FROM public.chogame_support_resolution_archive a
  LEFT JOIN auth.users u ON u.id=a.user_id
  LEFT JOIN public.profiles p ON p.id=a.user_id
  ORDER BY a.confirmed_at DESC
  LIMIT 500;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_support_resolve_ticket(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_resolve_ticket(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_confirm_resolution(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_confirm_resolution(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_send_message(uuid,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_send_message(uuid,text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_list_support_archives() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_support_archives() TO authenticated;

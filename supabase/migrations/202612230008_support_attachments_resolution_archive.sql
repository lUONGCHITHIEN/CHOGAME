
ALTER TABLE public.chogame_support_tickets
  ADD COLUMN IF NOT EXISTS resolution_code text,
  ADD COLUMN IF NOT EXISTS resolution_summary text,
  ADD COLUMN IF NOT EXISTS resolved_at timestamptz,
  ADD COLUMN IF NOT EXISTS resolved_by uuid REFERENCES auth.users(id);

ALTER TABLE public.chogame_support_messages
  ADD COLUMN IF NOT EXISTS attachment_path text,
  ADD COLUMN IF NOT EXISTS attachment_name text;

CREATE UNIQUE INDEX IF NOT EXISTS chogame_support_resolution_code_uidx
  ON public.chogame_support_tickets(resolution_code)
  WHERE resolution_code IS NOT NULL;

ALTER TABLE public.chogame_support_tickets
  DROP CONSTRAINT IF EXISTS chogame_support_tickets_status_check;
ALTER TABLE public.chogame_support_tickets
  ADD CONSTRAINT chogame_support_tickets_status_check
  CHECK (status IN ('open','answered','resolved','closed'));

INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES (
  'chogame-support-files',
  'chogame-support-files',
  false,
  5242880,
  ARRAY['image/jpeg','image/png','image/webp']
)
ON CONFLICT(id) DO UPDATE SET
  public=false,
  file_size_limit=5242880,
  allowed_mime_types=ARRAY['image/jpeg','image/png','image/webp'];

CREATE OR REPLACE FUNCTION public.chogame_can_read_support_file(p_name text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN false; END IF;
  IF public.chogame_is_admin() THEN RETURN true; END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.chogame_support_messages m
    JOIN public.chogame_support_tickets t ON t.id=m.ticket_id
    WHERE m.attachment_path=p_name
      AND t.user_id=v_uid
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_can_read_support_file(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_can_read_support_file(text) TO authenticated;

DROP POLICY IF EXISTS "CHOGAME support upload own files" ON storage.objects;
CREATE POLICY "CHOGAME support upload own files"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id='chogame-support-files'
  AND (storage.foldername(name))[1]=(SELECT auth.uid())::text
);

DROP POLICY IF EXISTS "CHOGAME support read own ticket files" ON storage.objects;
CREATE POLICY "CHOGAME support read own ticket files"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id='chogame-support-files'
  AND public.chogame_can_read_support_file(name)
);

DROP POLICY IF EXISTS "CHOGAME support delete own unused files" ON storage.objects;
CREATE POLICY "CHOGAME support delete own unused files"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id='chogame-support-files'
  AND (storage.foldername(name))[1]=(SELECT auth.uid())::text
);

DROP FUNCTION IF EXISTS public.chogame_support_create_ticket(text,text);
CREATE FUNCTION public.chogame_support_create_ticket(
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

  IF p_attachment_path IS NOT NULL AND
     (split_part(p_attachment_path,'/',1)<>v_uid::text OR p_attachment_path NOT LIKE 'chogame-support-files/%') THEN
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

DROP FUNCTION IF EXISTS public.chogame_support_send_message(uuid,text);
CREATE FUNCTION public.chogame_support_send_message(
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

  IF p_attachment_path IS NOT NULL AND
     (split_part(p_attachment_path,'/',1)<>v_uid::text OR p_attachment_path NOT LIKE 'chogame-support-files/%') THEN
    RAISE EXCEPTION 'Tệp đính kèm không hợp lệ.';
  END IF;

  INSERT INTO public.chogame_support_messages(
    ticket_id,sender_id,sender_role,body,attachment_path,attachment_name
  )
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

DROP FUNCTION IF EXISTS public.chogame_support_list_my_tickets();
CREATE FUNCTION public.chogame_support_list_my_tickets()
RETURNS TABLE(
  id uuid,ticket_code text,subject text,status text,
  created_at timestamptz,updated_at timestamptz,last_message_at timestamptz,
  last_message text,unread_count bigint,resolution_code text,
  resolution_summary text,resolved_at timestamptz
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
    (SELECT count(*) FROM public.chogame_support_messages m WHERE m.ticket_id=t.id AND m.sender_role='admin' AND m.read_at IS NULL),
    t.resolution_code,t.resolution_summary,t.resolved_at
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
  last_message_at timestamptz,last_message text,last_sender_role text,unread_count bigint,
  resolution_code text,resolution_summary text,resolved_at timestamptz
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
    t.resolution_code,t.resolution_summary,t.resolved_at
  FROM public.chogame_support_tickets t
  LEFT JOIN auth.users u ON u.id=t.user_id
  LEFT JOIN public.profiles p ON p.id=t.user_id
  LEFT JOIN LATERAL (
    SELECT sm.body,sm.sender_role
    FROM public.chogame_support_messages sm
    WHERE sm.ticket_id=t.id
    ORDER BY sm.created_at DESC LIMIT 1
  ) last_msg ON true
  ORDER BY CASE WHEN t.status IN ('open','answered') THEN 0 ELSE 1 END, t.last_message_at DESC;
END;
$function$;

DROP FUNCTION IF EXISTS public.chogame_support_get_messages(uuid);
CREATE FUNCTION public.chogame_support_get_messages(p_ticket_id uuid)
RETURNS TABLE(
  id uuid,sender_id uuid,sender_role text,body text,created_at timestamptz,read_at timestamptz,
  attachment_path text,attachment_name text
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
  WHERE ticket_id=p_ticket_id
    AND sender_role<>CASE WHEN v_is_admin THEN 'admin' ELSE 'user' END
    AND read_at IS NULL;

  RETURN QUERY
  SELECT m.id,m.sender_id,m.sender_role,m.body,m.created_at,m.read_at,
    m.attachment_path,m.attachment_name
  FROM public.chogame_support_messages m
  WHERE m.ticket_id=p_ticket_id
  ORDER BY m.created_at;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_resolve_ticket(
  p_ticket_id uuid,
  p_resolution_summary text
)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ticket public.chogame_support_tickets%rowtype;
  v_code text;
  v_summary text := BTRIM(COALESCE(p_resolution_summary,''));
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF char_length(v_summary)<5 OR char_length(v_summary)>4000 THEN
    RAISE EXCEPTION 'Nội dung xử lý phải từ 5 đến 4.000 ký tự.';
  END IF;

  SELECT * INTO v_ticket FROM public.chogame_support_tickets WHERE id=p_ticket_id FOR UPDATE;
  IF NOT FOUND OR v_ticket.status IN ('closed','resolved') THEN
    RAISE EXCEPTION 'Phiếu không tồn tại hoặc đã được xác nhận xử lý.';
  END IF;

  v_code := 'CG-XULY-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
  UPDATE public.chogame_support_tickets
  SET status='resolved',
      resolution_code=v_code,
      resolution_summary=v_summary,
      resolved_at=now(),
      resolved_by=auth.uid(),
      updated_at=now()
  WHERE id=p_ticket_id;

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  )
  VALUES(
    v_ticket.user_id,'user','Phản ánh đã được xử lý',
    'Phiếu '||v_ticket.ticket_code||' đã xử lý xong. Mã hồ sơ: '||v_code||'.',
    'support_resolved',p_ticket_id
  );

  RETURN v_code;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_support_reopen_ticket(p_ticket_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền thành viên.'; END IF;
  UPDATE public.chogame_support_tickets
  SET status='open',resolution_code=NULL,resolution_summary=NULL,resolved_at=NULL,resolved_by=NULL,updated_at=now(),last_message_at=now()
  WHERE id=p_ticket_id AND user_id=v_uid AND status='resolved';
  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu không thể mở lại.'; END IF;
  INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
  VALUES('admin','Thành viên phản hồi hồ sơ đã xử lý','Thành viên đề nghị trao đổi tiếp về phiếu '||(SELECT ticket_code FROM public.chogame_support_tickets WHERE id=p_ticket_id)||'.','support_reopened',p_ticket_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_support_create_ticket(text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_create_ticket(text,text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_send_message(uuid,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_send_message(uuid,text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_list_my_tickets() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_list_my_tickets() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_admin_list_support_tickets() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_support_tickets() TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_get_messages(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_get_messages(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_resolve_ticket(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_resolve_ticket(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_support_reopen_ticket(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_reopen_ticket(uuid) TO authenticated;

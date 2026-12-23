
CREATE OR REPLACE FUNCTION public.chogame_support_close_ticket(p_ticket_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_code text;
BEGIN
  IF v_uid IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  SELECT user_id,ticket_code INTO v_owner,v_code
  FROM public.chogame_support_tickets
  WHERE id=p_ticket_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu hỗ trợ không tồn tại.'; END IF;

  UPDATE public.chogame_support_tickets
  SET status='closed',updated_at=now()
  WHERE id=p_ticket_id AND status<>'closed';
  IF NOT FOUND THEN RAISE EXCEPTION 'Phiếu đã đóng.'; END IF;

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  )
  VALUES(
    v_owner,'user','Yêu cầu CSKH đã đóng',
    'Phiếu '||COALESCE(v_code,'hỗ trợ')||' đã được quản trị viên đóng. Nếu bạn cần hỗ trợ tiếp, vui lòng tạo phiếu mới.',
    'support_closed',p_ticket_id
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_support_close_ticket(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_support_close_ticket(uuid) TO authenticated;

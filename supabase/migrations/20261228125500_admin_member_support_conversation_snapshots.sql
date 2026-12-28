CREATE OR REPLACE FUNCTION public.chogame_admin_get_member_support_history(p_member_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE v_history jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF p_member_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id=p_member_id AND p.role<>'admin'
  ) THEN
    RAISE EXCEPTION 'Không tìm thấy hồ sơ thành viên.';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id',t.id,
    'ticket_code',t.ticket_code,
    'subject',t.subject,
    'status',t.status,
    'created_at',t.created_at,
    'updated_at',t.updated_at,
    'last_message_at',t.last_message_at,
    'resolution_code',t.resolution_code,
    'resolution_summary',t.resolution_summary,
    'resolved_at',t.resolved_at,
    'rejection_reason',t.rejection_reason,
    'archive_outcome',a.outcome,
    'archive_confirmed_at',a.confirmed_at,
    'conversation_snapshot',COALESCE(a.conversation_snapshot,'[]'::jsonb)
  ) ORDER BY COALESCE(t.last_message_at,t.created_at) DESC,t.id DESC),'[]'::jsonb)
  INTO v_history
  FROM public.chogame_support_tickets t
  LEFT JOIN public.chogame_support_resolution_archive a ON a.ticket_id=t.id
  WHERE t.user_id=p_member_id;

  RETURN v_history;
END;
$$;
REVOKE ALL ON FUNCTION public.chogame_admin_get_member_support_history(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_get_member_support_history(uuid) TO authenticated;

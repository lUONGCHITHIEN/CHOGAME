CREATE OR REPLACE FUNCTION public.chogame_admin_get_member_support_timeline(p_member_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE v_timeline jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF p_member_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id=p_member_id AND p.role<>'admin'
  ) THEN
    RAISE EXCEPTION 'Không tìm thấy hồ sơ thành viên.';
  END IF;

  WITH member_tickets AS (
    SELECT t.id,t.ticket_code,t.subject
    FROM public.chogame_support_tickets t
    WHERE t.user_id=p_member_id
  ),
  live_messages AS (
    SELECT
      m.id::text AS message_id,
      m.ticket_id,
      t.ticket_code,
      t.subject,
      m.sender_role,
      m.body,
      m.created_at,
      m.attachment_path,
      m.attachment_name,
      'live'::text AS source
    FROM public.chogame_support_messages m
    JOIN member_tickets t ON t.id=m.ticket_id
  ),
  archived_snapshot AS (
    SELECT
      t.id::text || ':snapshot:' || item.ordinality::text AS message_id,
      t.id AS ticket_id,
      t.ticket_code,
      t.subject,
      item.message->>'sender_role' AS sender_role,
      item.message->>'body' AS body,
      NULLIF(item.message->>'created_at','')::timestamptz AS created_at,
      NULLIF(item.message->>'attachment_path','') AS attachment_path,
      NULLIF(item.message->>'attachment_name','') AS attachment_name,
      'archive_snapshot'::text AS source
    FROM public.chogame_support_resolution_archive a
    JOIN member_tickets t ON t.id=a.ticket_id
    CROSS JOIN LATERAL jsonb_array_elements(
      CASE WHEN jsonb_typeof(a.conversation_snapshot)='array'
           THEN a.conversation_snapshot ELSE '[]'::jsonb END
    ) WITH ORDINALITY AS item(message,ordinality)
    WHERE NOT EXISTS (
      SELECT 1 FROM public.chogame_support_messages m
      WHERE m.ticket_id=t.id
    )
  ),
  combined AS (
    SELECT * FROM live_messages
    UNION ALL
    SELECT * FROM archived_snapshot
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id',message_id,
    'ticket_id',ticket_id,
    'ticket_code',ticket_code,
    'subject',subject,
    'sender_role',sender_role,
    'body',body,
    'created_at',created_at,
    'attachment_path',attachment_path,
    'attachment_name',attachment_name,
    'source',source
  ) ORDER BY created_at ASC,message_id ASC),'[]'::jsonb)
  INTO v_timeline
  FROM combined;

  RETURN v_timeline;
END;
$$;
REVOKE ALL ON FUNCTION public.chogame_admin_get_member_support_timeline(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_get_member_support_timeline(uuid) TO authenticated;

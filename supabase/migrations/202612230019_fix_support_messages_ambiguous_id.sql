-- Resolve ambiguous output-column reference in the support conversation RPC.
-- RETURNS TABLE exposes an output parameter named "id", so every ticket/message
-- reference is explicitly qualified to avoid PL/pgSQL variable/column ambiguity.
CREATE OR REPLACE FUNCTION public.chogame_support_get_messages(p_ticket_id uuid)
RETURNS TABLE(
  id uuid,
  sender_id uuid,
  sender_role text,
  body text,
  created_at timestamptz,
  read_at timestamptz,
  attachment_path text,
  attachment_name text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_is_admin boolean;
  v_owner uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;

  v_is_admin := public.chogame_is_admin();

  SELECT t.user_id
  INTO v_owner
  FROM public.chogame_support_tickets AS t
  WHERE t.id = p_ticket_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Phiếu hỗ trợ không tồn tại.';
  END IF;

  IF NOT v_is_admin AND v_owner <> v_uid THEN
    RAISE EXCEPTION 'Bạn không có quyền xem hội thoại này.';
  END IF;

  UPDATE public.chogame_support_messages AS m
  SET read_at = now()
  WHERE m.ticket_id = p_ticket_id
    AND m.sender_role <> CASE WHEN v_is_admin THEN 'admin' ELSE 'user' END
    AND m.read_at IS NULL;

  RETURN QUERY
  SELECT
    m.id,
    m.sender_id,
    m.sender_role,
    m.body,
    m.created_at,
    m.read_at,
    m.attachment_path,
    m.attachment_name
  FROM public.chogame_support_messages AS m
  WHERE m.ticket_id = p_ticket_id
  ORDER BY m.created_at;
END;
$function$;

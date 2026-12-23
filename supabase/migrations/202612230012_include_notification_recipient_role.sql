
DROP FUNCTION IF EXISTS public.chogame_list_notifications(integer);

CREATE FUNCTION public.chogame_list_notifications(p_limit integer DEFAULT 30)
RETURNS TABLE(
  id uuid,
  title text,
  body text,
  notification_type text,
  recipient_role text,
  reference_id uuid,
  created_at timestamptz,
  read_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_is_admin boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;

  v_is_admin := public.chogame_is_admin();

  IF v_is_admin THEN
    RETURN QUERY
      SELECT n.id,n.title,n.body,n.notification_type,n.recipient_role,
             n.reference_id,n.created_at,n.read_at
      FROM public.chogame_notifications n
      WHERE n.recipient_role='admin'
      ORDER BY n.created_at DESC
      LIMIT GREATEST(1,LEAST(COALESCE(p_limit,30),100));
  ELSE
    RETURN QUERY
      SELECT n.id,n.title,n.body,n.notification_type,n.recipient_role,
             n.reference_id,n.created_at,n.read_at
      FROM public.chogame_notifications n
      WHERE n.recipient_role='user' AND n.recipient_user_id=v_uid
      ORDER BY n.created_at DESC
      LIMIT GREATEST(1,LEAST(COALESCE(p_limit,30),100));
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_list_notifications(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_list_notifications(integer) TO authenticated;

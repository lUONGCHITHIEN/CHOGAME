
DROP FUNCTION IF EXISTS public.chogame_list_notifications(integer);
DROP FUNCTION IF EXISTS public.chogame_mark_notification_read(uuid);
DROP FUNCTION IF EXISTS public.chogame_mark_all_notifications_read();

CREATE FUNCTION public.chogame_list_notifications(
  p_limit integer DEFAULT 40,
  p_channel text DEFAULT 'user'
)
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
  v_channel text := lower(COALESCE(NULLIF(BTRIM(p_channel),''),'user'));
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;

  IF v_channel='admin' THEN
    IF NOT public.chogame_is_admin() THEN
      RAISE EXCEPTION 'Không có quyền xem thông báo quản trị.';
    END IF;

    RETURN QUERY
      SELECT n.id,n.title,n.body,n.notification_type,n.recipient_role,
             n.reference_id,n.created_at,n.read_at
      FROM public.chogame_notifications n
      WHERE n.recipient_role='admin'
      ORDER BY n.created_at DESC
      LIMIT GREATEST(1,LEAST(COALESCE(p_limit,40),100));

  ELSIF v_channel='user' THEN
    -- The member-facing bell is an independent inbox, even when the same
    -- signed-in account also has the Admin role.
    RETURN QUERY
      SELECT n.id,n.title,n.body,n.notification_type,n.recipient_role,
             n.reference_id,n.created_at,n.read_at
      FROM public.chogame_notifications n
      WHERE n.recipient_role='user'
        AND n.recipient_user_id=v_uid
      ORDER BY n.created_at DESC
      LIMIT GREATEST(1,LEAST(COALESCE(p_limit,40),100));

  ELSE
    RAISE EXCEPTION 'Kênh thông báo không hợp lệ.';
  END IF;
END;
$function$;

CREATE FUNCTION public.chogame_mark_notification_read(
  p_notification_id uuid,
  p_channel text DEFAULT 'user'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_channel text := lower(COALESCE(NULLIF(BTRIM(p_channel),''),'user'));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;

  IF v_channel='admin' THEN
    IF NOT public.chogame_is_admin() THEN
      RAISE EXCEPTION 'Không có quyền cập nhật thông báo quản trị.';
    END IF;
    UPDATE public.chogame_notifications
    SET read_at=COALESCE(read_at,now())
    WHERE id=p_notification_id AND recipient_role='admin';

  ELSIF v_channel='user' THEN
    UPDATE public.chogame_notifications
    SET read_at=COALESCE(read_at,now())
    WHERE id=p_notification_id
      AND recipient_role='user'
      AND recipient_user_id=v_uid;

  ELSE
    RAISE EXCEPTION 'Kênh thông báo không hợp lệ.';
  END IF;
END;
$function$;

CREATE FUNCTION public.chogame_mark_all_notifications_read(
  p_channel text DEFAULT 'user'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_channel text := lower(COALESCE(NULLIF(BTRIM(p_channel),''),'user'));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;

  IF v_channel='admin' THEN
    IF NOT public.chogame_is_admin() THEN
      RAISE EXCEPTION 'Không có quyền cập nhật thông báo quản trị.';
    END IF;
    UPDATE public.chogame_notifications
    SET read_at=now()
    WHERE recipient_role='admin' AND read_at IS NULL;

  ELSIF v_channel='user' THEN
    UPDATE public.chogame_notifications
    SET read_at=now()
    WHERE recipient_role='user'
      AND recipient_user_id=v_uid
      AND read_at IS NULL;

  ELSE
    RAISE EXCEPTION 'Kênh thông báo không hợp lệ.';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_list_notifications(integer,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_list_notifications(integer,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_mark_notification_read(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_mark_notification_read(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.chogame_mark_all_notifications_read(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_mark_all_notifications_read(text) TO authenticated;

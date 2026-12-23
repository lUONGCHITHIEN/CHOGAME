BEGIN;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS moderation_warning text,
  ADD COLUMN IF NOT EXISTS moderation_warning_at timestamptz;

-- Keep the short, Admin-authored warning visible to both order participants.
CREATE OR REPLACE FUNCTION public.chogame_sync_order_moderation_warning()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_warning text;
BEGIN
  IF NEW.status='warned' AND NEW.warning_text IS NOT NULL THEN
    v_warning := left(trim(NEW.warning_text),1000);
  ELSIF NEW.case_type='timeout' AND NEW.status='open' THEN
    v_warning := 'Đơn hàng đã quá thời hạn 24 giờ. CHỢGAME đang khóa xác nhận và chuyển Admin kiểm tra nội dung chat, thời gian bàn giao và trách nhiệm của hai bên.';
  ELSIF NEW.status='terminated' AND NEW.case_type='violation' THEN
    v_warning := 'Đơn đã bị Admin kết thúc do vi phạm: ' || left(coalesce(NEW.resolution_note,'Đã xác định vi phạm'),800) || '. Tiền người mua được hoàn đủ; sản phẩm đã bị gỡ khỏi sàn và khoản phạt 5% đã được ghi nhận.';
  ELSE
    RETURN NEW;
  END IF;

  UPDATE public.orders
  SET moderation_warning=v_warning,
      moderation_warning_at=now()
  WHERE id=NEW.order_id;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS chogame_sync_order_moderation_warning ON public.chogame_order_moderation_cases;
CREATE TRIGGER chogame_sync_order_moderation_warning
AFTER INSERT OR UPDATE OF status, case_type, warning_text, resolution_note
ON public.chogame_order_moderation_cases
FOR EACH ROW
EXECUTE FUNCTION public.chogame_sync_order_moderation_warning();

-- Admin warning is both persisted in the case log and shown as a compact
-- yellow banner in each participant's order card/chat.
CREATE OR REPLACE FUNCTION public.chogame_admin_warn_order(
  p_order_id uuid,
  p_warning text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order public.orders%rowtype;
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  IF length(trim(coalesce(p_warning,''))) < 5 THEN RAISE EXCEPTION 'Nội dung cảnh báo phải có ít nhất 5 ký tự.'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Không tìm thấy đơn hàng.'; END IF;

  INSERT INTO public.chogame_order_moderation_cases(
    order_id,case_type,status,warning_text,opened_at,warned_at,updated_at
  )
  VALUES(p_order_id,'violation','warned',left(trim(p_warning),1000),now(),now(),now())
  ON CONFLICT(order_id) DO UPDATE
  SET case_type='violation',
      status=CASE WHEN public.chogame_order_moderation_cases.status='terminated'
                  THEN 'terminated' ELSE 'warned' END,
      warning_text=left(trim(p_warning),1000),
      warned_at=now(),
      updated_at=now();

  INSERT INTO public.chogame_order_moderation_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,auth.uid(),'admin_warning',left(trim(p_warning),1000));

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  )
  VALUES
    (v_order.buyer_id,'user','CẢNH BÁO KIỂM DUYỆT CHO ĐƠN '||v_order.order_code,
     left(trim(p_warning),1000)||' Hãy tiếp tục trao đổi trong chat CHỢGAME và không chia sẻ thông tin liên hệ bên ngoài.',
     'order_moderation_warning',p_order_id),
    (v_order.seller_id,'user','CẢNH BÁO KIỂM DUYỆT CHO ĐƠN '||v_order.order_code,
     left(trim(p_warning),1000)||' Hãy tiếp tục trao đổi trong chat CHỢGAME và không chia sẻ thông tin liên hệ bên ngoài.',
     'order_moderation_warning',p_order_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_warn_order(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_warn_order(uuid,text) TO authenticated;

COMMIT;
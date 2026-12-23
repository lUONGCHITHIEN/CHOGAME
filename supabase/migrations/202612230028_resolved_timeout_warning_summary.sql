CREATE OR REPLACE FUNCTION public.chogame_sync_order_moderation_warning()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_warning text;
  v_party text;
BEGIN
  IF NEW.status='warned' AND NEW.warning_text IS NOT NULL THEN
    v_warning := left(trim(NEW.warning_text),1000);
  ELSIF NEW.case_type='timeout' AND NEW.status='open' THEN
    v_warning := 'Đơn hàng đã quá thời hạn 24 giờ. CHỢGAME đang khóa xác nhận và chuyển Admin kiểm tra nội dung chat, thời gian bàn giao và trách nhiệm của hai bên.';
  ELSIF NEW.case_type='timeout' AND NEW.status='resolved' THEN
    v_party := CASE NEW.defaulting_party WHEN 'seller' THEN 'người bán' WHEN 'buyer' THEN 'người mua' ELSE 'bên vi phạm' END;
    v_warning := 'Admin đã xử lý đơn quá hạn và xác định ' || v_party ||
      ' không hoàn tất nghĩa vụ đúng thời hạn. Phí 4% đã được ghi nhận theo kết luận xử lý của đơn.';
  ELSIF NEW.status='terminated' AND NEW.case_type='violation' THEN
    v_warning := 'Đơn đã bị Admin kết thúc do vi phạm: ' || left(coalesce(NEW.resolution_note,'Đã xác định vi phạm'),800) ||
      '. Tiền người mua được hoàn đủ; sản phẩm đã bị gỡ khỏi sàn và khoản phạt 5% đã được ghi nhận.';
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

REVOKE ALL ON FUNCTION public.chogame_sync_order_moderation_warning() FROM PUBLIC, anon, authenticated;
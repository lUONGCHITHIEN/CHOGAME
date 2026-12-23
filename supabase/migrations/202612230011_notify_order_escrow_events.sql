
CREATE OR REPLACE FUNCTION public.chogame_notify_escrow_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order_code text;
  v_body text;
BEGIN
  SELECT o.order_code INTO v_order_code
  FROM public.orders o
  WHERE o.id=NEW.order_id;

  IF TG_OP='INSERT' THEN
    v_body := 'Giao dịch '||COALESCE(v_order_code,NEW.order_id::text)||' đã được đưa vào quy trình giữ tiền.';

    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Giao dịch mới vào trạng thái giữ tiền',v_body,'escrow_created_admin',NEW.id);

    IF NEW.buyer_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(NEW.buyer_id,'user','Đơn mua đã được tạo',v_body,'escrow_created',NEW.order_id);
    END IF;

    IF NEW.seller_id IS NOT NULL AND NEW.seller_id IS DISTINCT FROM NEW.buyer_id THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(NEW.seller_id,'user','Sản phẩm của bạn có đơn mới',v_body,'escrow_created',NEW.order_id);
    END IF;

    RETURN NEW;
  END IF;

  IF NEW.status IS DISTINCT FROM OLD.status THEN
    v_body := 'Giao dịch '||COALESCE(v_order_code,NEW.order_id::text)||' chuyển sang trạng thái giữ tiền: '||NEW.status||'.';

    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Cập nhật trạng thái giao dịch',v_body,'escrow_status_admin',NEW.id);

    IF NEW.buyer_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(NEW.buyer_id,'user','Cập nhật đơn mua',v_body,'escrow_status',NEW.order_id);
    END IF;

    IF NEW.seller_id IS NOT NULL AND NEW.seller_id IS DISTINCT FROM NEW.buyer_id THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(NEW.seller_id,'user','Cập nhật đơn bán',v_body,'escrow_status',NEW.order_id);
    END IF;

  ELSIF NEW.buyer_confirmed IS DISTINCT FROM OLD.buyer_confirmed AND NEW.buyer_confirmed THEN
    v_body := 'Người mua đã xác nhận nhận hàng cho đơn '||COALESCE(v_order_code,NEW.order_id::text)||'.';

    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Người mua đã xác nhận nhận hàng',v_body,'escrow_buyer_confirmed_admin',NEW.id);

    IF NEW.seller_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(NEW.seller_id,'user','Người mua xác nhận nhận hàng',v_body,'escrow_buyer_confirmed',NEW.order_id);
    END IF;

  ELSIF NEW.seller_confirmed IS DISTINCT FROM OLD.seller_confirmed AND NEW.seller_confirmed THEN
    v_body := 'Người bán đã xác nhận bàn giao cho đơn '||COALESCE(v_order_code,NEW.order_id::text)||'.';

    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Người bán đã xác nhận bàn giao',v_body,'escrow_seller_confirmed_admin',NEW.id);

    IF NEW.buyer_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
      VALUES(NEW.buyer_id,'user','Người bán đã xác nhận bàn giao',v_body,'escrow_seller_confirmed',NEW.order_id);
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS chogame_notify_escrow_events ON public.order_escrows;
CREATE TRIGGER chogame_notify_escrow_events
AFTER INSERT OR UPDATE OF status,buyer_confirmed,seller_confirmed
ON public.order_escrows
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_escrow_events();

REVOKE ALL ON FUNCTION public.chogame_notify_escrow_events() FROM PUBLIC, anon, authenticated;

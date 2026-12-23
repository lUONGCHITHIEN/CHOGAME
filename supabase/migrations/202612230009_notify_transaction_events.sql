
CREATE OR REPLACE FUNCTION public.chogame_notify_transaction_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_buyer uuid;
  v_seller uuid;
  v_order_code text;
  v_title text;
  v_body text;
BEGIN
  SELECT o.buyer_id,o.seller_id,o.order_code
  INTO v_buyer,v_seller,v_order_code
  FROM public.orders o
  WHERE o.id=NEW.order_id;

  IF NOT FOUND THEN RETURN NEW; END IF;

  IF TG_OP='INSERT' THEN
    v_title := 'Giao dịch mới cần theo dõi';
    v_body := 'Giao dịch của đơn '||COALESCE(v_order_code,NEW.order_id::text)||' vừa được ghi nhận với trạng thái '||NEW.status||'.';
    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin',v_title,v_body,'transaction_new',NEW.id);
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    v_title := 'Giao dịch thay đổi trạng thái';
    v_body := 'Giao dịch của đơn '||COALESCE(v_order_code,NEW.order_id::text)||' chuyển sang trạng thái '||NEW.status||'.';
    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin',v_title,v_body,'transaction_update_admin',NEW.id);
  ELSE
    RETURN NEW;
  END IF;

  IF v_buyer IS NOT NULL THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(v_buyer,'user','Cập nhật giao dịch',v_body,'transaction_update',NEW.order_id);
  END IF;

  IF v_seller IS NOT NULL AND v_seller IS DISTINCT FROM v_buyer THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(v_seller,'user','Cập nhật giao dịch',v_body,'transaction_update',NEW.order_id);
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS chogame_notify_transaction_events ON public.transactions;
CREATE TRIGGER chogame_notify_transaction_events
AFTER INSERT OR UPDATE OF status ON public.transactions
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_transaction_events();


CREATE OR REPLACE FUNCTION public.chogame_notify_order_events()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF TG_OP='INSERT' THEN
    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Đơn hàng mới trên sàn',
      'Đơn '||COALESCE(NEW.order_code,'mới')||' vừa được tạo. Vào mục Đơn hàng để kiểm tra.',
      'order_new_admin',NEW.id);
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(NEW.seller_id,'user','Có đơn hàng mới',
      'Sản phẩm của bạn vừa có đơn '||COALESCE(NEW.order_code,'mới')||'.','order_new',NEW.id);
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(NEW.buyer_id,'user','Đơn hàng cập nhật',
      'Đơn '||COALESCE(NEW.order_code,'hàng')||' chuyển sang trạng thái '||NEW.status||'.','order_update',NEW.id);
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES(NEW.seller_id,'user','Đơn hàng cập nhật',
      'Đơn '||COALESCE(NEW.order_code,'hàng')||' chuyển sang trạng thái '||NEW.status||'.','order_update',NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_notify_product_new()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.status='pending' THEN
    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Tin đăng mới chờ duyệt',
      'Sản phẩm '||COALESCE(NEW.product_code,'mới')||' · '||COALESCE(NEW.game_name,'')||' đang chờ kiểm duyệt.',
      'product_new_admin',NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS chogame_notify_product_new ON public.products;
CREATE TRIGGER chogame_notify_product_new
AFTER INSERT ON public.products
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_product_new();

CREATE OR REPLACE FUNCTION public.chogame_notify_profile_new()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.role IS DISTINCT FROM 'admin' THEN
    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES('admin','Thành viên mới đăng ký',
      'Một thành viên mới vừa tạo tài khoản'||CASE WHEN NULLIF(BTRIM(NEW.full_name),'') IS NOT NULL THEN ': '||NEW.full_name ELSE '.' END,
      'profile_new_admin',NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS chogame_notify_profile_new ON public.profiles;
CREATE TRIGGER chogame_notify_profile_new
AFTER INSERT ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.chogame_notify_profile_new();

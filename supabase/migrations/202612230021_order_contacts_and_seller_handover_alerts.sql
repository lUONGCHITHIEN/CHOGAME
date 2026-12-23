-- CHOGAME order handover contacts, buyer policy acknowledgement UI support,
-- and actionable seller payment notifications.
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS seller_name text,
  ADD COLUMN IF NOT EXISTS seller_phone text,
  ADD COLUMN IF NOT EXISTS seller_zalo_phone text,
  ADD COLUMN IF NOT EXISTS seller_email text,
  ADD COLUMN IF NOT EXISTS buyer_name text,
  ADD COLUMN IF NOT EXISTS buyer_phone text,
  ADD COLUMN IF NOT EXISTS buyer_zalo_phone text,
  ADD COLUMN IF NOT EXISTS buyer_email text;

-- Preserve contact details with every existing order. Orders are readable only
-- by their buyer, seller, or Admin under the existing RLS policy.
UPDATE public.orders AS o
SET
  seller_name = COALESCE(o.seller_name, sp.full_name),
  seller_phone = COALESCE(o.seller_phone, sp.phone),
  seller_zalo_phone = COALESCE(o.seller_zalo_phone, sp.zalo_phone),
  seller_email = COALESCE(o.seller_email, su.email::text),
  buyer_name = COALESCE(o.buyer_name, bp.full_name),
  buyer_phone = COALESCE(o.buyer_phone, bp.phone),
  buyer_zalo_phone = COALESCE(o.buyer_zalo_phone, bp.zalo_phone),
  buyer_email = COALESCE(o.buyer_email, bu.email::text)
FROM public.profiles AS sp
LEFT JOIN auth.users AS su ON su.id = sp.id
LEFT JOIN public.profiles AS bp ON true
LEFT JOIN auth.users AS bu ON bu.id = bp.id
WHERE sp.id = o.seller_id
  AND bp.id = o.buyer_id;

-- Fill party-contact snapshots inside the same trusted order insert used by
-- the purchase RPC. The client cannot choose or spoof these values.
CREATE OR REPLACE FUNCTION public.chogame_fill_order_memo()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_game text;
  v_seller uuid;
  v_seller_name text;
  v_seller_phone text;
  v_seller_zalo text;
  v_seller_email text;
  v_buyer_name text;
  v_buyer_phone text;
  v_buyer_zalo text;
  v_buyer_email text;
  v_game_slug text;
  v_seller_slug text;
  v_number text;
BEGIN
  SELECT pr.game_name,pr.seller_id,sp.full_name,sp.phone,sp.zalo_phone,su.email::text
  INTO v_game,v_seller,v_seller_name,v_seller_phone,v_seller_zalo,v_seller_email
  FROM public.products AS pr
  LEFT JOIN public.profiles AS sp ON sp.id=pr.seller_id
  LEFT JOIN auth.users AS su ON su.id=pr.seller_id
  WHERE pr.id=NEW.product_id;

  SELECT bp.full_name,bp.phone,bp.zalo_phone,bu.email::text
  INTO v_buyer_name,v_buyer_phone,v_buyer_zalo,v_buyer_email
  FROM public.profiles AS bp
  LEFT JOIN auth.users AS bu ON bu.id=bp.id
  WHERE bp.id=NEW.buyer_id;

  NEW.seller_name := COALESCE(NEW.seller_name,v_seller_name);
  NEW.seller_phone := COALESCE(NEW.seller_phone,v_seller_phone);
  NEW.seller_zalo_phone := COALESCE(NEW.seller_zalo_phone,v_seller_zalo);
  NEW.seller_email := COALESCE(NEW.seller_email,v_seller_email);
  NEW.buyer_name := COALESCE(NEW.buyer_name,v_buyer_name);
  NEW.buyer_phone := COALESCE(NEW.buyer_phone,v_buyer_phone);
  NEW.buyer_zalo_phone := COALESCE(NEW.buyer_zalo_phone,v_buyer_zalo);
  NEW.buyer_email := COALESCE(NEW.buyer_email,v_buyer_email);

  IF FOUND OR v_game IS NOT NULL THEN
    v_number := lpad(nextval('public.chogame_order_memo_seq')::text,6,'0');
    v_game_slug := regexp_replace(
      translate(upper(left(coalesce(v_game,'GAME'),24)),'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ','AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD'),
      '[^A-Z0-9]+','-','g'
    );
    v_game_slug := trim(both '-' from v_game_slug);
    IF v_game_slug = '' THEN v_game_slug := 'GAME'; END IF;

    v_seller_slug := regexp_replace(
      translate(upper(left(coalesce(v_seller_name,''),24)),'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỦŨƯỪỨỰỬỮỲÝỴỶỸĐ','AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD'),
      '[^A-Z0-9]+','-','g'
    );
    v_seller_slug := trim(both '-' from v_seller_slug);
    IF v_seller_slug = '' THEN
      v_seller_slug := 'SLR' || upper(substr(replace(v_seller::text,'-',''),1,6));
    END IF;

    NEW.order_code := 'MD' || v_number;
    NEW.transfer_content := 'MD' || v_number || '-' || v_game_slug ||
      '-NG-BAN-' || v_seller_slug;
  END IF;

  RETURN NEW;
END;
$function$;

-- A payment creates a seller-specific action alert and a buyer confirmation.
CREATE OR REPLACE FUNCTION public.chogame_notify_order_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_game text;
BEGIN
  IF TG_OP='INSERT' THEN
    SELECT pr.game_name INTO v_game
    FROM public.products AS pr
    WHERE pr.id=NEW.product_id;

    INSERT INTO public.chogame_notifications(
      recipient_role,title,body,notification_type,reference_id
    )
    VALUES(
      'admin','Đơn hàng mới trên sàn',
      'Đơn '||COALESCE(NEW.order_code,'mới')||' vừa được thanh toán. Vào mục Đơn hàng để kiểm tra.',
      'order_new_admin',NEW.id
    );

    INSERT INTO public.chogame_notifications(
      recipient_user_id,recipient_role,title,body,notification_type,reference_id
    )
    VALUES(
      NEW.seller_id,'user','ĐÃ NHẬN THANH TOÁN · VUI LÒNG BÀN GIAO',
      'Sản phẩm "'||COALESCE(v_game,'tài khoản game')||'" của bạn đã được người mua thanh toán '||
      to_char(NEW.amount,'FM999G999G999G990')||'đ. Mã đơn: '||COALESCE(NEW.order_code,'')||
      '. Vui lòng vào Tài khoản → Đơn hàng, kiểm tra thông tin đăng nhập và liên hệ người mua để bàn giao. '||
      'Chỉ bấm “Xác nhận đã bàn giao” sau khi đã gửi đúng tài khoản. Tiền đang được CHỢGAME giữ và chỉ quyết toán sau khi hai bên xác nhận.',
      'order_new',NEW.id
    );

    INSERT INTO public.chogame_notifications(
      recipient_user_id,recipient_role,title,body,notification_type,reference_id
    )
    VALUES(
      NEW.buyer_id,'user','THANH TOÁN THÀNH CÔNG · ĐANG CHỜ BÀN GIAO',
      'Bạn đã thanh toán đơn '||COALESCE(NEW.order_code,'')||' thành công. Tiền đang được CHỢGAME giữ. '||
      'Vào Tài khoản → Đơn hàng để xem thông tin liên hệ người bán và theo dõi bàn giao.',
      'order_paid_buyer',NEW.id
    );
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.chogame_notifications(
      recipient_user_id,recipient_role,title,body,notification_type,reference_id
    )
    VALUES(
      NEW.buyer_id,'user','Đơn hàng cập nhật',
      'Đơn '||COALESCE(NEW.order_code,'hàng')||' chuyển sang trạng thái '||NEW.status||'.',
      'order_update',NEW.id
    );
    INSERT INTO public.chogame_notifications(
      recipient_user_id,recipient_role,title,body,notification_type,reference_id
    )
    VALUES(
      NEW.seller_id,'user','Đơn hàng cập nhật',
      'Đơn '||COALESCE(NEW.order_code,'hàng')||' chuyển sang trạng thái '||NEW.status||'.',
      'order_update',NEW.id
    );
  END IF;
  RETURN NEW;
END;
$function$;

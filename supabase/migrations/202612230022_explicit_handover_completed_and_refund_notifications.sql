-- Make every handover milestone explicit to both transaction parties.
CREATE OR REPLACE FUNCTION public.chogame_notify_escrow_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order_code text;
  v_body text;
  v_title text;
BEGIN
  SELECT o.order_code
  INTO v_order_code
  FROM public.orders AS o
  WHERE o.id = NEW.order_id;

  IF TG_OP = 'INSERT' THEN
    v_body := 'Đơn ' || COALESCE(v_order_code, NEW.order_id::text) ||
      ' đã được thanh toán và tiền được CHỢGAME giữ trong lúc bàn giao.';

    INSERT INTO public.chogame_notifications(
      recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      'admin', 'Đơn mới đang được giữ tiền', v_body,
      'escrow_created_admin', NEW.id
    );

    -- Buyer and seller already receive the detailed paid-order notices from
    -- chogame_notify_order_events() when the order is created.
    RETURN NEW;
  END IF;

  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NEW.status = 'awaiting_admin_release' THEN
      v_title := 'HAI BÊN ĐÃ XÁC NHẬN · CHỜ ADMIN QUYẾT TOÁN';
      v_body := 'Cả người mua và người bán đã xác nhận bàn giao đơn ' ||
        COALESCE(v_order_code, NEW.order_id::text) ||
        '. Đơn đang chờ Admin kiểm tra và quyết toán. Vui lòng không chuyển thêm tiền ngoài hệ thống.';
    ELSIF NEW.status = 'released' THEN
      v_title := 'GIAO DỊCH ĐÃ BÀN GIAO THÀNH CÔNG';
      v_body := 'Đơn ' || COALESCE(v_order_code, NEW.order_id::text) ||
        ' đã hoàn tất: hai bên xác nhận bàn giao và Admin đã quyết toán. Hồ sơ giao dịch được lưu trong lịch sử CHỢGAME.';
    ELSIF NEW.status = 'refunded' THEN
      v_title := 'ĐƠN ĐÃ TỪ CHỐI · ĐÃ HOÀN TIỀN';
      v_body := 'Đơn ' || COALESCE(v_order_code, NEW.order_id::text) ||
        ' đã bị từ chối/hoàn tiền. Đây không phải giao dịch bàn giao thành công. Người mua được hoàn lại số dư theo kết quả xử lý của Admin.';
    ELSE
      v_title := 'CẬP NHẬT TRẠNG THÁI ĐƠN HÀNG';
      v_body := 'Đơn ' || COALESCE(v_order_code, NEW.order_id::text) ||
        ' vừa chuyển sang trạng thái: ' || NEW.status || '.';
    END IF;

    INSERT INTO public.chogame_notifications(
      recipient_role, title, body, notification_type, reference_id
    )
    VALUES('admin', v_title, v_body, 'escrow_status_admin', NEW.id);

    IF NEW.buyer_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(
        recipient_user_id, recipient_role, title, body, notification_type, reference_id
      )
      VALUES(
        NEW.buyer_id, 'user', v_title, v_body,
        CASE WHEN NEW.status = 'released' THEN 'order_handover_completed'
             WHEN NEW.status = 'refunded' THEN 'order_refunded'
             ELSE 'escrow_status' END,
        NEW.order_id
      );
    END IF;

    IF NEW.seller_id IS NOT NULL AND NEW.seller_id IS DISTINCT FROM NEW.buyer_id THEN
      INSERT INTO public.chogame_notifications(
        recipient_user_id, recipient_role, title, body, notification_type, reference_id
      )
      VALUES(
        NEW.seller_id, 'user', v_title, v_body,
        CASE WHEN NEW.status = 'released' THEN 'order_handover_completed'
             WHEN NEW.status = 'refunded' THEN 'order_refunded'
             ELSE 'escrow_status' END,
        NEW.order_id
      );
    END IF;

    RETURN NEW;
  END IF;

  IF NEW.buyer_confirmed IS DISTINCT FROM OLD.buyer_confirmed AND NEW.buyer_confirmed THEN
    v_body := 'Người mua đã xác nhận nhận tài khoản cho đơn ' ||
      COALESCE(v_order_code, NEW.order_id::text) ||
      '. Người bán hãy kiểm tra trạng thái đơn trong Tài khoản → Đơn hàng.';

    INSERT INTO public.chogame_notifications(
      recipient_role, title, body, notification_type, reference_id
    )
    VALUES('admin', 'NGƯỜI MUA ĐÃ XÁC NHẬN NHẬN TÀI KHOẢN', v_body,
      'escrow_buyer_confirmed_admin', NEW.id);

    IF NEW.seller_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(
        recipient_user_id, recipient_role, title, body, notification_type, reference_id
      )
      VALUES(NEW.seller_id, 'user', 'NGƯỜI MUA ĐÃ XÁC NHẬN NHẬN TÀI KHOẢN',
        v_body, 'escrow_buyer_confirmed', NEW.order_id);
    END IF;

  ELSIF NEW.seller_confirmed IS DISTINCT FROM OLD.seller_confirmed AND NEW.seller_confirmed THEN
    v_body := 'Người bán đã xác nhận bàn giao đơn ' ||
      COALESCE(v_order_code, NEW.order_id::text) ||
      '. Vui lòng vào Tài khoản → Đơn hàng, liên hệ người bán, kiểm tra đăng nhập và chỉ xác nhận đã nhận khi tài khoản hoạt động đúng.';

    INSERT INTO public.chogame_notifications(
      recipient_role, title, body, notification_type, reference_id
    )
    VALUES('admin', 'NGƯỜI BÁN ĐÃ XÁC NHẬN BÀN GIAO', v_body,
      'escrow_seller_confirmed_admin', NEW.id);

    IF NEW.buyer_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(
        recipient_user_id, recipient_role, title, body, notification_type, reference_id
      )
      VALUES(NEW.buyer_id, 'user', 'NGƯỜI BÁN ĐÃ BÀN GIAO · VUI LÒNG KIỂM TRA',
        v_body, 'escrow_seller_confirmed', NEW.order_id);
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

-- Avoid duplicate generic notices when the escrow notification above already
-- reports the final released/refunded outcome.
CREATE OR REPLACE FUNCTION public.chogame_notify_order_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_game text;
  v_escrow_status text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT pr.game_name INTO v_game
    FROM public.products AS pr
    WHERE pr.id = NEW.product_id;

    INSERT INTO public.chogame_notifications(
      recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      'admin', 'Đơn hàng mới trên sàn',
      'Đơn ' || COALESCE(NEW.order_code, 'mới') ||
      ' vừa được thanh toán. Vào mục Đơn hàng để kiểm tra.',
      'order_new_admin', NEW.id
    );

    INSERT INTO public.chogame_notifications(
      recipient_user_id, recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      NEW.seller_id, 'user', 'ĐÃ NHẬN THANH TOÁN · VUI LÒNG BÀN GIAO',
      'Sản phẩm "' || COALESCE(v_game, 'tài khoản game') ||
      '" của bạn đã được người mua thanh toán ' ||
      to_char(NEW.amount, 'FM999G999G999G990') || 'đ. Mã đơn: ' ||
      COALESCE(NEW.order_code, '') ||
      '. Vui lòng vào Tài khoản → Đơn hàng, kiểm tra thông tin đăng nhập và liên hệ người mua để bàn giao. ' ||
      'Chỉ bấm “Xác nhận đã bàn giao” sau khi đã gửi đúng tài khoản. Tiền đang được CHỢGAME giữ và chỉ quyết toán sau khi hai bên xác nhận.',
      'order_new', NEW.id
    );

    INSERT INTO public.chogame_notifications(
      recipient_user_id, recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      NEW.buyer_id, 'user', 'THANH TOÁN THÀNH CÔNG · ĐANG CHỜ BÀN GIAO',
      'Bạn đã thanh toán đơn ' || COALESCE(NEW.order_code, '') ||
      ' thành công. Tiền đang được CHỢGAME giữ. Vào Tài khoản → Đơn hàng để xem thông tin liên hệ người bán và theo dõi bàn giao.',
      'order_paid_buyer', NEW.id
    );

  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    SELECT e.status INTO v_escrow_status
    FROM public.order_escrows AS e
    WHERE e.order_id = NEW.id;

    -- Final escrow outcome has its own explicit user notification.
    IF (NEW.status = 'completed' AND v_escrow_status = 'released')
       OR (NEW.status = 'cancelled' AND v_escrow_status = 'refunded') THEN
      RETURN NEW;
    END IF;

    INSERT INTO public.chogame_notifications(
      recipient_user_id, recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      NEW.buyer_id, 'user', 'Đơn hàng cập nhật',
      'Đơn ' || COALESCE(NEW.order_code, 'hàng') ||
      ' vừa được cập nhật. Trạng thái: ' || NEW.status || '.',
      'order_update', NEW.id
    );

    INSERT INTO public.chogame_notifications(
      recipient_user_id, recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      NEW.seller_id, 'user', 'Đơn hàng cập nhật',
      'Đơn ' || COALESCE(NEW.order_code, 'hàng') ||
      ' vừa được cập nhật. Trạng thái: ' || NEW.status || '.',
      'order_update', NEW.id
    );
  END IF;
  RETURN NEW;
END;
$function$;

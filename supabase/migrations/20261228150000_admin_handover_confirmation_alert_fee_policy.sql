CREATE OR REPLACE FUNCTION public.chogame_notify_escrow_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order_code text;
  v_body text;
  v_title text;
  v_amount_summary text;
BEGIN
  SELECT o.order_code
  INTO v_order_code
  FROM public.orders AS o
  WHERE o.id = NEW.order_id;

  v_amount_summary :=
    ' Giá trị đơn đang giữ: ' || COALESCE(NEW.gross_amount,0)::text || 'đ.' ||
    ' Phí sàn dự kiến (' || COALESCE(NEW.commission_percent,5)::text || '%): ' ||
      COALESCE(NEW.commission_amount,0)::text || 'đ.' ||
    ' Người bán dự kiến nhận: ' || COALESCE(NEW.seller_amount,0)::text || 'đ.' ||
    ' Khoản phí chỉ được hạch toán khi Admin xem xét và duyệt quyết toán; hiện tại tiền vẫn đang được CHỢGAME tạm giữ.';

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
    RETURN NEW;
  END IF;

  -- When the second party confirms, escrow status changes to
  -- awaiting_admin_release. Notify Admin once with the complete fee split.
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NEW.status = 'awaiting_admin_release' THEN
      v_title := 'CẦN ADMIN XEM XÉT · HAI BÊN ĐÃ XÁC NHẬN';
      v_body := 'Người mua và người bán đều đã xác nhận bàn giao đơn ' ||
        COALESCE(v_order_code, NEW.order_id::text) ||
        '. Đơn chưa tự động hoàn tất và chưa tự động chuyển tiền; đang chờ Admin kiểm tra chat, tình trạng bàn giao và duyệt quyết toán.' ||
        v_amount_summary;
    ELSIF NEW.status = 'released' THEN
      v_title := 'GIAO DỊCH ĐÃ ĐƯỢC ADMIN QUYẾT TOÁN';
      v_body := 'Đơn ' || COALESCE(v_order_code, NEW.order_id::text) ||
        ' đã được Admin quyết toán. Hồ sơ giao dịch được lưu trong lịch sử CHỢGAME.';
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

  -- A single buyer confirmation notifies Admin and the seller.
  IF NEW.buyer_confirmed IS DISTINCT FROM OLD.buyer_confirmed AND NEW.buyer_confirmed THEN
    v_title := 'NGƯỜI MUA ĐÃ XÁC NHẬN · CHỜ NGƯỜI BÁN';
    v_body := 'Người mua đã xác nhận nhận tài khoản cho đơn ' ||
      COALESCE(v_order_code, NEW.order_id::text) ||
      '. Hiện người bán chưa xác nhận bàn giao. Đơn vẫn đang trong bước bàn giao; chưa quyết toán.' ||
      v_amount_summary;

    INSERT INTO public.chogame_notifications(
      recipient_role, title, body, notification_type, reference_id
    )
    VALUES('admin', v_title, v_body, 'escrow_buyer_confirmed_admin', NEW.id);

    IF NEW.seller_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(
        recipient_user_id, recipient_role, title, body, notification_type, reference_id
      )
      VALUES(NEW.seller_id, 'user', v_title, v_body,
        'escrow_buyer_confirmed', NEW.order_id);
    END IF;

  ELSIF NEW.seller_confirmed IS DISTINCT FROM OLD.seller_confirmed AND NEW.seller_confirmed THEN
    v_title := 'NGƯỜI BÁN ĐÃ XÁC NHẬN · CHỜ NGƯỜI MUA';
    v_body := 'Người bán đã xác nhận bàn giao đơn ' ||
      COALESCE(v_order_code, NEW.order_id::text) ||
      '. Hiện người mua chưa xác nhận đã nhận và kiểm tra tài khoản. Đơn vẫn đang trong bước bàn giao; chưa quyết toán.' ||
      v_amount_summary;

    INSERT INTO public.chogame_notifications(
      recipient_role, title, body, notification_type, reference_id
    )
    VALUES('admin', v_title, v_body, 'escrow_seller_confirmed_admin', NEW.id);

    IF NEW.buyer_id IS NOT NULL THEN
      INSERT INTO public.chogame_notifications(
        recipient_user_id, recipient_role, title, body, notification_type, reference_id
      )
      VALUES(NEW.buyer_id, 'user', v_title, v_body,
        'escrow_seller_confirmed', NEW.order_id);
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.chogame_notify_escrow_events() FROM PUBLIC, anon, authenticated;

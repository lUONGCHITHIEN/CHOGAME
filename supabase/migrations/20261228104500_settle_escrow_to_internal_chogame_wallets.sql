-- CHOGAME order escrow is settled through internal wallet ledger only.
-- No bank transfer, bank details, receipt upload or payout proof is required.
CREATE OR REPLACE FUNCTION public.chogame_admin_adjudicate_order(p_order_id uuid, p_case_type text, p_defaulting_party text, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_e public.order_escrows%rowtype;
  v_o public.orders%rowtype;
  v_penalty bigint:=0;
  v_note text:=left(trim(coalesce(p_note,'')),1000);
  v_payout public.chogame_order_payouts%rowtype;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF p_case_type NOT IN ('violation','timeout','early_refund') THEN
    RAISE EXCEPTION 'Loại xử lý không hợp lệ.';
  END IF;
  IF p_case_type='early_refund' THEN
    IF p_defaulting_party<>'none' OR char_length(v_note)<5 THEN
      RAISE EXCEPTION 'Hoàn tiền sớm cần lý do từ 5 ký tự.';
    END IF;
  ELSE
    IF p_defaulting_party NOT IN ('buyer','seller') OR char_length(v_note)<10 THEN
      RAISE EXCEPTION 'Chọn bên chịu trách nhiệm và ghi căn cứ ít nhất 10 ký tự.';
    END IF;
  END IF;

  SELECT * INTO v_e FROM public.order_escrows WHERE order_id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_e.status NOT IN ('held','disputed','awaiting_admin_release') THEN
    RAISE EXCEPTION 'Đơn không ở trạng thái có thể phân xử.';
  END IF;
  SELECT * INTO v_o FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_o.product_id IS NULL THEN
    RAISE EXCEPTION 'Không tìm thấy đơn hoặc sản phẩm.';
  END IF;

  IF p_case_type='timeout' THEN
    IF v_e.status<>'disputed' OR v_o.handover_deadline_at>now() THEN
      RAISE EXCEPTION 'Đơn chưa quá hạn 24 giờ hoặc chưa được đưa vào phân xử.';
    END IF;
    IF v_e.buyer_confirmed AND v_e.seller_confirmed THEN
      RAISE EXCEPTION 'Cả hai bên đã xác nhận. Hãy dùng quyết toán thông thường.';
    END IF;
    IF p_defaulting_party='seller' AND v_e.seller_confirmed THEN
      RAISE EXCEPTION 'Người bán đã xác nhận bàn giao; không thể chọn người bán là bên chịu trách nhiệm.';
    END IF;
    IF p_defaulting_party='buyer' AND v_e.buyer_confirmed THEN
      RAISE EXCEPTION 'Người mua đã xác nhận; không thể chọn người mua là bên chịu trách nhiệm.';
    END IF;
  ELSIF p_case_type='early_refund' THEN
    IF v_e.status<>'held' OR v_o.handover_deadline_at<=now() THEN
      RAISE EXCEPTION 'Chỉ hoàn tiền sớm khi đơn còn đang giữ tiền và chưa quá hạn.';
    END IF;
  ELSIF v_e.status='awaiting_admin_release' AND p_defaulting_party='buyer' THEN
    RAISE EXCEPTION 'Đơn đã chờ quyết toán; hãy kiểm tra lại lịch sử và chọn đúng quy trình xử lý.';
  END IF;

  IF EXISTS(SELECT 1 FROM public.chogame_order_refunds
    WHERE order_id=p_order_id AND status IN ('pending','paid'))
    OR EXISTS(SELECT 1 FROM public.chogame_order_payouts
    WHERE order_id=p_order_id AND status IN ('paid','wallet_credited'))
    OR EXISTS(SELECT 1 FROM public.platform_fee_ledger WHERE order_id=p_order_id) THEN
    RAISE EXCEPTION 'Đơn đã có yêu cầu hoàn hoặc quyết toán. Cần đối soát, không xử lý lần hai.';
  END IF;

  IF p_case_type='early_refund' OR p_defaulting_party='seller' THEN
    INSERT INTO public.chogame_order_refunds(
      order_id,buyer_id,refund_amount,bank_name,bank_account,bank_holder,
      case_type,reason,restore_product_on_refund,status,created_by
    ) VALUES(
      p_order_id,v_e.buyer_id,v_e.gross_amount,NULL,NULL,NULL,
      p_case_type,v_note,p_case_type<>'violation','pending',auth.uid()
    );

    IF p_case_type IN ('violation','timeout') THEN
      v_penalty:=public.chogame_apply_account_penalty(
        v_e.seller_id,p_order_id,
        CASE WHEN p_case_type='violation' THEN 'order_violation' ELSE 'timeout_failure' END,
        5.00,v_e.gross_amount,
        'Phạt người bán 5% do chịu trách nhiệm đơn '||
        coalesce(v_o.order_code,p_order_id::text)||': '||v_note
      );
      INSERT INTO public.chogame_order_moderation_cases(
        order_id,case_type,status,resolution_note,defaulting_party,
        penalty_percent,penalty_amount,refund_amount,opened_at,updated_at
      ) VALUES(
        p_order_id,p_case_type,'refund_pending',v_note,'seller',
        5.00,v_penalty,v_e.gross_amount,now(),now()
      )
      ON CONFLICT(order_id) DO UPDATE SET
        case_type=EXCLUDED.case_type,status='refund_pending',
        resolution_note=EXCLUDED.resolution_note,defaulting_party='seller',
        penalty_percent=5.00,penalty_amount=v_penalty,
        refund_amount=v_e.gross_amount,updated_at=now();
    END IF;

    UPDATE public.order_escrows SET status='awaiting_admin_refund',
      admin_note=left('Chờ Admin hoàn đủ 100% vào ví CHỢGAME của người mua/người thắng. '||v_note,1000),
      timeout_resolved_at=CASE WHEN p_case_type='timeout' THEN now() ELSE timeout_resolved_at END
    WHERE order_id=p_order_id;

    UPDATE public.orders SET status='disputed',
      timeout_flagged_at=CASE WHEN p_case_type='timeout' THEN coalesce(timeout_flagged_at,now()) ELSE timeout_flagged_at END
    WHERE id=p_order_id;

    IF p_case_type='violation' THEN
      UPDATE public.products SET status='removed',deleted_at=now(),
        deletion_reason=v_note,deleted_by=auth.uid(),rejection_reason=v_note
      WHERE id=v_o.product_id AND status='sold';
      IF NOT FOUND THEN RAISE EXCEPTION 'Không thể gỡ tin đăng vi phạm khỏi gian hàng.'; END IF;
    END IF;

    INSERT INTO public.chogame_order_moderation_events(order_id,actor_id,event_type,note,metadata)
    VALUES(
      p_order_id,auth.uid(),
      CASE WHEN p_case_type='early_refund' THEN 'early_refund_queued' ELSE p_case_type||'_seller_refund_queued' END,
      v_note,
      jsonb_build_object('defaulting_party',CASE WHEN p_case_type='early_refund' THEN 'none' ELSE 'seller' END,
        'gross_amount',v_e.gross_amount,'buyer_refund',v_e.gross_amount,
        'seller_penalty',v_penalty,'penalty_percent',CASE WHEN p_case_type='early_refund' THEN 0 ELSE 5 END,
        'settlement_method','internal_wallet','bank_transfer_required',false)
    );

    INSERT INTO public.chogame_notifications(
      recipient_user_id,recipient_role,title,body,notification_type,reference_id
    ) VALUES(
      v_e.buyer_id,'user','CHỢGAME ĐANG XỬ LÝ HOÀN 100% VÀO VÍ',
      'Khoản hoàn đủ '||to_char(v_e.gross_amount,'FM999G999G999G990')||
      'đ sẽ được cộng vào ví CHỢGAME của bạn sau khi Admin xác nhận. Lý do: '||left(v_note,220),
      'order_refund_queued',p_order_id
    );

    IF p_case_type IN ('violation','timeout') THEN
      INSERT INTO public.chogame_notifications(
        recipient_user_id,recipient_role,title,body,notification_type,reference_id
      ) VALUES(
        v_e.seller_id,'user','ĐƠN BỊ XỬ LÝ · PHẠT NGƯỜI BÁN 5%',
        'Admin xác định người bán chịu trách nhiệm. Người thắng được hoàn đủ 100%; khoản phạt riêng 5% giá trị đơn là '||
        to_char(v_penalty,'FM999G999G999G990')||
        'đ, thu từ số dư khả dụng hoặc ghi nhận phần công nợ. Khoản phạt không trừ vào tiền hoàn.',
        'order_seller_penalty_refund_pending',p_order_id
      );
    END IF;

    RETURN jsonb_build_object(
      'order_code',v_o.order_code,'refund_amount',v_e.gross_amount,
      'seller_penalty',v_penalty,'refund_status','pending',
      'settlement_method','internal_wallet'
    );
  END IF;

  -- The platform holds the gross amount in the buyer escrow.
  -- On buyer fault, Admin later releases 95% to the seller wallet and records 5% platform fee.
  INSERT INTO public.chogame_order_payouts(
    order_id,seller_id,gross_amount,commission_percent,commission_amount,seller_amount,status
  ) VALUES(
    p_order_id,v_e.seller_id,v_e.gross_amount,v_e.commission_percent,
    v_e.commission_amount,v_e.seller_amount,'pending'
  )
  ON CONFLICT(order_id) DO UPDATE SET
    seller_id=EXCLUDED.seller_id,gross_amount=EXCLUDED.gross_amount,
    commission_percent=EXCLUDED.commission_percent,
    commission_amount=EXCLUDED.commission_amount,seller_amount=EXCLUDED.seller_amount,
    status=CASE WHEN public.chogame_order_payouts.status IN ('paid','wallet_credited')
      THEN public.chogame_order_payouts.status ELSE 'pending' END,
    updated_at=now()
  RETURNING * INTO v_payout;

  IF v_payout.status<>'pending' THEN
    RAISE EXCEPTION 'Khoản quyết toán ví cho người đăng đã được xử lý trước đó.';
  END IF;

  IF p_case_type='timeout' THEN
    v_penalty:=public.chogame_apply_account_penalty(
      v_e.buyer_id,p_order_id,'timeout_failure',5.00,v_e.gross_amount,
      'Phạt người mua 5% do không xác nhận đơn '||
      coalesce(v_o.order_code,p_order_id::text)||': '||v_note
    );
  END IF;

  UPDATE public.order_escrows SET status='awaiting_admin_release',
    admin_note=left('Admin xác định người mua chịu trách nhiệm. Chờ quyết toán vào ví người đăng sau khi sàn giữ phí 5%. '||v_note,1000),
    timeout_resolved_at=CASE WHEN p_case_type='timeout' THEN now() ELSE timeout_resolved_at END
  WHERE order_id=p_order_id;

  UPDATE public.orders SET status='handover',
    timeout_flagged_at=CASE WHEN p_case_type='timeout' THEN coalesce(timeout_flagged_at,now()) ELSE timeout_flagged_at END
  WHERE id=p_order_id;

  INSERT INTO public.chogame_order_moderation_cases(
    order_id,case_type,status,resolution_note,defaulting_party,
    penalty_percent,penalty_amount,refund_amount,opened_at,resolved_at,updated_at
  ) VALUES(
    p_order_id,p_case_type,'resolved',v_note,'buyer',
    CASE WHEN p_case_type='timeout' THEN 5.00 ELSE 0 END,
    v_penalty,0,now(),now(),now()
  )
  ON CONFLICT(order_id) DO UPDATE SET
    case_type=EXCLUDED.case_type,status='resolved',
    resolution_note=EXCLUDED.resolution_note,defaulting_party='buyer',
    penalty_percent=EXCLUDED.penalty_percent,penalty_amount=EXCLUDED.penalty_amount,
    refund_amount=0,resolved_at=now(),updated_at=now();

  INSERT INTO public.chogame_order_moderation_events(order_id,actor_id,event_type,note,metadata)
  VALUES(
    p_order_id,auth.uid(),p_case_type||'_buyer_seller_wallet_payout_queued',v_note,
    jsonb_build_object('defaulting_party','buyer','gross_amount',v_e.gross_amount,
      'seller_amount',v_e.seller_amount,'platform_fee',v_e.commission_amount,
      'buyer_penalty',v_penalty,'settlement_method','internal_wallet','bank_transfer_required',false)
  );

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  ) VALUES(
    v_e.seller_id,'user','ĐƠN ĐƯỢC DUYỆT QUYẾT TOÁN · CHỜ CỘNG VÍ',
    'Admin xác định người mua chịu trách nhiệm. Sau khi Admin quyết toán, ví CHỢGAME của bạn sẽ được cộng '||
    to_char(v_e.seller_amount,'FM999G999G999G990')||'đ sau phí sàn '||
    to_char(v_e.commission_amount,'FM999G999G999G990')||'đ.',
    'order_seller_payout_queued',p_order_id
  );

  RETURN jsonb_build_object(
    'order_code',v_o.order_code,'defaulting_party','buyer',
    'seller_amount',v_e.seller_amount,'platform_fee',v_e.commission_amount,
    'buyer_penalty',v_penalty,'payout_status','pending',
    'settlement_method','internal_wallet'
  );
END;
$function$


CREATE OR REPLACE FUNCTION public.chogame_admin_confirm_order_refund(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_refund public.chogame_order_refunds%rowtype;
  v_e public.order_escrows%rowtype;
  v_buyer_wallet public.wallet_accounts%rowtype;
  v_order public.orders%rowtype;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  SELECT * INTO v_refund FROM public.chogame_order_refunds
  WHERE order_id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_refund.status<>'pending' THEN
    RAISE EXCEPTION 'Không có khoản hoàn đơn đang chờ hoặc khoản hoàn đã được xử lý.';
  END IF;

  SELECT * INTO v_e FROM public.order_escrows
  WHERE order_id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_e.status<>'awaiting_admin_refund'
     OR v_e.buyer_id<>v_refund.buyer_id
     OR v_e.gross_amount<>v_refund.refund_amount THEN
    RAISE EXCEPTION 'Số tiền hoàn hoặc trạng thái escrow không khớp.';
  END IF;

  IF EXISTS(
    SELECT 1 FROM public.wallet_ledger
    WHERE idempotency_key='order-refund-wallet:'||p_order_id
  ) THEN
    RAISE EXCEPTION 'Đơn đã có bút toán hoàn ví. Không thể cộng tiền lần hai.';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Không tìm thấy đơn hàng.'; END IF;

  SELECT * INTO v_buyer_wallet FROM public.wallet_accounts
  WHERE user_id=v_refund.buyer_id FOR UPDATE;
  IF NOT FOUND OR v_buyer_wallet.held_balance<v_refund.refund_amount THEN
    RAISE EXCEPTION 'Số dư escrow đang giữ không đủ để hoàn. Cần đối soát.';
  END IF;

  UPDATE public.wallet_accounts
  SET held_balance=held_balance-v_refund.refund_amount,
      available_balance=available_balance+v_refund.refund_amount,
      updated_at=now()
  WHERE user_id=v_refund.buyer_id
  RETURNING * INTO v_buyer_wallet;

  INSERT INTO public.wallet_ledger(
    user_id,entry_type,direction,amount,available_after,held_after,
    withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
  ) VALUES(
    v_refund.buyer_id,'escrow_refund','release',v_refund.refund_amount,
    v_buyer_wallet.available_balance,v_buyer_wallet.held_balance,
    v_buyer_wallet.withdrawal_pending_balance,'order',p_order_id,
    'order-refund-wallet:'||p_order_id,
    'Hoàn đủ 100% tiền đơn hàng vào ví CHỢGAME của người mua/người thắng'
  );

  UPDATE public.chogame_order_refunds
  SET status='paid',proof_path=NULL,settlement_method='internal_wallet',
      confirmed_by=auth.uid(),confirmed_at=now(),updated_at=now()
  WHERE order_id=p_order_id AND status='pending';
  IF NOT FOUND THEN RAISE EXCEPTION 'Khoản hoàn vừa được xử lý bởi thao tác khác.'; END IF;

  UPDATE public.order_escrows
  SET status='refunded',refunded_at=now(),refunded_by=auth.uid(),
      admin_note=left(coalesce(admin_note,'')||' · Admin đã hoàn đủ 100% vào ví CHỢGAME.',1000)
  WHERE order_id=p_order_id AND status='awaiting_admin_refund';

  UPDATE public.orders SET status='refunded' WHERE id=p_order_id;

  IF v_refund.restore_product_on_refund THEN
    UPDATE public.products
    SET status='approved',rejection_reason=NULL,deleted_at=NULL,
        deletion_reason=NULL,deleted_by=NULL
    WHERE id=v_order.product_id AND status='sold';
  END IF;

  UPDATE public.chogame_order_moderation_cases
  SET status=CASE WHEN case_type='violation' THEN 'terminated' ELSE 'resolved' END,
      resolved_at=now(),updated_at=now(),
      resolution_note=left(coalesce(resolution_note,'')||
        ' · Admin đã hoàn đủ 100% vào ví CHỢGAME.',1000)
  WHERE order_id=p_order_id AND status='refund_pending';

  INSERT INTO public.chogame_order_moderation_events(
    order_id,actor_id,event_type,note,metadata
  ) VALUES(
    p_order_id,auth.uid(),'buyer_wallet_refund_confirmed',
    'Admin xác nhận hoàn đủ 100% tiền đơn vào ví CHỢGAME của người mua/người thắng.',
    jsonb_build_object('refund_amount',v_refund.refund_amount,'settlement_method','internal_wallet')
  );

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  ) VALUES(
    v_refund.buyer_id,'user','CHỢGAME ĐÃ HOÀN 100% VÀO VÍ',
    'Ví CHỢGAME của bạn đã được cộng lại đủ '||
    to_char(v_refund.refund_amount,'FM999G999G999G990')||
    'đ cho đơn '||coalesce(v_order.order_code,p_order_id::text)||
    '. Khoản hoàn không bị khấu trừ phí sàn.',
    'order_refund_wallet_paid',p_order_id
  );
END;
$function$


CREATE OR REPLACE FUNCTION public.chogame_admin_release_escrow(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_e public.order_escrows%rowtype;
  v_payout public.chogame_order_payouts%rowtype;
  v_settings public.chogame_platform_settings%rowtype;
  v_buyer_wallet public.wallet_accounts%rowtype;
  v_seller_wallet public.wallet_accounts%rowtype;
  v_order public.orders%rowtype;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  SELECT * INTO v_settings FROM public.chogame_platform_settings WHERE id=1;
  IF NOT COALESCE(v_settings.wallet_enabled,false) THEN
    RAISE EXCEPTION 'Ví CHỢGAME đang tắt; chưa thể quyết toán đơn.';
  END IF;

  SELECT * INTO v_e FROM public.order_escrows
  WHERE order_id=p_order_id FOR UPDATE;

  IF NOT FOUND
     OR v_e.status<>'awaiting_admin_release'
     OR NOT (
       (v_e.buyer_confirmed AND v_e.seller_confirmed)
       OR EXISTS (
         SELECT 1 FROM public.chogame_order_moderation_cases mc
         WHERE mc.order_id=p_order_id
           AND mc.defaulting_party='buyer'
           AND mc.status='resolved'
       )
     ) THEN
    RAISE EXCEPTION 'Đơn chưa đủ điều kiện quyết toán hoặc không còn chờ Admin.';
  END IF;

  IF v_e.gross_amount<>(v_e.commission_amount+v_e.seller_amount) THEN
    RAISE EXCEPTION 'Tổng tiền, phí sàn và tiền người đăng nhận không khớp.';
  END IF;

  SELECT * INTO v_payout FROM public.chogame_order_payouts
  WHERE order_id=p_order_id FOR UPDATE;

  IF NOT FOUND OR v_payout.status<>'pending' THEN
    RAISE EXCEPTION 'Khoản quyết toán không tồn tại hoặc đã được xử lý.';
  END IF;

  IF v_payout.seller_id<>v_e.seller_id
     OR v_payout.gross_amount<>v_e.gross_amount
     OR v_payout.commission_amount<>v_e.commission_amount
     OR v_payout.seller_amount<>v_e.seller_amount THEN
    RAISE EXCEPTION 'Số liệu quyết toán không khớp hồ sơ giữ tiền. Cần đối soát.';
  END IF;

  IF EXISTS(
    SELECT 1 FROM public.wallet_ledger
    WHERE idempotency_key IN (
      'buyer-release:'||p_order_id,
      'seller-escrow-credit:'||p_order_id
    )
  ) THEN
    RAISE EXCEPTION 'Đơn đã có bút toán quyết toán ví. Không thể cộng tiền lần hai.';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.product_id IS NULL THEN
    RAISE EXCEPTION 'Không tìm thấy đơn hàng hoặc sản phẩm.';
  END IF;

  INSERT INTO public.wallet_accounts(user_id)
  VALUES(v_e.buyer_id) ON CONFLICT(user_id) DO NOTHING;
  INSERT INTO public.wallet_accounts(user_id)
  VALUES(v_e.seller_id) ON CONFLICT(user_id) DO NOTHING;

  SELECT * INTO v_buyer_wallet FROM public.wallet_accounts
  WHERE user_id=v_e.buyer_id FOR UPDATE;
  SELECT * INTO v_seller_wallet FROM public.wallet_accounts
  WHERE user_id=v_e.seller_id FOR UPDATE;

  IF v_buyer_wallet.held_balance<v_e.gross_amount THEN
    RAISE EXCEPTION 'Số dư escrow đang giữ không đủ. Cần đối soát.';
  END IF;

  UPDATE public.wallet_accounts
  SET held_balance=held_balance-v_e.gross_amount,updated_at=now()
  WHERE user_id=v_e.buyer_id
  RETURNING * INTO v_buyer_wallet;

  UPDATE public.wallet_accounts
  SET available_balance=available_balance+v_e.seller_amount,updated_at=now()
  WHERE user_id=v_e.seller_id
  RETURNING * INTO v_seller_wallet;

  INSERT INTO public.wallet_ledger(
    user_id,entry_type,direction,amount,available_after,held_after,
    withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
  ) VALUES
  (
    v_e.buyer_id,'escrow_release','release',v_e.gross_amount,
    v_buyer_wallet.available_balance,v_buyer_wallet.held_balance,
    v_buyer_wallet.withdrawal_pending_balance,'order',p_order_id,
    'buyer-release:'||p_order_id,
    'Giải phóng tiền đơn hàng khỏi số dư đang giữ sau khi Admin quyết toán'
  ),
  (
    v_e.seller_id,'escrow_release','credit',v_e.seller_amount,
    v_seller_wallet.available_balance,v_seller_wallet.held_balance,
    v_seller_wallet.withdrawal_pending_balance,'order',p_order_id,
    'seller-escrow-credit:'||p_order_id,
    'Nhận tiền bán hàng vào ví CHỢGAME sau khi khấu trừ phí sàn 5%'
  );

  INSERT INTO public.platform_fee_ledger(
    order_id,gross_amount,commission_percent,fee_amount,seller_amount
  ) VALUES(
    p_order_id,v_e.gross_amount,v_e.commission_percent,
    v_e.commission_amount,v_e.seller_amount
  ) ON CONFLICT(order_id) DO NOTHING;

  INSERT INTO public.chogame_completed_products_archive(
    order_id,order_code,product_id,product_code,game_name,description,price,
    image_urls,product_created_at,
    buyer_id,buyer_name,buyer_email,buyer_phone,
    seller_id,seller_name,seller_email,seller_phone,seller_zalo_phone,
    order_amount,transfer_content,
    gross_amount,commission_percent,commission_amount,seller_amount,
    completed_at,completed_by
  )
  SELECT
    o.id,o.order_code,p.id,p.product_code,p.game_name,p.description,p.price,
    COALESCE(p.image_urls,'{}'::text[]),p.created_at,
    o.buyer_id,bp.full_name,bu.email::text,bp.phone,
    o.seller_id,sp.full_name,su.email::text,sp.phone,sp.zalo_phone,
    o.amount,o.transfer_content,
    v_e.gross_amount,v_e.commission_percent,v_e.commission_amount,v_e.seller_amount,
    now(),auth.uid()
  FROM public.orders o
  JOIN public.products p ON p.id=o.product_id
  LEFT JOIN public.profiles bp ON bp.id=o.buyer_id
  LEFT JOIN auth.users bu ON bu.id=o.buyer_id
  LEFT JOIN public.profiles sp ON sp.id=o.seller_id
  LEFT JOIN auth.users su ON su.id=o.seller_id
  WHERE o.id=p_order_id
  ON CONFLICT(order_id) DO NOTHING;

  IF NOT EXISTS(
    SELECT 1 FROM public.chogame_completed_products_archive WHERE order_id=p_order_id
  ) THEN
    RAISE EXCEPTION 'Không thể lưu hồ sơ sản phẩm đã hoàn tất.';
  END IF;

  UPDATE public.products SET status='completed'
  WHERE id=v_order.product_id AND status='sold';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không thể chuyển tin đăng sang trạng thái đã hoàn tất.';
  END IF;

  UPDATE public.chogame_order_payouts
  SET status='paid',proof_path=NULL,settlement_method='internal_wallet',
      confirmed_by=auth.uid(),confirmed_at=now(),settled_at=now(),updated_at=now()
  WHERE order_id=p_order_id AND status='pending';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Khoản quyết toán vừa được xử lý bởi thao tác khác.';
  END IF;

  UPDATE public.order_escrows
  SET status='released',released_at=now(),released_by=auth.uid()
  WHERE order_id=p_order_id AND status='awaiting_admin_release';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Trạng thái escrow đã thay đổi. Không thể quyết toán.';
  END IF;

  UPDATE public.orders SET status='completed' WHERE id=p_order_id;

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  ) VALUES(
    v_e.seller_id,'user','CHỢGAME ĐÃ CỘNG TIỀN ĐƠN HÀNG VÀO VÍ',
    'Ví CHỢGAME của bạn đã được cộng '||
    to_char(v_e.seller_amount,'FM999G999G999G990')||
    'đ sau khi khấu trừ phí sàn '||
    to_char(v_e.commission_amount,'FM999G999G999G990')||
    'đ. Mã đơn: '||coalesce(v_order.order_code,p_order_id::text),
    'order_seller_wallet_credited',p_order_id
  );
END;
$function$


REVOKE EXECUTE ON FUNCTION public.chogame_admin_release_escrow(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_release_escrow(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.chogame_admin_release_escrow(uuid,text) FROM PUBLIC,anon,authenticated;

REVOKE EXECUTE ON FUNCTION public.chogame_admin_confirm_order_refund(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_confirm_order_refund(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.chogame_admin_confirm_order_refund(uuid,text) FROM PUBLIC,anon,authenticated;

REVOKE EXECUTE ON FUNCTION public.chogame_admin_adjudicate_order(uuid,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_adjudicate_order(uuid,text,text,text) TO authenticated;

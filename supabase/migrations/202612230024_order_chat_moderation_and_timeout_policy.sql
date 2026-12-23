BEGIN;

-- 1) Order policy: a 24-hour handover window and a 4% non-completion fee.
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS handover_deadline_at timestamptz,
  ADD COLUMN IF NOT EXISTS timeout_flagged_at timestamptz;

UPDATE public.orders
SET handover_deadline_at = COALESCE(paid_confirmed_at, created_at, now()) + interval '24 hours'
WHERE handover_deadline_at IS NULL;

ALTER TABLE public.orders
  ALTER COLUMN handover_deadline_at SET DEFAULT (now() + interval '24 hours'),
  ALTER COLUMN handover_deadline_at SET NOT NULL;

ALTER TABLE public.order_escrows
  ADD COLUMN IF NOT EXISTS timeout_resolved_at timestamptz;

-- 2) A private, auditable penalty ledger. Uncollected amounts remain due.
CREATE TABLE IF NOT EXISTS public.chogame_account_penalties (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  penalty_type text NOT NULL CHECK (penalty_type IN ('timeout_failure','order_violation')),
  penalty_percent numeric(5,2) NOT NULL CHECK (penalty_percent > 0 AND penalty_percent <= 100),
  base_amount bigint NOT NULL CHECK (base_amount > 0),
  penalty_amount bigint NOT NULL CHECK (penalty_amount > 0),
  collected_amount bigint NOT NULL DEFAULT 0 CHECK (collected_amount >= 0),
  outstanding_amount bigint NOT NULL CHECK (outstanding_amount >= 0),
  reason text NOT NULL,
  status text NOT NULL DEFAULT 'due' CHECK (status IN ('due','partially_paid','paid')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(order_id, user_id, penalty_type),
  CHECK (collected_amount + outstanding_amount = penalty_amount)
);

ALTER TABLE public.wallet_ledger
  DROP CONSTRAINT IF EXISTS wallet_ledger_entry_type_check;
ALTER TABLE public.wallet_ledger
  ADD CONSTRAINT wallet_ledger_entry_type_check
  CHECK (entry_type = ANY (ARRAY[
    'deposit_credit','withdrawal_hold','withdrawal_paid','withdrawal_refund',
    'purchase_hold','escrow_release','escrow_refund',
    'timeout_penalty','violation_penalty'
  ]::text[]));

-- 3) Private order chat. Only the buyer, seller and Admin can read it.
CREATE TABLE IF NOT EXISTS public.chogame_order_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  sender_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  body text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 1000),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS chogame_order_messages_order_created_idx
  ON public.chogame_order_messages(order_id, created_at);

CREATE TABLE IF NOT EXISTS public.chogame_order_message_blocks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  sender_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  attempted_body text NOT NULL,
  block_reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS chogame_order_message_blocks_order_created_idx
  ON public.chogame_order_message_blocks(order_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.chogame_order_moderation_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE REFERENCES public.orders(id) ON DELETE RESTRICT,
  case_type text NOT NULL CHECK (case_type IN ('timeout','violation')),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','warned','resolved','terminated')),
  warning_text text,
  resolution_note text,
  defaulting_party text CHECK (defaulting_party IN ('buyer','seller')),
  penalty_percent numeric(5,2),
  penalty_amount bigint,
  refund_amount bigint,
  opened_at timestamptz NOT NULL DEFAULT now(),
  warned_at timestamptz,
  resolved_at timestamptz,
  terminated_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.chogame_order_moderation_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  event_type text NOT NULL,
  note text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS chogame_order_moderation_events_order_created_idx
  ON public.chogame_order_moderation_events(order_id, created_at DESC);

ALTER TABLE public.chogame_order_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chogame_order_message_blocks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chogame_order_moderation_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chogame_order_moderation_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chogame_account_penalties ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS chogame_order_messages_parties_admin_read ON public.chogame_order_messages;
CREATE POLICY chogame_order_messages_parties_admin_read
ON public.chogame_order_messages
FOR SELECT TO authenticated
USING (
  public.chogame_is_admin()
  OR EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.id = chogame_order_messages.order_id
      AND (o.buyer_id = (SELECT auth.uid()) OR o.seller_id = (SELECT auth.uid()))
  )
);

DROP POLICY IF EXISTS chogame_order_message_blocks_admin_read ON public.chogame_order_message_blocks;
CREATE POLICY chogame_order_message_blocks_admin_read
ON public.chogame_order_message_blocks
FOR SELECT TO authenticated
USING (public.chogame_is_admin());

DROP POLICY IF EXISTS chogame_order_moderation_cases_admin_read ON public.chogame_order_moderation_cases;
CREATE POLICY chogame_order_moderation_cases_admin_read
ON public.chogame_order_moderation_cases
FOR SELECT TO authenticated
USING (public.chogame_is_admin());

DROP POLICY IF EXISTS chogame_order_moderation_events_admin_read ON public.chogame_order_moderation_events;
CREATE POLICY chogame_order_moderation_events_admin_read
ON public.chogame_order_moderation_events
FOR SELECT TO authenticated
USING (public.chogame_is_admin());

DROP POLICY IF EXISTS chogame_account_penalties_owner_admin_read ON public.chogame_account_penalties;
CREATE POLICY chogame_account_penalties_owner_admin_read
ON public.chogame_account_penalties
FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()) OR public.chogame_is_admin());

REVOKE ALL ON public.chogame_order_messages FROM anon, authenticated;
GRANT SELECT ON public.chogame_order_messages TO authenticated;
REVOKE ALL ON public.chogame_order_message_blocks FROM anon, authenticated;
GRANT SELECT ON public.chogame_order_message_blocks TO authenticated;
REVOKE ALL ON public.chogame_order_moderation_cases FROM anon, authenticated;
GRANT SELECT ON public.chogame_order_moderation_cases TO authenticated;
REVOKE ALL ON public.chogame_order_moderation_events FROM anon, authenticated;
GRANT SELECT ON public.chogame_order_moderation_events TO authenticated;
REVOKE ALL ON public.chogame_account_penalties FROM anon, authenticated;
GRANT SELECT ON public.chogame_account_penalties TO authenticated;

-- 4) Remove contact snapshots from orders. Contact data remains in member profiles
-- for Admin-only support, but is no longer readable through a buyer/seller order row.
CREATE OR REPLACE FUNCTION public.chogame_fill_order_memo()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_game text;
  v_seller uuid;
  v_game_slug text;
  v_number text;
BEGIN
  SELECT pr.game_name, pr.seller_id
  INTO v_game, v_seller
  FROM public.products AS pr
  WHERE pr.id = NEW.product_id;

  IF v_game IS NOT NULL THEN
    v_number := lpad(nextval('public.chogame_order_memo_seq')::text, 6, '0');
    v_game_slug := regexp_replace(
      translate(
        upper(left(coalesce(v_game, 'GAME'), 24)),
        'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ',
        'AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD'
      ),
      '[^A-Z0-9]+','-','g'
    );
    v_game_slug := trim(both '-' from v_game_slug);
    IF v_game_slug = '' THEN v_game_slug := 'GAME'; END IF;

    NEW.order_code := 'MD' || v_number;
    NEW.transfer_content := 'MD' || v_number || '-' || v_game_slug || '-CHOGAME';
  END IF;

  RETURN NEW;
END;
$function$;

ALTER TABLE public.orders
  DROP COLUMN IF EXISTS seller_name,
  DROP COLUMN IF EXISTS seller_phone,
  DROP COLUMN IF EXISTS seller_zalo_phone,
  DROP COLUMN IF EXISTS seller_email,
  DROP COLUMN IF EXISTS buyer_name,
  DROP COLUMN IF EXISTS buyer_phone,
  DROP COLUMN IF EXISTS buyer_zalo_phone,
  DROP COLUMN IF EXISTS buyer_email;

-- 5) Server-side message filter. A blocked attempt is stored for Admin review,
-- but never delivered to the other party.
CREATE OR REPLACE FUNCTION public.chogame_send_order_message(
  p_order_id uuid,
  p_body text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_escrow public.order_escrows%rowtype;
  v_body text := trim(coalesce(p_body, ''));
  v_normalized text;
  v_reason text;
  v_message_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;
  IF length(v_body) < 1 OR length(v_body) > 1000 THEN
    RAISE EXCEPTION 'Tin nhắn phải có từ 1 đến 1.000 ký tự.';
  END IF;

  SELECT * INTO v_order
  FROM public.orders o
  WHERE o.id = p_order_id
    AND (o.buyer_id = v_uid OR o.seller_id = v_uid)
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bạn không thuộc đơn hàng này.';
  END IF;

  SELECT * INTO v_escrow
  FROM public.order_escrows e
  WHERE e.order_id = p_order_id;

  IF NOT FOUND OR v_escrow.status NOT IN ('held','awaiting_admin_release','disputed') THEN
    RAISE EXCEPTION 'Khung chat của đơn đã khóa vì giao dịch kết thúc.';
  END IF;

  v_normalized := regexp_replace(lower(v_body), '[^a-z0-9@]+', '', 'g');

  IF v_body ~* '[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}' THEN
    v_reason := 'Email hoặc địa chỉ thư điện tử';
  ELSIF v_body ~* '(https?://|www\.|zalo\.me|t\.me/|fb\.me/|discord\.gg/|bit\.ly/)' THEN
    v_reason := 'Đường dẫn hoặc liên kết ra ngoài sàn';
  ELSIF v_body ~* '(^|[^0-9])(\+?84|0)([ .()\-]*[0-9]){8,10}([^0-9]|$)' THEN
    v_reason := 'Số điện thoại';
  ELSIF v_normalized ~ '(zalo|telegram|facebook|messenger|discord|whatsapp|viber|skype|instagram|tiktok|gmail|outlook|email|sodienthoai|sdt|lienhe|goidien|ketban|chuyensang|raingoai)' THEN
    v_reason := 'Từ khóa trao đổi liên hệ hoặc chuyển giao dịch ra ngoài sàn';
  END IF;

  IF v_reason IS NOT NULL THEN
    INSERT INTO public.chogame_order_message_blocks(order_id, sender_id, attempted_body, block_reason)
    VALUES (p_order_id, v_uid, v_body, v_reason);

    INSERT INTO public.chogame_order_moderation_events(order_id, actor_id, event_type, note, metadata)
    VALUES (p_order_id, v_uid, 'message_blocked', v_reason,
      jsonb_build_object('attempted_length', length(v_body)));

    INSERT INTO public.chogame_notifications(
      recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      'admin', 'TIN NHẮN BỊ CHẶN · CẦN KIỂM TRA',
      'Đơn ' || coalesce(v_order.order_code, p_order_id::text) ||
      ' có tin nhắn bị bộ lọc CHỢGAME chặn: ' || v_reason ||
      '. Mở hồ sơ đơn hàng để xem nội dung và kiểm tra dấu hiệu vi phạm.',
      'order_chat_blocked_admin', p_order_id
    );

    RETURN jsonb_build_object(
      'sent', false,
      'blocked', true,
      'message', 'CHỢGAME đã chặn tin nhắn vì có dấu hiệu chứa thông tin liên hệ hoặc kéo giao dịch ra ngoài sàn. Hãy trao đổi trong khung chat này.'
    );
  END IF;

  INSERT INTO public.chogame_order_messages(order_id, sender_id, body)
  VALUES (p_order_id, v_uid, v_body)
  RETURNING id INTO v_message_id;

  RETURN jsonb_build_object('sent', true, 'message_id', v_message_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_send_order_message(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_send_order_message(uuid,text) TO authenticated;

-- 6) Helper: assess a member penalty, collect whatever is available and retain
-- any unpaid remainder as an auditable debt. The buyer's escrow refund is never
-- reduced to pay a seller's penalty.
CREATE OR REPLACE FUNCTION public.chogame_apply_account_penalty(
  p_user_id uuid,
  p_order_id uuid,
  p_penalty_type text,
  p_percent numeric,
  p_base_amount bigint,
  p_reason text
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_wallet public.wallet_accounts%rowtype;
  v_total bigint;
  v_collect bigint;
  v_outstanding bigint;
  v_entry_type text;
BEGIN
  IF p_penalty_type NOT IN ('timeout_failure','order_violation') THEN
    RAISE EXCEPTION 'Loại phí không hợp lệ.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.chogame_account_penalties
    WHERE user_id = p_user_id AND order_id = p_order_id AND penalty_type = p_penalty_type
  ) THEN
    RAISE EXCEPTION 'Khoản phạt cho đơn này đã được ghi nhận.';
  END IF;

  v_total := greatest(1, round(p_base_amount * p_percent / 100.0)::bigint);

  INSERT INTO public.wallet_accounts(user_id)
  VALUES (p_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_wallet
  FROM public.wallet_accounts
  WHERE user_id = p_user_id
  FOR UPDATE;

  v_collect := least(v_wallet.available_balance, v_total);
  v_outstanding := v_total - v_collect;

  IF v_collect > 0 THEN
    UPDATE public.wallet_accounts
    SET available_balance = available_balance - v_collect,
        updated_at = now()
    WHERE user_id = p_user_id
    RETURNING * INTO v_wallet;

    v_entry_type := CASE
      WHEN p_penalty_type = 'order_violation' THEN 'violation_penalty'
      ELSE 'timeout_penalty'
    END;

    INSERT INTO public.wallet_ledger(
      user_id, entry_type, direction, amount, available_after, held_after,
      withdrawal_pending_after, reference_type, reference_id, idempotency_key, description
    )
    VALUES(
      p_user_id, v_entry_type, 'debit', v_collect,
      v_wallet.available_balance, v_wallet.held_balance,
      v_wallet.withdrawal_pending_balance, 'order', p_order_id,
      'penalty:' || p_penalty_type || ':' || p_order_id,
      left(coalesce(p_reason, 'Phí xử lý đơn hàng'), 500)
    );
  END IF;

  INSERT INTO public.chogame_account_penalties(
    user_id, order_id, penalty_type, penalty_percent, base_amount,
    penalty_amount, collected_amount, outstanding_amount, reason, status
  )
  VALUES(
    p_user_id, p_order_id, p_penalty_type, p_percent, p_base_amount,
    v_total, v_collect, v_outstanding,
    left(coalesce(p_reason, 'Phí xử lý đơn hàng'), 1000),
    CASE WHEN v_outstanding = 0 THEN 'paid'
         WHEN v_collect > 0 THEN 'partially_paid'
         ELSE 'due' END
  );

  RETURN v_total;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_apply_account_penalty(uuid,uuid,text,numeric,bigint,text) FROM PUBLIC, anon, authenticated;

-- Allow a member to pay outstanding penalties from their own available wallet.
CREATE OR REPLACE FUNCTION public.chogame_pay_account_penalties()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_wallet public.wallet_accounts%rowtype;
  v_penalty public.chogame_account_penalties%rowtype;
  v_take bigint;
  v_paid bigint := 0;
  v_entry_type text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;

  SELECT * INTO v_wallet
  FROM public.wallet_accounts
  WHERE user_id = v_uid
  FOR UPDATE;

  IF NOT FOUND OR v_wallet.available_balance <= 0 THEN
    RETURN 0;
  END IF;

  FOR v_penalty IN
    SELECT * FROM public.chogame_account_penalties
    WHERE user_id = v_uid AND outstanding_amount > 0
    ORDER BY created_at, id
    FOR UPDATE
  LOOP
    EXIT WHEN v_wallet.available_balance <= 0;
    v_take := least(v_wallet.available_balance, v_penalty.outstanding_amount);

    UPDATE public.wallet_accounts
    SET available_balance = available_balance - v_take,
        updated_at = now()
    WHERE user_id = v_uid
    RETURNING * INTO v_wallet;

    v_entry_type := CASE
      WHEN v_penalty.penalty_type = 'order_violation' THEN 'violation_penalty'
      ELSE 'timeout_penalty'
    END;

    INSERT INTO public.wallet_ledger(
      user_id, entry_type, direction, amount, available_after, held_after,
      withdrawal_pending_after, reference_type, reference_id, idempotency_key, description
    )
    VALUES(
      v_uid, v_entry_type, 'debit', v_take,
      v_wallet.available_balance, v_wallet.held_balance,
      v_wallet.withdrawal_pending_balance, 'order', v_penalty.order_id,
      'penalty-payment:' || v_penalty.id || ':' || (v_penalty.collected_amount + v_take),
      'Thanh toán khoản phạt: ' || v_penalty.reason
    );

    UPDATE public.chogame_account_penalties
    SET collected_amount = collected_amount + v_take,
        outstanding_amount = outstanding_amount - v_take,
        status = CASE WHEN outstanding_amount - v_take = 0 THEN 'paid' ELSE 'partially_paid' END,
        updated_at = now()
    WHERE id = v_penalty.id;

    v_paid := v_paid + v_take;
  END LOOP;

  RETURN v_paid;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_pay_account_penalties() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_pay_account_penalties() TO authenticated;

-- Prevent accounts with unpaid penalties from creating new listings.
CREATE OR REPLACE FUNCTION public.chogame_check_penalties_before_listing()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.chogame_account_penalties p
    WHERE p.user_id = NEW.seller_id AND p.outstanding_amount > 0
  ) THEN
    RAISE EXCEPTION 'Tài khoản còn khoản phí CHỢGAME chưa thanh toán. Vui lòng vào Ví để xử lý trước khi đăng bán.';
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS chogame_check_penalties_before_listing ON public.products;
CREATE TRIGGER chogame_check_penalties_before_listing
BEFORE INSERT ON public.products
FOR EACH ROW EXECUTE FUNCTION public.chogame_check_penalties_before_listing();

-- Enforce outstanding penalties before any new purchase.
CREATE OR REPLACE FUNCTION public.chogame_purchase_product(
  p_product_id uuid,
  p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_product public.products%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_order_id uuid;
  v_existing uuid;
  v_price bigint;
  v_fee bigint;
  v_seller_amount bigint;
  v_code text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  IF nullif(trim(p_idempotency_key),'') IS NULL THEN RAISE EXCEPTION 'Thiếu mã chống tạo đơn trùng.'; END IF;

  IF EXISTS (
    SELECT 1 FROM public.chogame_account_penalties
    WHERE user_id = v_uid AND outstanding_amount > 0
  ) THEN
    RAISE EXCEPTION 'Tài khoản còn phí giao dịch CHỢGAME chưa thanh toán. Vào Ví để nộp phí trước khi tiếp tục.';
  END IF;

  SELECT reference_id INTO v_existing
  FROM public.wallet_ledger
  WHERE user_id = v_uid
    AND idempotency_key = trim(p_idempotency_key)
    AND entry_type = 'purchase_hold';
  IF v_existing IS NOT NULL THEN RETURN v_existing; END IF;

  SELECT * INTO v_settings
  FROM public.chogame_platform_settings
  WHERE id = 1;

  IF NOT coalesce(v_settings.wallet_enabled, false) THEN
    RAISE EXCEPTION 'Thanh toán bằng ví chưa được bật. CHỢGAME cần kết nối và kiểm thử đối tác thanh toán trước.';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id = p_product_id AND status = 'approved'
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sản phẩm không còn được bán hoặc chưa được duyệt.'; END IF;
  IF v_product.seller_id = v_uid THEN RAISE EXCEPTION 'Không thể tự mua sản phẩm của mình.'; END IF;

  v_price := round(v_product.price)::bigint;
  IF v_price <= 0 OR v_product.price <> v_price THEN RAISE EXCEPTION 'Giá sản phẩm không hợp lệ.'; END IF;

  INSERT INTO public.wallet_accounts(user_id)
  VALUES (v_uid)
  ON CONFLICT(user_id) DO NOTHING;

  SELECT * INTO v_wallet
  FROM public.wallet_accounts
  WHERE user_id = v_uid
  FOR UPDATE;

  IF v_wallet.available_balance < v_price THEN
    RAISE EXCEPTION 'Số dư không đủ. Cần đủ % để thanh toán toàn bộ giá niêm yết.', v_price;
  END IF;

  UPDATE public.products
  SET status = 'sold'
  WHERE id = p_product_id AND status = 'approved';
  IF NOT FOUND THEN RAISE EXCEPTION 'Sản phẩm vừa được người khác mua.'; END IF;

  UPDATE public.wallet_accounts
  SET available_balance = available_balance - v_price,
      held_balance = held_balance + v_price,
      updated_at = now()
  WHERE user_id = v_uid
  RETURNING * INTO v_wallet;

  v_code := 'CG-MDH-' || to_char(clock_timestamp(),'YYMMDDHH24MISS') ||
    upper(substr(replace(gen_random_uuid()::text,'-',''),1,4));

  INSERT INTO public.orders(
    order_code, product_id, buyer_id, seller_id, amount,
    transfer_content, status, paid_confirmed_at, handover_deadline_at
  )
  VALUES(
    v_code, v_product.id, v_uid, v_product.seller_id, v_price,
    replace(v_code,'-',''), 'paid_confirmed', now(), now() + interval '24 hours'
  )
  RETURNING id INTO v_order_id;

  v_fee := round(v_price * coalesce(v_settings.commission_percent,5.00) / 100.0)::bigint;
  v_seller_amount := v_price - v_fee;

  INSERT INTO public.order_escrows(
    order_id, buyer_id, seller_id, gross_amount, commission_percent,
    commission_amount, seller_amount, status
  )
  VALUES(
    v_order_id, v_uid, v_product.seller_id, v_price,
    v_settings.commission_percent, v_fee, v_seller_amount, 'held'
  );

  INSERT INTO public.wallet_ledger(
    user_id, entry_type, direction, amount, available_after, held_after,
    withdrawal_pending_after, reference_type, reference_id, idempotency_key, description
  )
  VALUES(
    v_uid, 'purchase_hold', 'hold', v_price,
    v_wallet.available_balance, v_wallet.held_balance,
    v_wallet.withdrawal_pending_balance, 'order', v_order_id,
    trim(p_idempotency_key),
    'Thanh toán đủ giá niêm yết; tiền đang được CHỢGAME giữ cho đơn hàng'
  );

  RETURN v_order_id;
END;
$function$;

-- 7) New-order alerts instruct both parties to use the on-platform order chat.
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
      'Đơn ' || coalesce(NEW.order_code, 'mới') ||
      ' vừa được thanh toán. Mở mục Đơn hàng để xem hội thoại và theo dõi giao dịch.',
      'order_new_admin', NEW.id
    );

    INSERT INTO public.chogame_notifications(
      recipient_user_id, recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      NEW.seller_id, 'user', 'ĐÃ NHẬN THANH TOÁN · VÀO CHAT BÀN GIAO',
      'Sản phẩm "' || coalesce(v_game, 'tài khoản game') ||
      '" đã có người mua thanh toán ' || to_char(NEW.amount, 'FM999G999G999G990') ||
      'đ. Mã đơn: ' || coalesce(NEW.order_code, '') ||
      '. Vui lòng vào Tài khoản → Đơn hàng → Chat của đơn để bàn giao. Hạn xác nhận là 24 giờ kể từ lúc thanh toán. Không gửi số điện thoại, Zalo, email hoặc liên kết ngoài sàn.',
      'order_new', NEW.id
    );

    INSERT INTO public.chogame_notifications(
      recipient_user_id, recipient_role, title, body, notification_type, reference_id
    )
    VALUES(
      NEW.buyer_id, 'user', 'THANH TOÁN THÀNH CÔNG · MỞ CHAT ĐƠN HÀNG',
      'Bạn đã thanh toán đơn ' || coalesce(NEW.order_code, '') ||
      '. Tiền đang được CHỢGAME giữ. Vào Tài khoản → Đơn hàng → Chat của đơn để trao đổi với người bán. Hạn xác nhận là 24 giờ. Thông tin liên hệ cá nhân được ẩn; Admin có thể kiểm tra nội dung hội thoại.',
      'order_paid_buyer', NEW.id
    );

  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    SELECT e.status INTO v_escrow_status
    FROM public.order_escrows AS e
    WHERE e.order_id = NEW.id;

    IF (NEW.status = 'completed' AND v_escrow_status = 'released')
       OR (NEW.status = 'cancelled' AND v_escrow_status = 'refunded') THEN
      RETURN NEW;
    END IF;

    INSERT INTO public.chogame_notifications(
      recipient_user_id, recipient_role, title, body, notification_type, reference_id
    )
    VALUES
      (NEW.buyer_id, 'user', 'Đơn hàng cập nhật',
       'Đơn ' || coalesce(NEW.order_code, 'hàng') || ' vừa được cập nhật. Trạng thái: ' || NEW.status || '.',
       'order_update', NEW.id),
      (NEW.seller_id, 'user', 'Đơn hàng cập nhật',
       'Đơn ' || coalesce(NEW.order_code, 'hàng') || ' vừa được cập nhật. Trạng thái: ' || NEW.status || '.',
       'order_update', NEW.id);
  END IF;
  RETURN NEW;
END;
$function$;

-- 8) Admin warning and violation termination.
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
    order_id, case_type, status, warning_text, opened_at, warned_at, updated_at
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

CREATE OR REPLACE FUNCTION public.chogame_admin_terminate_order_violation(
  p_order_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_e public.order_escrows%rowtype;
  v_order public.orders%rowtype;
  v_buyer public.wallet_accounts%rowtype;
  v_penalty bigint;
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  IF length(trim(coalesce(p_reason,''))) < 5 THEN RAISE EXCEPTION 'Lý do vi phạm phải có ít nhất 5 ký tự.'; END IF;

  SELECT * INTO v_e
  FROM public.order_escrows
  WHERE order_id=p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_e.status NOT IN ('held','awaiting_admin_release','disputed') THEN
    RAISE EXCEPTION 'Đơn không còn ở trạng thái có thể kết thúc do vi phạm.';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Không tìm thấy đơn hàng.'; END IF;

  INSERT INTO public.wallet_accounts(user_id)
  VALUES(v_e.buyer_id)
  ON CONFLICT(user_id) DO NOTHING;

  UPDATE public.wallet_accounts
  SET held_balance=held_balance-v_e.gross_amount,
      available_balance=available_balance+v_e.gross_amount,
      updated_at=now()
  WHERE user_id=v_e.buyer_id
    AND held_balance>=v_e.gross_amount
  RETURNING * INTO v_buyer;

  IF NOT FOUND THEN RAISE EXCEPTION 'Số tiền đang giữ không khớp. Cần đối soát trước khi xử lý.'; END IF;

  INSERT INTO public.wallet_ledger(
    user_id,entry_type,direction,amount,available_after,held_after,
    withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
  )
  VALUES(
    v_e.buyer_id,'escrow_refund','credit',v_e.gross_amount,
    v_buyer.available_balance,v_buyer.held_balance,
    v_buyer.withdrawal_pending_balance,'order',p_order_id,
    'refund:'||p_order_id,
    'Hoàn đủ tiền do đơn bị Admin kết thúc vì vi phạm: '||left(trim(p_reason),500)
  );

  v_penalty := public.chogame_apply_account_penalty(
    v_e.seller_id,p_order_id,'order_violation',5.00,
    v_e.gross_amount,'Phạt 5% do vi phạm đơn '||coalesce(v_order.order_code,p_order_id::text)||': '||left(trim(p_reason),700)
  );

  UPDATE public.order_escrows
  SET status='refunded',refunded_at=now(),refunded_by=auth.uid(),admin_note=left(trim(p_reason),1000)
  WHERE order_id=p_order_id;

  UPDATE public.orders
  SET status='cancelled'
  WHERE id=p_order_id;

  UPDATE public.products
  SET status='removed',
      deleted_at=now(),
      deletion_reason=left(trim(p_reason),1000),
      deleted_by=auth.uid(),
      rejection_reason=left(trim(p_reason),1000)
  WHERE id=v_order.product_id AND status='sold';

  IF NOT FOUND THEN RAISE EXCEPTION 'Không thể gỡ sản phẩm khỏi sàn; cần kiểm tra trạng thái tin đăng.'; END IF;

  INSERT INTO public.chogame_order_moderation_cases(
    order_id,case_type,status,warning_text,resolution_note,penalty_percent,
    penalty_amount,refund_amount,opened_at,terminated_at,resolved_at,updated_at
  )
  VALUES(
    p_order_id,'violation','terminated',NULL,left(trim(p_reason),1000),
    5.00,v_penalty,v_e.gross_amount,now(),now(),now(),now()
  )
  ON CONFLICT(order_id) DO UPDATE
  SET case_type='violation',status='terminated',
      resolution_note=left(trim(p_reason),1000),
      penalty_percent=5.00,penalty_amount=v_penalty,
      refund_amount=v_e.gross_amount,terminated_at=now(),
      resolved_at=now(),updated_at=now();

  INSERT INTO public.chogame_order_moderation_events(order_id,actor_id,event_type,note,metadata)
  VALUES(
    p_order_id,auth.uid(),'order_terminated_for_violation',left(trim(p_reason),1000),
    jsonb_build_object('penalty_percent',5,'penalty_amount',v_penalty,'buyer_refund',v_e.gross_amount)
  );

  INSERT INTO public.chogame_notifications(
    recipient_user_id,recipient_role,title,body,notification_type,reference_id
  )
  VALUES
    (v_e.buyer_id,'user','ĐƠN ĐÃ KẾT THÚC · ĐÃ HOÀN ĐỦ TIỀN',
     'Admin đã kết thúc đơn '||v_order.order_code||' do vi phạm. Toàn bộ '||
     to_char(v_e.gross_amount,'FM999G999G999G990')||
     'đ đã được hoàn vào số dư ví CHỢGAME. Tin đăng đã bị gỡ khỏi sàn.',
     'order_violation_refund_buyer',p_order_id),
    (v_e.seller_id,'user','ĐƠN BỊ KẾT THÚC · GHI NHẬN PHẠT 5%',
     'Admin đã kết thúc đơn '||v_order.order_code||' do vi phạm: '||
     left(trim(p_reason),700)||'. Tin đăng đã bị gỡ. Khoản phạt là '||
     to_char(v_penalty,'FM999G999G999G990')||
     'đ (5% giá trị đơn); hệ thống đã thu phần có thể thu và ghi nhận phần còn thiếu trong hồ sơ phí.',
     'order_violation_penalty_seller',p_order_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_terminate_order_violation(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_terminate_order_violation(uuid,text) TO authenticated;

-- 9) Automatic timeout detection: 24h after payment, unresolved orders become
-- disputed and are sent to Admin with the private chat transcript for review.
CREATE OR REPLACE FUNCTION public.chogame_flag_expired_handover_orders()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row record;
  v_count integer := 0;
BEGIN
  FOR v_row IN
    SELECT o.id,o.order_code,o.buyer_id,o.seller_id,o.handover_deadline_at
    FROM public.orders o
    JOIN public.order_escrows e ON e.order_id=o.id
    WHERE e.status='held'
      AND o.handover_deadline_at <= now()
      AND o.timeout_flagged_at IS NULL
    ORDER BY o.handover_deadline_at
    FOR UPDATE OF o,e SKIP LOCKED
  LOOP
    UPDATE public.order_escrows
    SET status='disputed',timeout_resolved_at=NULL
    WHERE order_id=v_row.id AND status='held';

    UPDATE public.orders
    SET status='disputed',timeout_flagged_at=now()
    WHERE id=v_row.id;

    INSERT INTO public.chogame_order_moderation_cases(order_id,case_type,status,opened_at,updated_at)
    VALUES(v_row.id,'timeout','open',now(),now())
    ON CONFLICT(order_id) DO UPDATE
    SET case_type=CASE WHEN public.chogame_order_moderation_cases.status='terminated'
                       THEN 'violation' ELSE 'timeout' END,
        status=CASE WHEN public.chogame_order_moderation_cases.status='terminated'
                    THEN 'terminated' ELSE 'open' END,
        updated_at=now();

    INSERT INTO public.chogame_order_moderation_events(order_id,actor_id,event_type,note,metadata)
    VALUES(
      v_row.id,NULL,'handover_timeout_flagged',
      'Quá 24 giờ chưa đủ xác nhận bàn giao. Chuyển Admin kiểm tra chat và xác định bên chịu trách nhiệm.',
      jsonb_build_object('deadline_at',v_row.handover_deadline_at)
    );

    INSERT INTO public.chogame_notifications(recipient_role,title,body,notification_type,reference_id)
    VALUES(
      'admin','ĐƠN QUÁ HẠN 24 GIỜ · CẦN KIỂM TRA CHAT',
      'Đơn '||coalesce(v_row.order_code,v_row.id::text)||
      ' đã quá hạn xác nhận. Vào Đơn hàng để xem toàn bộ chat, cảnh báo và quyết định bên chịu phí 4%.',
      'order_timeout_admin',v_row.id
    );

    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES
      (v_row.buyer_id,'user','ĐƠN ĐÃ QUÁ HẠN · CHỜ ADMIN KIỂM TRA',
       'Đơn '||coalesce(v_row.order_code,'')||
       ' đã quá 24 giờ. CHỢGAME tạm khóa xác nhận và chuyển Admin xem hội thoại. Phí không hoàn tất 4% chỉ áp dụng cho bên được xác định không thực hiện nghĩa vụ.',
       'order_timeout_party',v_row.id),
      (v_row.seller_id,'user','ĐƠN ĐÃ QUÁ HẠN · CHỜ ADMIN KIỂM TRA',
       'Đơn '||coalesce(v_row.order_code,'')||
       ' đã quá 24 giờ. CHỢGAME tạm khóa xác nhận và chuyển Admin xem hội thoại. Phí không hoàn tất 4% chỉ áp dụng cho bên được xác định không thực hiện nghĩa vụ.',
       'order_timeout_party',v_row.id);

    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_flag_expired_handover_orders() FROM PUBLIC, anon, authenticated;

-- Admin chooses the responsible side after reviewing chat.
-- Seller default: buyer gets a full refund; seller is charged 4%; listing is restored.
-- Buyer default: seller must have confirmed handover; held funds are released to seller
-- under the existing commission rules and buyer is charged 4%.
CREATE OR REPLACE FUNCTION public.chogame_admin_resolve_order_timeout(
  p_order_id uuid,
  p_defaulting_party text,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_e public.order_escrows%rowtype;
  v_order public.orders%rowtype;
  v_buyer public.wallet_accounts%rowtype;
  v_penalty bigint;
BEGIN
  IF NOT public.chogame_is_admin() THEN RAISE EXCEPTION 'Không có quyền quản trị.'; END IF;
  IF p_defaulting_party NOT IN ('buyer','seller') THEN RAISE EXCEPTION 'Chọn bên chịu trách nhiệm là buyer hoặc seller.'; END IF;
  IF length(trim(coalesce(p_note,''))) < 5 THEN RAISE EXCEPTION 'Cần ghi rõ căn cứ xác định bên chịu trách nhiệm.'; END IF;

  SELECT * INTO v_e FROM public.order_escrows WHERE order_id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_e.status NOT IN ('held','disputed') THEN
    RAISE EXCEPTION 'Đơn không ở trạng thái chờ xử lý quá hạn.';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.handover_deadline_at > now() THEN
    RAISE EXCEPTION 'Đơn chưa quá hạn 24 giờ.';
  END IF;

  IF p_defaulting_party='buyer' THEN
    IF NOT v_e.seller_confirmed OR v_e.buyer_confirmed THEN
      RAISE EXCEPTION 'Chỉ chọn người mua chịu phí khi người bán đã xác nhận bàn giao và người mua chưa xác nhận.';
    END IF;

    v_penalty := public.chogame_apply_account_penalty(
      v_e.buyer_id,p_order_id,'timeout_failure',4.00,
      v_e.gross_amount,'Phí giao dịch không hoàn tất 4% do người mua không xác nhận đơn '||
      coalesce(v_order.order_code,p_order_id::text)||': '||left(trim(p_note),700)
    );

    UPDATE public.order_escrows
    SET buyer_confirmed=true,status='awaiting_admin_release'
    WHERE order_id=p_order_id;

    PERFORM public.chogame_admin_release_escrow(p_order_id);

  ELSE
    IF v_e.seller_confirmed THEN
      RAISE EXCEPTION 'Người bán đã xác nhận bàn giao; không thể quy lỗi quá hạn cho người bán.';
    END IF;

    v_penalty := public.chogame_apply_account_penalty(
      v_e.seller_id,p_order_id,'timeout_failure',4.00,
      v_e.gross_amount,'Phí giao dịch không hoàn tất 4% do người bán không xác nhận bàn giao đơn '||
      coalesce(v_order.order_code,p_order_id::text)||': '||left(trim(p_note),700)
    );

    UPDATE public.wallet_accounts
    SET held_balance=held_balance-v_e.gross_amount,
        available_balance=available_balance+v_e.gross_amount,
        updated_at=now()
    WHERE user_id=v_e.buyer_id
      AND held_balance>=v_e.gross_amount
    RETURNING * INTO v_buyer;

    IF NOT FOUND THEN RAISE EXCEPTION 'Số tiền đang giữ không khớp; cần đối soát.'; END IF;

    INSERT INTO public.wallet_ledger(
      user_id,entry_type,direction,amount,available_after,held_after,
      withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
    )
    VALUES(
      v_e.buyer_id,'escrow_refund','credit',v_e.gross_amount,
      v_buyer.available_balance,v_buyer.held_balance,
      v_buyer.withdrawal_pending_balance,'order',p_order_id,
      'refund:'||p_order_id,
      'Hoàn đủ tiền do người bán quá hạn bàn giao: '||left(trim(p_note),500)
    );

    UPDATE public.order_escrows
    SET status='refunded',refunded_at=now(),refunded_by=auth.uid(),
        timeout_resolved_at=now(),admin_note=left(trim(p_note),1000)
    WHERE order_id=p_order_id;

    UPDATE public.orders SET status='cancelled' WHERE id=p_order_id;

    UPDATE public.products
    SET status='approved',rejection_reason=NULL,deleted_at=NULL,deletion_reason=NULL,deleted_by=NULL
    WHERE id=v_order.product_id AND status='sold';

    IF NOT FOUND THEN RAISE EXCEPTION 'Không thể khôi phục sản phẩm về gian hàng.'; END IF;
  END IF;

  UPDATE public.chogame_order_moderation_cases
  SET case_type='timeout',status='resolved',defaulting_party=p_defaulting_party,
      resolution_note=left(trim(p_note),1000),penalty_percent=4.00,
      penalty_amount=v_penalty,
      refund_amount=CASE WHEN p_defaulting_party='seller' THEN v_e.gross_amount ELSE 0 END,
      resolved_at=now(),updated_at=now()
  WHERE order_id=p_order_id;

  INSERT INTO public.chogame_order_moderation_events(order_id,actor_id,event_type,note,metadata)
  VALUES(
    p_order_id,auth.uid(),'timeout_resolved',left(trim(p_note),1000),
    jsonb_build_object('defaulting_party',p_defaulting_party,'penalty_percent',4,'penalty_amount',v_penalty)
  );

  IF p_defaulting_party='seller' THEN
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES
      (v_e.buyer_id,'user','ĐÃ HOÀN TIỀN · NGƯỜI BÁN QUÁ HẠN',
       'Admin xác định người bán không hoàn thành bàn giao trong thời hạn. Toàn bộ tiền đơn '||
       v_order.order_code||' đã được hoàn về ví của bạn.',
       'order_timeout_refund_buyer',p_order_id),
      (v_e.seller_id,'user','PHÍ GIAO DỊCH KHÔNG HOÀN TẤT 4%',
       'Admin xác định người bán không hoàn thành bàn giao đúng hạn. Khoản phí là '||
       to_char(v_penalty,'FM999G999G999G990')||'đ (4% giá trị đơn). Tin đăng đã được mở lại nếu đủ điều kiện.',
       'order_timeout_penalty_seller',p_order_id);
  ELSE
    INSERT INTO public.chogame_notifications(recipient_user_id,recipient_role,title,body,notification_type,reference_id)
    VALUES
      (v_e.buyer_id,'user','PHÍ GIAO DỊCH KHÔNG HOÀN TẤT 4%',
       'Admin xác định người mua không xác nhận sau khi người bán đã xác nhận bàn giao. Khoản phí là '||
       to_char(v_penalty,'FM999G999G999G990')||'đ (4%). Giao dịch được quyết toán theo quy trình.',
       'order_timeout_penalty_buyer',p_order_id),
      (v_e.seller_id,'user','ĐƠN ĐÃ ĐƯỢC QUYẾT TOÁN',
       'Admin xác định người mua không xác nhận đúng hạn. Tiền bán hàng đã được quyết toán vào ví theo tỷ lệ phí sàn.',
       'order_timeout_release_seller',p_order_id);
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_resolve_order_timeout(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_resolve_order_timeout(uuid,text,text) TO authenticated;

-- 10) Cron: inspect expired orders every ten minutes.
DO $cron$
DECLARE
  v_job_id bigint;
BEGIN
  BEGIN
    EXECUTE 'CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog';
  EXCEPTION WHEN insufficient_privilege OR feature_not_supported THEN
    RAISE NOTICE 'pg_cron is not enabled; enable it under Supabase Integrations → Cron to activate automatic deadline processing.';
  END;

  IF to_regclass('cron.job') IS NOT NULL THEN
    FOR v_job_id IN SELECT jobid FROM cron.job WHERE jobname='chogame-order-timeouts'
    LOOP
      PERFORM cron.unschedule(v_job_id);
    END LOOP;

    PERFORM cron.schedule(
      'chogame-order-timeouts',
      '*/10 * * * *',
      'SELECT public.chogame_flag_expired_handover_orders();'
    );
  END IF;
END;
$cron$;

-- Realtime subscription is optional in UI; RLS still protects the full chat history.
DO $publication$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime') THEN
    BEGIN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.chogame_order_messages;
    EXCEPTION WHEN duplicate_object THEN
      NULL;
    END;
  END IF;
END;
$publication$;

COMMIT;
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS listing_type text NOT NULL DEFAULT 'fixed',
  ADD COLUMN IF NOT EXISTS auction_min_increment bigint,
  ADD COLUMN IF NOT EXISTS auction_countdown_minutes smallint;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.products'::regclass
      AND conname='products_listing_type_check'
  ) THEN
    ALTER TABLE public.products
      ADD CONSTRAINT products_listing_type_check
      CHECK (listing_type IN ('fixed','auction'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.products'::regclass
      AND conname='products_auction_fields_check'
  ) THEN
    ALTER TABLE public.products
      ADD CONSTRAINT products_auction_fields_check
      CHECK (
        (listing_type='fixed' AND auction_min_increment IS NULL AND auction_countdown_minutes IS NULL)
        OR
        (listing_type='auction' AND auction_min_increment IS NOT NULL
          AND auction_min_increment>0 AND auction_countdown_minutes IN (5,10,15,30))
      );
  END IF;
END $$;

ALTER TABLE public.wallet_ledger
  DROP CONSTRAINT IF EXISTS wallet_ledger_entry_type_check;
ALTER TABLE public.wallet_ledger
  ADD CONSTRAINT wallet_ledger_entry_type_check
  CHECK (entry_type = ANY (ARRAY[
    'deposit_credit','withdrawal_hold','withdrawal_paid','withdrawal_refund',
    'purchase_hold','escrow_release','escrow_refund','timeout_penalty',
    'violation_penalty','auction_bid_hold','auction_bid_release'
  ]));

CREATE TABLE IF NOT EXISTS public.chogame_auctions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL UNIQUE REFERENCES public.products(id) ON DELETE RESTRICT,
  starting_price bigint NOT NULL CHECK (starting_price>0),
  current_price bigint NOT NULL CHECK (current_price>0),
  min_increment bigint NOT NULL CHECK (min_increment>0),
  countdown_minutes smallint NOT NULL CHECK (countdown_minutes IN (5,10,15,30)),
  status text NOT NULL DEFAULT 'waiting_first_bid'
    CHECK (status IN ('waiting_first_bid','active','ended','cancelled')),
  highest_bidder_id uuid REFERENCES auth.users(id),
  bid_count integer NOT NULL DEFAULT 0 CHECK (bid_count>=0),
  started_at timestamptz,
  ends_at timestamptz,
  ended_at timestamptz,
  order_id uuid UNIQUE REFERENCES public.orders(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (status='waiting_first_bid' AND bid_count=0 AND highest_bidder_id IS NULL
      AND started_at IS NULL AND ends_at IS NULL AND order_id IS NULL)
    OR status<>'waiting_first_bid'
  ),
  CHECK (
    (status='active' AND bid_count>0 AND highest_bidder_id IS NOT NULL
      AND started_at IS NOT NULL AND ends_at IS NOT NULL AND order_id IS NULL)
    OR status<>'active'
  ),
  CHECK (
    (status='ended' AND bid_count>0 AND highest_bidder_id IS NOT NULL
      AND ended_at IS NOT NULL AND order_id IS NOT NULL)
    OR status<>'ended'
  )
);

CREATE INDEX IF NOT EXISTS chogame_auctions_status_ends_idx
  ON public.chogame_auctions(status,ends_at);

CREATE TABLE IF NOT EXISTS public.chogame_auction_bids (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bid_no bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
  auction_id uuid NOT NULL REFERENCES public.chogame_auctions(id) ON DELETE RESTRICT,
  bidder_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  amount bigint NOT NULL CHECK (amount>0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS chogame_auction_bids_history_idx
  ON public.chogame_auction_bids(auction_id,created_at DESC);

ALTER TABLE public.chogame_auctions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chogame_auction_bids ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chogame_auctions,public.chogame_auction_bids FROM anon,authenticated;

CREATE OR REPLACE FUNCTION public.chogame_seed_auction_for_product()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $$
BEGIN
  IF NEW.listing_type='auction' THEN
    IF NEW.auction_min_increment IS NULL OR NEW.auction_min_increment<=0
       OR NEW.auction_countdown_minutes NOT IN (5,10,15,30) THEN
      RAISE EXCEPTION 'Thông tin phiên đấu giá không hợp lệ.';
    END IF;
    INSERT INTO public.chogame_auctions(
      product_id,starting_price,current_price,min_increment,countdown_minutes
    )
    VALUES(
      NEW.id,round(NEW.price)::bigint,round(NEW.price)::bigint,
      NEW.auction_min_increment,NEW.auction_countdown_minutes
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS chogame_seed_auction_for_product ON public.products;
CREATE TRIGGER chogame_seed_auction_for_product
AFTER INSERT ON public.products
FOR EACH ROW EXECUTE FUNCTION public.chogame_seed_auction_for_product();

CREATE OR REPLACE FUNCTION public.chogame_guard_auction_product_sale()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public','pg_temp'
AS $$
BEGIN
  IF OLD.listing_type='auction' AND NEW.status IN ('sold','completed')
     AND NOT EXISTS (
       SELECT 1 FROM public.chogame_auctions a
       WHERE a.product_id=OLD.id AND a.status='ended' AND a.order_id IS NOT NULL
     ) THEN
    RAISE EXCEPTION 'Tin đấu giá chỉ được chuyển sang đã bán sau khi phiên đấu giá kết thúc hợp lệ.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS chogame_guard_auction_product_sale ON public.products;
CREATE TRIGGER chogame_guard_auction_product_sale
BEFORE UPDATE OF status ON public.products
FOR EACH ROW EXECUTE FUNCTION public.chogame_guard_auction_product_sale();

CREATE OR REPLACE FUNCTION public.chogame_guard_auction_listing_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public','pg_temp'
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT COALESCE(public.chogame_is_admin(),false)
     AND (
       NEW.listing_type IS DISTINCT FROM OLD.listing_type
       OR NEW.auction_min_increment IS DISTINCT FROM OLD.auction_min_increment
       OR NEW.auction_countdown_minutes IS DISTINCT FROM OLD.auction_countdown_minutes
     ) THEN
    RAISE EXCEPTION 'Không thể thay đổi hình thức và luật đấu giá sau khi gửi tin.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS chogame_guard_auction_listing_fields ON public.products;
CREATE TRIGGER chogame_guard_auction_listing_fields
BEFORE UPDATE OF listing_type,auction_min_increment,auction_countdown_minutes
ON public.products
FOR EACH ROW EXECUTE FUNCTION public.chogame_guard_auction_listing_fields();

CREATE OR REPLACE FUNCTION public.chogame_list_auction_summaries()
RETURNS TABLE(
  product_id uuid,
  starting_price bigint,
  current_price bigint,
  min_increment bigint,
  countdown_minutes smallint,
  auction_status text,
  started_at timestamptz,
  ends_at timestamptz,
  bid_count integer,
  leading_bidder boolean
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $$
  SELECT a.product_id,a.starting_price,a.current_price,a.min_increment,
         a.countdown_minutes,a.status,a.started_at,a.ends_at,a.bid_count,
         (auth.uid()=a.highest_bidder_id)
  FROM public.chogame_auctions a
  JOIN public.products p ON p.id=a.product_id
  WHERE p.status='approved' AND p.listing_type='auction'
    AND a.status IN ('waiting_first_bid','active');
$$;

CREATE OR REPLACE FUNCTION public.chogame_get_auction_bid_history(p_product_id uuid)
RETURNS TABLE(amount bigint,created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $$
  SELECT b.amount,b.created_at
  FROM public.chogame_auction_bids b
  JOIN public.chogame_auctions a ON a.id=b.auction_id
  JOIN public.products p ON p.id=a.product_id
  WHERE a.product_id=p_product_id AND p.status='approved'
  ORDER BY b.created_at DESC,b.bid_no DESC
  LIMIT 15;
$$;

CREATE OR REPLACE FUNCTION public.chogame_place_auction_bid(p_product_id uuid,p_amount bigint)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $$
DECLARE
  v_uid uuid:=auth.uid();
  v_auction public.chogame_auctions%rowtype;
  v_product public.products%rowtype;
  v_new_wallet public.wallet_accounts%rowtype;
  v_old_wallet public.wallet_accounts%rowtype;
  v_previous_bidder uuid;
  v_bid_id uuid;
  v_minimum bigint;
  v_now timestamptz:=clock_timestamp();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập để đấu giá.'; END IF;
  IF p_amount IS NULL OR p_amount<=0 THEN RAISE EXCEPTION 'Mức đấu giá phải là số nguyên dương.'; END IF;

  SELECT * INTO v_auction FROM public.chogame_auctions
  WHERE product_id=p_product_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Không tìm thấy phiên đấu giá.'; END IF;

  SELECT * INTO v_product FROM public.products
  WHERE id=p_product_id FOR UPDATE;
  IF NOT FOUND OR v_product.status<>'approved' OR v_product.listing_type<>'auction' THEN
    RAISE EXCEPTION 'Tin đấu giá không còn mở hoặc chưa được Admin duyệt.';
  END IF;
  IF v_product.seller_id=v_uid THEN RAISE EXCEPTION 'Không thể tự đấu giá sản phẩm của mình.'; END IF;
  IF v_auction.status NOT IN ('waiting_first_bid','active') THEN
    RAISE EXCEPTION 'Phiên đấu giá đã kết thúc hoặc bị hủy.';
  END IF;
  IF v_auction.status='active' AND v_auction.ends_at<=v_now THEN
    RAISE EXCEPTION 'Đã hết giờ đấu giá. Hệ thống đang chốt người thắng; bạn không thể đặt giá muộn.';
  END IF;

  IF EXISTS (SELECT 1 FROM public.chogame_account_penalties
             WHERE user_id=v_uid AND outstanding_amount>0) THEN
    RAISE EXCEPTION 'Tài khoản còn khoản phí CHỢGAME chưa thanh toán. Vui lòng xử lý trước khi đấu giá.';
  END IF;

  IF v_auction.bid_count=0 THEN
    v_minimum:=v_auction.starting_price;
  ELSE
    v_minimum:=v_auction.current_price+v_auction.min_increment;
  END IF;
  IF p_amount<v_minimum THEN
    RAISE EXCEPTION 'Giá đấu tối thiểu tiếp theo là % VNĐ.',v_minimum;
  END IF;

  v_previous_bidder:=v_auction.highest_bidder_id;
  INSERT INTO public.wallet_accounts(user_id) VALUES(v_uid) ON CONFLICT(user_id) DO NOTHING;
  IF v_previous_bidder IS NOT NULL THEN
    INSERT INTO public.wallet_accounts(user_id) VALUES(v_previous_bidder) ON CONFLICT(user_id) DO NOTHING;
  END IF;

  PERFORM user_id FROM public.wallet_accounts
  WHERE user_id=v_uid OR user_id=v_previous_bidder
  ORDER BY user_id FOR UPDATE;

  IF v_previous_bidder IS NOT NULL THEN
    UPDATE public.wallet_accounts
    SET available_balance=available_balance+v_auction.current_price,
        held_balance=held_balance-v_auction.current_price,updated_at=now()
    WHERE user_id=v_previous_bidder AND held_balance>=v_auction.current_price
    RETURNING * INTO v_old_wallet;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Không khớp số tiền đang giữ của người dẫn đầu. Vui lòng liên hệ Admin.';
    END IF;
  END IF;

  SELECT * INTO v_new_wallet FROM public.wallet_accounts WHERE user_id=v_uid;
  IF v_new_wallet.available_balance<p_amount THEN
    RAISE EXCEPTION 'Số dư khả dụng không đủ để giữ mức đấu giá %. Vui lòng nạp thêm vào ví.',p_amount;
  END IF;

  IF v_previous_bidder IS NOT NULL THEN
    INSERT INTO public.wallet_ledger(
      user_id,entry_type,direction,amount,available_after,held_after,
      withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
    )
    VALUES(
      v_previous_bidder,'auction_bid_release','release',v_auction.current_price,
      v_old_wallet.available_balance,v_old_wallet.held_balance,v_old_wallet.withdrawal_pending_balance,
      'auction',v_auction.id,'auction-release:'||v_auction.id||':'||gen_random_uuid()::text,
      'Hoàn lại khoản giữ giá đấu do có người trả giá cao hơn'
    );
  END IF;

  INSERT INTO public.chogame_auction_bids(auction_id,bidder_id,amount)
  VALUES(v_auction.id,v_uid,p_amount) RETURNING id INTO v_bid_id;

  UPDATE public.wallet_accounts
  SET available_balance=available_balance-p_amount,
      held_balance=held_balance+p_amount,updated_at=now()
  WHERE user_id=v_uid AND available_balance>=p_amount
  RETURNING * INTO v_new_wallet;
  IF NOT FOUND THEN RAISE EXCEPTION 'Số dư khả dụng vừa thay đổi. Vui lòng thử đặt giá lại.'; END IF;

  INSERT INTO public.wallet_ledger(
    user_id,entry_type,direction,amount,available_after,held_after,
    withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
  )
  VALUES(
    v_uid,'auction_bid_hold','hold',p_amount,v_new_wallet.available_balance,
    v_new_wallet.held_balance,v_new_wallet.withdrawal_pending_balance,
    'auction',v_auction.id,'auction-hold:'||v_bid_id::text,
    'Tạm giữ số dư cho lượt đấu giá CHỢGAME đang dẫn đầu'
  );

  UPDATE public.chogame_auctions
  SET current_price=p_amount,highest_bidder_id=v_uid,bid_count=bid_count+1,
      status='active',started_at=COALESCE(started_at,v_now),
      ends_at=v_now+make_interval(mins=>countdown_minutes),updated_at=now()
  WHERE id=v_auction.id;

  RETURN jsonb_build_object(
    'product_id',p_product_id,'current_price',p_amount,'bid_count',v_auction.bid_count+1,
    'ends_at',v_now+make_interval(mins=>v_auction.countdown_minutes),
    'countdown_minutes',v_auction.countdown_minutes,'leading_bidder',true
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.chogame_finalize_expired_auctions()
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $$
DECLARE
  v_auction public.chogame_auctions%rowtype;
  v_product public.products%rowtype;
  v_wallet public.wallet_accounts%rowtype;
  v_settings public.chogame_platform_settings%rowtype;
  v_order_id uuid;
  v_fee bigint;
  v_seller_amount bigint;
  v_processed integer:=0;
BEGIN
  SELECT * INTO v_settings FROM public.chogame_platform_settings WHERE id=1;

  FOR v_auction IN
    SELECT a.* FROM public.chogame_auctions a
    JOIN public.products p ON p.id=a.product_id
    WHERE (a.status='active' AND a.ends_at<=clock_timestamp())
       OR (a.status IN ('waiting_first_bid','active') AND p.status<>'approved')
    ORDER BY COALESCE(a.ends_at,a.created_at)
    FOR UPDATE OF a SKIP LOCKED
  LOOP
    SELECT * INTO v_product FROM public.products WHERE id=v_auction.product_id FOR UPDATE;

    IF NOT FOUND OR v_product.status<>'approved' THEN
      IF v_auction.highest_bidder_id IS NOT NULL AND v_auction.bid_count>0 THEN
        UPDATE public.wallet_accounts
        SET available_balance=available_balance+v_auction.current_price,
            held_balance=held_balance-v_auction.current_price,updated_at=now()
        WHERE user_id=v_auction.highest_bidder_id
          AND held_balance>=v_auction.current_price
        RETURNING * INTO v_wallet;
        IF NOT FOUND THEN RAISE EXCEPTION 'Không thể hoàn khoản giữ giá của phiên đấu giá %.',v_auction.id; END IF;

        INSERT INTO public.wallet_ledger(
          user_id,entry_type,direction,amount,available_after,held_after,
          withdrawal_pending_after,reference_type,reference_id,idempotency_key,description
        )
        VALUES(
          v_auction.highest_bidder_id,'auction_bid_release','release',v_auction.current_price,
          v_wallet.available_balance,v_wallet.held_balance,v_wallet.withdrawal_pending_balance,
          'auction',v_auction.id,'auction-cancel-release:'||v_auction.id::text,
          'Hoàn khoản giữ giá do tin đấu giá bị gỡ trước khi kết thúc'
        );
      END IF;

      UPDATE public.chogame_auctions SET status='cancelled',ended_at=now(),updated_at=now()
      WHERE id=v_auction.id;
      v_processed:=v_processed+1;
      CONTINUE;
    END IF;

    IF v_auction.status<>'active' OR v_auction.highest_bidder_id IS NULL OR v_auction.bid_count=0 THEN
      UPDATE public.chogame_auctions SET status='cancelled',ended_at=now(),updated_at=now()
      WHERE id=v_auction.id;
      v_processed:=v_processed+1;
      CONTINUE;
    END IF;

    SELECT * INTO v_wallet FROM public.wallet_accounts
    WHERE user_id=v_auction.highest_bidder_id FOR UPDATE;
    IF NOT FOUND OR v_wallet.held_balance<v_auction.current_price THEN
      RAISE EXCEPTION 'Số dư giữ không đủ để chốt phiên đấu giá %; cần Admin đối soát.',v_auction.id;
    END IF;

    v_fee:=round(v_auction.current_price*COALESCE(v_settings.commission_percent,5.00)/100.0)::bigint;
    v_seller_amount:=v_auction.current_price-v_fee;

    INSERT INTO public.orders(
      product_id,buyer_id,seller_id,amount,transfer_content,status,
      paid_confirmed_at,handover_deadline_at
    )
    VALUES(
      v_product.id,v_auction.highest_bidder_id,v_product.seller_id,
      v_auction.current_price,'','paid_confirmed',now(),now()+interval '24 hours'
    )
    RETURNING id INTO v_order_id;

    INSERT INTO public.order_escrows(
      order_id,buyer_id,seller_id,gross_amount,commission_percent,
      commission_amount,seller_amount,status
    )
    VALUES(
      v_order_id,v_auction.highest_bidder_id,v_product.seller_id,
      v_auction.current_price,COALESCE(v_settings.commission_percent,5.00),
      v_fee,v_seller_amount,'held'
    );

    UPDATE public.chogame_auctions
    SET status='ended',ended_at=now(),order_id=v_order_id,updated_at=now()
    WHERE id=v_auction.id;

    UPDATE public.products SET status='sold'
    WHERE id=v_product.id AND status='approved';
    IF NOT FOUND THEN RAISE EXCEPTION 'Không thể khóa tin đấu giá sau khi chốt người thắng.'; END IF;

    v_processed:=v_processed+1;
  END LOOP;
  RETURN v_processed;
END;
$$;

CREATE OR REPLACE FUNCTION public.chogame_seller_delete_product(p_product_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $$
DECLARE
  v_uid uuid:=auth.uid();
  v_product public.products%rowtype;
  v_auction public.chogame_auctions%rowtype;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Vui lòng đăng nhập.'; END IF;
  SELECT * INTO v_product FROM public.products WHERE id=p_product_id FOR UPDATE;
  IF NOT FOUND OR v_product.seller_id<>v_uid THEN
    RAISE EXCEPTION 'Không tìm thấy tin đăng hoặc bạn không có quyền xóa.';
  END IF;
  IF v_product.status IN ('sold','completed') THEN
    RAISE EXCEPTION 'Tin đã bán hoặc đã hoàn tất giao dịch không thể xóa.';
  END IF;
  IF v_product.status='removed' THEN RAISE EXCEPTION 'Tin này đã được xóa.'; END IF;

  SELECT * INTO v_auction FROM public.chogame_auctions WHERE product_id=p_product_id FOR UPDATE;
  IF FOUND THEN
    IF v_auction.status<>'waiting_first_bid' OR v_auction.bid_count>0 THEN
      RAISE EXCEPTION 'Phiên đấu giá đã bắt đầu. Không thể gỡ tin khi đang có người tham gia.';
    END IF;
    DELETE FROM public.chogame_auctions WHERE id=v_auction.id;
  END IF;

  UPDATE public.products
  SET status='removed',deleted_at=now(),deleted_by=v_uid,
      deletion_reason='Người bán chủ động xóa tin'
  WHERE id=p_product_id;

  INSERT INTO public.chogame_product_moderation_logs(
    product_id,product_code,seller_id,action,reason,actor_id,product_snapshot
  )
  VALUES(
    v_product.id,v_product.product_code,v_product.seller_id,
    'seller_deleted','Người bán chủ động xóa tin',v_uid,to_jsonb(v_product)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.chogame_list_auction_summaries() TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.chogame_get_auction_bid_history(uuid) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.chogame_place_auction_bid(uuid,bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.chogame_finalize_expired_auctions() TO anon,authenticated;

DO $$
DECLARE v_job record;
BEGIN
  FOR v_job IN SELECT jobid FROM cron.job WHERE jobname='chogame_finalize_expired_auctions'
  LOOP
    PERFORM cron.unschedule(v_job.jobid);
  END LOOP;
  PERFORM cron.schedule('chogame_finalize_expired_auctions','* * * * *',
    'select public.chogame_finalize_expired_auctions();');
END $$;


CREATE TABLE IF NOT EXISTS public.chogame_product_credentials (
  product_id uuid PRIMARY KEY REFERENCES public.products(id) ON DELETE CASCADE,
  login_name text NOT NULL,
  login_password text NOT NULL,
  delivery_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chogame_product_credentials_login_name_len CHECK (char_length(login_name) BETWEEN 1 AND 500),
  CONSTRAINT chogame_product_credentials_login_password_len CHECK (char_length(login_password) BETWEEN 1 AND 1000),
  CONSTRAINT chogame_product_credentials_delivery_note_len CHECK (delivery_note IS NULL OR char_length(delivery_note) <= 2000)
);

ALTER TABLE public.chogame_product_credentials ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.chogame_product_credentials FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.chogame_set_product_credentials(
  p_product_id uuid,
  p_login_name text,
  p_login_password text,
  p_delivery_note text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_product public.products%rowtype;
  v_login_name text := BTRIM(COALESCE(p_login_name, ''));
  v_login_password text := COALESCE(p_login_password, '');
  v_note text := NULLIF(BTRIM(COALESCE(p_delivery_note, '')), '');
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập.';
  END IF;
  IF char_length(v_login_name) < 1 OR char_length(v_login_name) > 500 THEN
    RAISE EXCEPTION 'Tên đăng nhập game không được để trống và tối đa 500 ký tự.';
  END IF;
  IF char_length(v_login_password) < 1 OR char_length(v_login_password) > 1000 THEN
    RAISE EXCEPTION 'Mật khẩu game không được để trống và tối đa 1.000 ký tự.';
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 2000 THEN
    RAISE EXCEPTION 'Ghi chú bàn giao tối đa 2.000 ký tự.';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id = p_product_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không tìm thấy tin đăng.';
  END IF;
  IF v_product.seller_id <> v_uid AND NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Bạn không có quyền cập nhật thông tin đăng nhập của sản phẩm này.';
  END IF;
  IF NOT public.chogame_is_admin() AND v_product.status NOT IN ('pending', 'approved') THEN
    RAISE EXCEPTION 'Không thể sửa thông tin đăng nhập khi sản phẩm đã bán hoặc kết thúc giao dịch.';
  END IF;

  INSERT INTO public.chogame_product_credentials(
    product_id, login_name, login_password, delivery_note, updated_at
  )
  VALUES(p_product_id, v_login_name, v_login_password, v_note, now())
  ON CONFLICT(product_id) DO UPDATE
    SET login_name = EXCLUDED.login_name,
        login_password = EXCLUDED.login_password,
        delivery_note = EXCLUDED.delivery_note,
        updated_at = now();
END;
$function$;

CREATE OR REPLACE FUNCTION public.chogame_get_product_credentials(p_product_id uuid)
RETURNS TABLE(
  login_name text,
  login_password text,
  delivery_note text,
  updated_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_seller_id uuid;
  v_is_admin boolean := false;
  v_is_seller boolean := false;
  v_is_paid_buyer boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Vui lòng đăng nhập để xem thông tin tài khoản game.';
  END IF;

  SELECT seller_id INTO v_seller_id
  FROM public.products
  WHERE id = p_product_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Không tìm thấy sản phẩm.';
  END IF;

  v_is_admin := public.chogame_is_admin();
  v_is_seller := v_seller_id = v_uid;

  SELECT EXISTS(
    SELECT 1
    FROM public.orders o
    JOIN public.order_escrows e ON e.order_id = o.id
    WHERE o.product_id = p_product_id
      AND o.buyer_id = v_uid
      AND o.status <> 'cancelled'
      AND e.status IN ('held', 'awaiting_admin_release', 'released')
  ) INTO v_is_paid_buyer;

  IF NOT (v_is_admin OR v_is_seller OR v_is_paid_buyer) THEN
    RAISE EXCEPTION 'Chỉ người bán, người mua đã thanh toán hoặc quản trị viên mới được xem thông tin đăng nhập.';
  END IF;

  RETURN QUERY
    SELECT c.login_name, c.login_password, c.delivery_note, c.updated_at
    FROM public.chogame_product_credentials c
    WHERE c.product_id = p_product_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_set_product_credentials(uuid, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.chogame_get_product_credentials(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.chogame_set_product_credentials(uuid, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.chogame_get_product_credentials(uuid) TO authenticated;

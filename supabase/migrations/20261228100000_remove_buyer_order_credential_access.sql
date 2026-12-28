-- Remove all credential delivery access from buyer/seller order views.
-- Listing owners retain access for editing their own listings; Admin retains moderation access.
CREATE OR REPLACE FUNCTION public.chogame_get_product_credentials(p_product_id uuid)
RETURNS TABLE(
  login_name text,
  login_password text,
  delivery_note text,
  updated_at timestamp with time zone
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_seller_id uuid;
  v_is_admin boolean := false;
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

  IF NOT (v_is_admin OR v_seller_id = v_uid) THEN
    RAISE EXCEPTION 'Thông tin đăng nhập chỉ người đăng tin và quản trị viên được xem trong trang quản lý tin đăng.';
  END IF;

  RETURN QUERY
    SELECT c.login_name, c.login_password, c.delivery_note, c.updated_at
    FROM public.chogame_product_credentials c
    WHERE c.product_id = p_product_id;
END;
$function$;

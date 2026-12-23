
CREATE OR REPLACE FUNCTION public.chogame_admin_moderate_product(
  p_product_id uuid,
  p_decision text,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_product public.products%rowtype;
  v_decision text := lower(BTRIM(COALESCE(p_decision,'')));
  v_reason text := BTRIM(COALESCE(p_reason,''));
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;
  IF v_decision NOT IN ('approved','rejected') THEN
    RAISE EXCEPTION 'Quyết định kiểm duyệt không hợp lệ.';
  END IF;
  IF v_decision='rejected' AND char_length(v_reason)<5 THEN
    RAISE EXCEPTION 'Cần nhập lý do từ chối tối thiểu 5 ký tự.';
  END IF;
  IF char_length(v_reason)>1000 THEN
    RAISE EXCEPTION 'Lý do không được vượt quá 1.000 ký tự.';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id=p_product_id
  FOR UPDATE;

  IF NOT FOUND OR v_product.status<>'pending' THEN
    RAISE EXCEPTION 'Chỉ có tin đang chờ duyệt mới được kiểm duyệt.';
  END IF;

  UPDATE public.products
  SET status=v_decision,
      rejection_reason=CASE WHEN v_decision='rejected' THEN v_reason ELSE NULL END
  WHERE id=p_product_id;

  INSERT INTO public.chogame_product_moderation_logs(
    product_id,product_code,seller_id,action,reason,actor_id,product_snapshot
  )
  VALUES(
    v_product.id,v_product.product_code,v_product.seller_id,v_decision,
    CASE WHEN v_decision='rejected' THEN v_reason ELSE NULL END,
    auth.uid(),to_jsonb(v_product)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_moderate_product(uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_moderate_product(uuid,text,text) TO authenticated;

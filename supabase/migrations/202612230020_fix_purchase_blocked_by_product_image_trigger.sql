-- Allow the buyer's secure purchase RPC to mark an approved listing as sold.
-- The existing image-validation trigger also runs on UPDATE and previously
-- treated a purchase status update as an attempt by the buyer to post for the
-- seller. Keep strict ownership/image checks for INSERT and image changes,
-- but skip them when an UPDATE leaves the image list unchanged.
CREATE OR REPLACE FUNCTION public.chogame_validate_product_images()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'storage', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_path text;
BEGIN
  IF TG_OP = 'UPDATE'
     AND NEW.image_urls IS NOT DISTINCT FROM OLD.image_urls THEN
    RETURN NEW;
  END IF;

  IF NEW.image_urls IS NULL
     OR cardinality(NEW.image_urls) < 5
     OR cardinality(NEW.image_urls) > 10 THEN
    RAISE EXCEPTION 'Mỗi sản phẩm cần từ 5 đến 10 ảnh.';
  END IF;

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Cần đăng nhập để đăng sản phẩm.';
  END IF;

  IF NEW.seller_id <> v_uid AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Không được đăng sản phẩm thay cho tài khoản khác.';
  END IF;

  IF NOT public.is_admin() THEN
    FOREACH v_path IN ARRAY NEW.image_urls LOOP
      IF v_path IS NULL OR (storage.foldername(v_path))[1] <> v_uid::text THEN
        RAISE EXCEPTION 'Ảnh sản phẩm phải thuộc thư mục tải lên của chính tài khoản.';
      END IF;

      IF NOT EXISTS (
        SELECT 1
        FROM storage.objects AS so
        WHERE so.bucket_id = 'product-images'
          AND so.name = v_path
      ) THEN
        RAISE EXCEPTION 'Không tìm thấy ảnh đã tải lên: %', v_path;
      END IF;
    END LOOP;
  END IF;

  RETURN NEW;
END;
$function$;

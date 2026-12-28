DO $migration$
DECLARE
  v_definition text;
BEGIN
  v_definition := pg_get_functiondef('public.chogame_admin_release_escrow(uuid)'::regprocedure);
  IF position('Admin đã xác nhận chuyển khoản '||chr(39)||'+to_char' in v_definition)=0 THEN
    RAISE EXCEPTION 'Không tìm thấy đoạn nối chuỗi sai trong hàm quyết toán cho người bán; dừng migration.';
  END IF;
  v_definition := replace(
    v_definition,
    'Admin đã xác nhận chuyển khoản '||chr(39)||'+to_char',
    'Admin đã xác nhận chuyển khoản '||chr(39)||'||to_char'
  );
  EXECUTE v_definition;

  v_definition := pg_get_functiondef('public.chogame_admin_confirm_order_refund(uuid)'::regprocedure);
  IF position('Admin đã xác nhận chuyển khoản hoàn '||chr(39)||'+to_char' in v_definition)=0 THEN
    RAISE EXCEPTION 'Không tìm thấy đoạn nối chuỗi sai trong hàm hoàn tiền người mua; dừng migration.';
  END IF;
  v_definition := replace(
    v_definition,
    'Admin đã xác nhận chuyển khoản hoàn '||chr(39)||'+to_char',
    'Admin đã xác nhận chuyển khoản hoàn '||chr(39)||'||to_char'
  );
  EXECUTE v_definition;
END;
$migration$;

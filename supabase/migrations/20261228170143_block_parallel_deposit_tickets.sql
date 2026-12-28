-- Prevent members from having overlapping active deposit tickets across
-- manual and SePay providers. A legacy manual ticket must be closed/settled
-- before a new automatic SePay ticket can be created.

create or replace function public.chogame_request_deposit(p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_id uuid;
  v_code text;
  v_payer_full_name text;
  v_payer_email text;
  v_payer_phone text;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Số tiền nạp phải lớn hơn 0.'; end if;

  perform pg_advisory_xact_lock(hashtextextended(v_uid::text,0));

  select
    coalesce(nullif(btrim(p.full_name),''),nullif(u.raw_user_meta_data->>'full_name',''),nullif(u.raw_user_meta_data->>'name','')),
    u.email::text,
    nullif(btrim(p.phone),'')
  into v_payer_full_name,v_payer_email,v_payer_phone
  from auth.users u
  left join public.profiles p on p.id=u.id
  where u.id=v_uid;

  if nullif(btrim(v_payer_full_name),'') is null then
    raise exception 'Bạn cần cập nhật họ tên trong mục Tài khoản trước khi tạo phiếu nạp.';
  end if;
  if nullif(btrim(v_payer_phone),'') is null then
    raise exception 'Bạn cần cập nhật số điện thoại trong mục Tài khoản trước khi tạo phiếu nạp.';
  end if;
  if nullif(btrim(v_payer_email),'') is null then
    raise exception 'Không lấy được Gmail đăng nhập. Vui lòng đăng nhập lại.';
  end if;

  select * into v_settings from public.chogame_platform_settings where id=1 for share;

  if not found
     or v_settings.deposits_enabled is distinct from true
     or coalesce(v_settings.deposit_provider,'') <> 'sepay'
     or nullif(btrim(v_settings.deposit_bank_code),'') is null
     or nullif(btrim(v_settings.deposit_bank_account),'') is null
     or nullif(btrim(v_settings.deposit_account_name),'') is null then
    raise exception 'Nạp tiền tự động đang khóa hoặc Admin chưa cấu hình SePay đầy đủ.';
  end if;

  if exists (
    select 1 from public.deposit_requests
    where user_id=v_uid and status in ('pending','reported')
  ) then
    raise exception 'Bạn đang có phiếu nạp chưa hoàn tất. Hãy dùng lại phiếu đó hoặc đóng nếu chưa chuyển tiền.';
  end if;

  v_code := 'CGN'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));

  insert into public.deposit_requests(
    user_id,amount,provider,status,request_code,transfer_content,
    bank_code,bank_account,account_name,payer_full_name,payer_email,payer_phone
  ) values (
    v_uid,p_amount,'sepay','pending',v_code,v_code,
    v_settings.deposit_bank_code,v_settings.deposit_bank_account,v_settings.deposit_account_name,
    v_payer_full_name,v_payer_email,v_payer_phone
  ) returning id into v_id;

  return jsonb_build_object(
    'id',v_id,'request_code',v_code,'transfer_content',v_code,'amount',p_amount,
    'bank_code',v_settings.deposit_bank_code,'bank_account',v_settings.deposit_bank_account,
    'account_name',v_settings.deposit_account_name,'payer_full_name',v_payer_full_name,
    'payer_email',v_payer_email,'payer_phone',v_payer_phone,
    'provider','sepay','status','pending','confirmation_mode','automatic'
  );
end;
$$;

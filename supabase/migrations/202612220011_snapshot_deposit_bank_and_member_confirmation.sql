-- Snapshot the receiving account on each deposit request so an existing
-- dynamic QR can be reconstructed after the member refreshes/reopens the page.
alter table public.deposit_requests
  add column if not exists bank_code text,
  add column if not exists bank_account text,
  add column if not exists account_name text;

create or replace function public.chogame_request_deposit(p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_settings public.chogame_platform_settings%rowtype;
  v_id uuid;
  v_code text;
begin
  if v_uid is null then raise exception 'Vui lòng đăng nhập.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Số tiền nạp phải lớn hơn 0.'; end if;
  select * into v_settings from public.chogame_platform_settings where id=1;
  if not coalesce(v_settings.deposits_enabled,false)
     or coalesce(v_settings.deposit_provider,'') <> 'sepay' then
    raise exception 'Nạp tự động chưa bật. CHỢGAME cần liên kết tài khoản ngân hàng với SePay và kiểm thử webhook trước.';
  end if;
  if nullif(v_settings.deposit_bank_code,'') is null
     or nullif(v_settings.deposit_bank_account,'') is null
     or nullif(v_settings.deposit_account_name,'') is null then
    raise exception 'Admin chưa cấu hình tài khoản nhận tiền.';
  end if;

  v_code := 'CGN' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
  insert into public.deposit_requests(
    user_id,amount,provider,status,request_code,transfer_content,
    bank_code,bank_account,account_name
  )
  values (
    v_uid,p_amount,'sepay','pending',v_code,v_code,
    v_settings.deposit_bank_code,v_settings.deposit_bank_account,v_settings.deposit_account_name
  )
  returning id into v_id;

  return jsonb_build_object(
    'id',v_id,'request_code',v_code,'transfer_content',v_code,
    'amount',p_amount,'bank_code',v_settings.deposit_bank_code,
    'bank_account',v_settings.deposit_bank_account,
    'account_name',v_settings.deposit_account_name,'status','pending'
  );
end;
$$;

drop function if exists public.chogame_admin_list_members();
create function public.chogame_admin_list_members()
returns table (
  user_id uuid,
  email text,
  email_confirmed_at timestamptz,
  full_name text,
  phone text,
  zalo_phone text,
  bank_name text,
  bank_account text,
  bank_holder text,
  role text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.chogame_is_admin() then raise exception 'Không có quyền quản trị.'; end if;
  return query
  select p.id,u.email::text,u.email_confirmed_at,p.full_name,p.phone,p.zalo_phone,
         p.bank_name,p.bank_account,p.bank_holder,p.role,p.created_at
  from public.profiles p
  left join auth.users u on u.id=p.id
  order by p.created_at desc;
end;
$$;

revoke all on function public.chogame_admin_list_members() from public, anon;
grant execute on function public.chogame_admin_list_members() to authenticated;
revoke all on function public.chogame_request_deposit(bigint) from public, anon;
grant execute on function public.chogame_request_deposit(bigint) to authenticated;

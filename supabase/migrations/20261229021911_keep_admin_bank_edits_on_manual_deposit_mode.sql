-- Keep Admin-selected receiving bank details on the manual deposit flow.
-- Saving a new beneficiary must never switch the live provider to SePay or enable deposits.
create or replace function public.chogame_admin_save_deposit_bank(
  p_bank_code text,
  p_bank_account text,
  p_account_name text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not public.chogame_is_admin() then
    raise exception 'Không có quyền quản trị.';
  end if;

  if nullif(btrim(p_bank_code),'') is null
     or nullif(btrim(p_bank_account),'') is null
     or nullif(btrim(p_account_name),'') is null then
    raise exception 'Cần nhập mã ngân hàng, số tài khoản và tên chủ tài khoản.';
  end if;

  update public.chogame_platform_settings
  set deposit_bank_code = left(btrim(p_bank_code),40),
      deposit_bank_account = left(btrim(p_bank_account),40),
      deposit_account_name = left(btrim(p_account_name),120),
      deposit_provider = 'manual',
      deposits_enabled = false,
      updated_at = now(),
      updated_by = auth.uid()
  where id = 1;

  if not found then
    raise exception 'Chưa có bản ghi cấu hình sàn.';
  end if;
end;
$$;

revoke all on function public.chogame_admin_save_deposit_bank(text,text,text) from public, anon;
grant execute on function public.chogame_admin_save_deposit_bank(text,text,text) to authenticated;

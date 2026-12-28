-- Historical migration version retained for parity with the already-applied Supabase migration history.
-- Its final SQL effects are consolidated into 20261228163203_admin_platform_cashout_and_finance_hub.sql
-- so a fresh database is provisioned directly in the same hardened end state.
do $$
begin
  if not (to_regprocedure('public.chogame_admin_get_finance_overview()') is not null and to_regprocedure('public.chogame_admin_request_platform_withdrawal(bigint)') is not null) then
    raise exception 'CHOGAME payments baseline is incomplete; cannot continue migration add_cash_backing_limit_to_platform_withdrawal.';
  end if;
end;
$$;

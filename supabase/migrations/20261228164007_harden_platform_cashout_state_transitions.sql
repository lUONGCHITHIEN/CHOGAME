-- Historical migration version retained for parity with the already-applied Supabase migration history.
-- Its final SQL effects are consolidated into 20261228163203_admin_platform_cashout_and_finance_hub.sql
-- so a fresh database is provisioned directly in the same hardened end state.
do $$
begin
  if not (to_regclass('public.chogame_platform_withdrawals') is not null and to_regprocedure('public.chogame_protect_platform_withdrawal()') is not null) then
    raise exception 'CHOGAME payments baseline is incomplete; cannot continue migration harden_platform_cashout_state_transitions.';
  end if;
end;
$$;

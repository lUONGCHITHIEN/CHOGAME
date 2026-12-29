-- Normalize the current live CHOGAME configuration to the restored manual payment path.
-- Keep all real-money deposit/withdrawal flags OFF.
update public.chogame_platform_settings
set deposit_provider='manual',
    deposits_enabled=false,
    payout_provider='manual',
    withdrawals_enabled=false,
    updated_at=now()
where id=1;

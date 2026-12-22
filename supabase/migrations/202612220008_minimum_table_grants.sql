-- Remove Supabase default table grants that the browser app does not need.
-- RLS remains enabled and is the row-level authorization layer.
revoke all privileges on table
  public.profiles,
  public.products,
  public.orders,
  public.transactions,
  public.chogame_platform_settings,
  public.wallet_accounts,
  public.wallet_ledger,
  public.deposit_requests,
  public.withdrawal_requests,
  public.order_escrows,
  public.platform_fee_ledger
from anon, authenticated;

-- Public visitor access: only approved listings may be read (RLS filters rows).
grant select on public.products to anon;

-- Signed-in members can read the marketplace, submit pending listings, and
-- maintain their own profile. Product UPDATE is Admin-only at table level;
-- seller changes use owner-checked RPCs.
grant select, insert, update on public.profiles to authenticated;
grant select, insert on public.products to authenticated;
grant update on public.products to authenticated;

-- Authenticated users may read only the order/transaction rows admitted by RLS.
grant select on public.orders, public.transactions to authenticated;

-- Wallet, requests, escrow, settings and fees are read-only for authenticated
-- clients; all mutations occur through the guarded database RPCs.
grant select on
  public.chogame_platform_settings,
  public.wallet_accounts,
  public.wallet_ledger,
  public.deposit_requests,
  public.withdrawal_requests,
  public.order_escrows,
  public.platform_fee_ledger
to authenticated;

-- No direct client deletion of listings; use the Admin moderation status flow.
drop policy if exists "Admins delete products" on public.products;

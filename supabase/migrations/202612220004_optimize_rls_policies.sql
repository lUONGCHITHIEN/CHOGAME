-- Consolidate permissive policies and avoid per-row auth function evaluation.

-- Orders are created/settled only by trusted database RPCs. Clients are read-only.
drop policy if exists "Admin manages orders" on public.orders;
drop policy if exists "Buyer creates own order" on public.orders;
drop policy if exists "Order parties and admin read orders" on public.orders;
create policy "Order parties and admin read orders" on public.orders
for select to authenticated
using (
  buyer_id = (select auth.uid())
  or seller_id = (select auth.uid())
  or (select public.is_admin())
);

-- Product reads are split between anonymous published catalog and authenticated
-- owners/admins. A single update policy covers both sellers and administrators.
drop policy if exists "Authenticated read products" on public.products;
create policy "Authenticated read products" on public.products
for select to authenticated
using (
  status = 'approved'
  or seller_id = (select auth.uid())
  or (select public.is_admin())
);

drop policy if exists "Admin manages products" on public.products;
drop policy if exists "Seller updates own pending product" on public.products;
create policy "Owners and admins update products" on public.products
for update to authenticated
using (
  (seller_id = (select auth.uid()) and status = 'pending')
  or (select public.is_admin())
)
with check (
  (seller_id = (select auth.uid()) and status = 'pending')
  or (select public.is_admin())
);

drop policy if exists "Admins delete products" on public.products;
create policy "Admins delete products" on public.products
for delete to authenticated
using ((select public.is_admin()));

-- Admin product inserts are not needed in the web application; sellers submit
-- pending listings and administrators moderate those rows.
-- Keep the existing "Seller creates own pending product" INSERT policy.

-- Transactions are read-only to clients; database/service workflows own writes.
drop policy if exists "Admin manages transactions" on public.transactions;
drop policy if exists "Order parties read transactions" on public.transactions;
create policy "Order parties and admins read transactions" on public.transactions
for select to authenticated
using (
  exists (
    select 1 from public.orders o
    where o.id = transactions.order_id
      and (
        o.buyer_id = (select auth.uid())
        or o.seller_id = (select auth.uid())
      )
  )
  or (select public.is_admin())
);

-- Avoid re-evaluating auth context and admin lookup for every wallet row.
drop policy if exists "wallet_accounts_read_own_or_admin" on public.wallet_accounts;
create policy "wallet_accounts_read_own_or_admin" on public.wallet_accounts
for select to authenticated
using (user_id = (select auth.uid()) or (select public.chogame_is_admin()));

drop policy if exists "wallet_ledger_read_own_or_admin" on public.wallet_ledger;
create policy "wallet_ledger_read_own_or_admin" on public.wallet_ledger
for select to authenticated
using (user_id = (select auth.uid()) or (select public.chogame_is_admin()));

drop policy if exists "deposit_requests_read_own_or_admin" on public.deposit_requests;
create policy "deposit_requests_read_own_or_admin" on public.deposit_requests
for select to authenticated
using (user_id = (select auth.uid()) or (select public.chogame_is_admin()));

drop policy if exists "withdrawal_requests_read_own_or_admin" on public.withdrawal_requests;
create policy "withdrawal_requests_read_own_or_admin" on public.withdrawal_requests
for select to authenticated
using (user_id = (select auth.uid()) or (select public.chogame_is_admin()));

drop policy if exists "order_escrows_read_parties_or_admin" on public.order_escrows;
create policy "order_escrows_read_parties_or_admin" on public.order_escrows
for select to authenticated
using (
  buyer_id = (select auth.uid())
  or seller_id = (select auth.uid())
  or (select public.chogame_is_admin())
);

# CHỢGAME – Marketplace game accounts

CHỢGAME is a Vietnamese marketplace for game accounts. The current application uses Vite, React 18 and Supabase.

## Production deployment

Vercel project settings:
- Framework preset: Vite
- Root directory: `./`
- Build command: `npm run build`
- Output directory: `dist`

Required Vercel **Production** environment variables:
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_PUBLISHABLE_KEY` (preferred), or `VITE_SUPABASE_ANON_KEY` (legacy)

Use only the publishable/anon key in browser code. Never put a Supabase secret or service-role key in a `VITE_*` variable or commit it to GitHub.

## Application workflow

- One account can both buy and sell.
- A seller submits a game name, description, whole-number VND price and 5–10 JPEG/PNG/WEBP images (maximum 10 MB each).
- New and edited listings enter moderation; only approved listings appear in the public catalog.
- Sellers can edit, hide and resubmit their own listings. Sold listings cannot be edited or re-listed until an Admin refund returns them to moderation.
- Buyer and seller confirm handover on the order page.
- Admin can moderate listings, manage member roles, inspect orders and wallet ledgers, refund escrow, release seller ledger credit after both confirmations, and configure the platform fee.
- Direct `/admin` access is available only to users whose `profiles.role` is `admin`.

## Supabase database

Original tables are preserved: `profiles`, `products`, `orders`, `transactions`.

The following migrations are applied to the production Supabase project:
1. `202612220001_wallet_escrow.sql` – wallet accounts, append-only ledger, deposits, withdrawals, order escrow and fee records.
2. `202612220002_marketplace_security_storage.sql` – product image bucket, seller ownership controls and wallet/escrow policies.
3. `202612220003_prevent_double_sale_and_tighten_admin_helper.sql` – atomic listing lock at purchase and return to moderation after refund.
4. `202612220004_optimize_rls_policies.sql` – consolidate RLS policies and improve query planning.
5. `202612220005_validate_product_images_and_finish_policies.sql` – enforce 5–10 uploaded images and owner-scoped image cleanup.
6. `202612220006_profile_signup_and_trigger_acl.sql` – automatic ordinary-member profile on signup; private trigger-function ACLs.
7. `202612220007_restrict_product_direct_updates.sql` – seller changes only through ownership-checked RPCs; revalidate images on update.
8. `202612220008_minimum_table_grants.sql` – least-privilege grants for browser roles.
9. `202612220009_enforce_integer_vnd_prices.sql` – enforce positive whole-number VND listing prices.
10. `202612220010_admin_member_directory.sql` – provides an Admin-only directory with member email and profile details.
11. `202612220011_activate_member_profile_on_email_confirm.sql` – creates ordinary member profiles only after email confirmation and shows pending signups to Admin.

## Money movement – launch gate

The database workflow supports full-price purchase holds, a commission snapshot (default 5%), buyer/seller handover confirmations, Admin release to the seller's **in-app ledger**, and refund to the buyer's ledger.

**Real deposits, wallet purchases, escrow custody and withdrawals are not enabled.** The live settings remain `wallet_enabled=false`, `deposits_enabled=false`, and `withdrawals_enabled=false`. No user balance is credited from a screenshot or an unverified transfer notice. An Admin escrow release changes the in-app ledger; it is not a bank transfer.

Before enabling real money, CHỢGAME needs a properly contracted payment partner whose approved contract explicitly supports the marketplace's hold/custody and payout flow, plus server-side payment callbacks, payout callbacks, reconciliation and end-to-end tests. A collection QR or a normal payout API alone does not establish that the provider holds buyer funds in escrow. Do not represent a personal bank QR as a wallet or escrow service.

## Verification / local setup

```bash
npm install
npm run build
```

Current application build marker: `CHOGAME_MARKETPLACE_V6_20261222`.

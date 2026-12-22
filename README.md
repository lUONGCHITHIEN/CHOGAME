# CHỢGAME – Marketplace game accounts

Stack: Vite + React 18 + Supabase. Production entry files are at the repository root:
- `index.html`
- `main.jsx`
- `style.css`
- `package.json`
- `vercel.json`

## Deployment
Vercel project settings:
- Framework preset: Vite
- Root directory: `./`
- Build command: `npm run build`
- Output directory: `dist`

Required Vercel environment variables:
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_PUBLISHABLE_KEY` (preferred), or legacy `VITE_SUPABASE_ANON_KEY`

Only a publishable/anon key belongs in browser variables. Never expose a Supabase secret or service-role key in any `VITE_*` variable.

## Application capabilities
- One member account can buy and sell.
- Sellers submit a game name, description, price and 5–10 images; new/edited listings wait for moderation.
- Admin access is restricted by `profiles.role = 'admin'` and the database-side admin checks.
- Sellers can edit, hide and resubmit their own listings.
- Buyers and sellers confirm handover in the order screen.
- Admin can moderate listings, manage member roles, review orders, configure the platform fee, and inspect wallet balances and ledgers.

## Database migrations
The following migrations have been applied to the linked Supabase project:
- `202612220001_wallet_escrow.sql` – wallet ledger, deposit/withdrawal requests, escrow and platform fee functions.
- `202612220002_marketplace_security_storage.sql` – seller image bucket, seller listing functions, role escalation protection and least-privilege order writes.
- `202612220003_prevent_double_sale_and_tighten_admin_helper.sql` – prevents two buyers from purchasing the same listing and resets a refunded listing to moderation.
- `202612220004_optimize_rls_policies.sql` – consolidates overlapping row-level security policies and improves query planning.
- `202612220005_validate_product_images_and_finish_policies.sql` – enforces 5–10 uploaded images per listing and limits image cleanup to the seller's own folder.
- `202612220006_profile_signup_and_trigger_acl.sql` – automatically creates a regular member profile on signup and removes public RPC execution from trigger-only functions.
- `202612220007_restrict_product_direct_updates.sql` – routes seller edits through owner-checked RPCs and revalidates product image paths on changes.
- `202612220008_minimum_table_grants.sql` – removes default table privileges and grants only the client permissions required by the app.
- `202612220009_enforce_integer_vnd_prices.sql` – requires every listing price to be a whole-number VND amount.
- `202612220006_profile_signup_and_trigger_acl.sql` – creates a normal member profile automatically at signup and removes public RPC execution from trigger-only functions.
- `202612220007_restrict_product_direct_updates.sql` – sends seller edits through ownership-checked RPCs and revalidates stored product images on updates.
- `202612220008_minimum_table_grants.sql` – removes unnecessary direct table privileges and grants only what the browser application requires.

The original CHOGAME tables (`profiles`, `products`, `orders`, `transactions`) are preserved.

## Money movement and launch gates
The wallet uses integer VND amounts and an append-only ledger. A purchase requires the full listed price, locks the listing as sold atomically, holds the buyer amount, snapshots the commission (default 5%), and requires both parties to confirm handover before Admin can release the seller's share to the in-app ledger.

**Real deposits, withdrawals, and wallet purchases are intentionally disabled** until a properly contracted provider explicitly approves the marketplace flow, the backend/webhooks are integrated, and end-to-end tests pass. No balance is credited from a screenshot or an unverified transfer notice. Admin's escrow release records the seller's ledger credit; it is not a bank transfer. Do not use a personal bank QR to represent a regulated stored-value wallet or escrow. A normal QR collection API plus a payout API does not automatically mean the provider holds buyer funds in escrow; confirm that contractual capability before enabling money movement.

## Verification
Build:
```bash
npm install
npm run build
```

The current build marker is `CHOGAME_MARKETPLACE_V4_20261222` in the HTML meta tag and the application header. Verify the Vercel deployment is Ready before opening the live site.

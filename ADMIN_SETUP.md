# CHOGAME setup notes

## Admin access
The signed-in account must have `public.profiles.role = 'admin'`. The app reads this value from the profile row. The `/admin` route is forced to render the admin workspace; access is still checked against the profile role and Supabase RLS.

## User workspace
The account page includes profile details, the user's own product list, and a wallet information panel. Users can refresh their listings and request to hide their own listing (only if the existing products RLS policy allows seller updates). Editing listing content is not yet implemented.

## Payments and wallet
The wallet panel is informational only. Real deposits, withdrawals, balances, escrow, refunds, and seller payouts are NOT implemented. Do not treat a displayed amount as money held by CHOGAME. Integrate an appropriate compliant payment provider and server-side verified payment callbacks before enabling money movement.

## Deployment
Vercel uses `vercel.json` rewrites so direct navigation to `/admin` serves the Vite app. Never commit `.env` or Supabase secret/service-role keys.

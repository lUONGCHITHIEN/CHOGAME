# CHỢGAME – Web Push and email notification delivery

## Live setup status

Project: `ifjicfjtvcebvdhgmuku` (CHOGAME).

- The existing role-aware in-app inbox and `public.chogame_notifications` table are reused.
- `public.chogame_push_subscriptions` stores each signed-in user's browser/device subscription.
- `public.chogame_notification_deliveries` records Push and email delivery outcomes.
- Edge Function `chogame-push` is ACTIVE (version 2).
- VAPID keys, project URL, public API key, and a private webhook token are stored in Supabase Vault. Secret values are not stored in GitHub.
- `pg_net` is installed. An AFTER INSERT trigger on `public.chogame_notifications` calls the Edge Function using the Vault-stored webhook token.
- A test insert reached the Edge Function and received HTTP 200 with `ok: true`. The test was cleaned up after verification.

The backend trigger and webhook are already configured in the connected project. Do not create a second Dashboard Database Webhook and do not run the old PowerShell secret setup for this project.

## What is included in the repository

- Existing in-app notifications remain in `public.chogame_notifications` and use the role-aware RPC inbox.
- Browser/PWA subscriptions are stored per signed-in account in `public.chogame_push_subscriptions`.
- `public.chogame_notification_deliveries` records Push/email send outcomes.
- Edge Function `chogame-push` sends Web Push using VAPID and can send important messages by email through Resend when configured.
- `public/sw.js` displays notifications and opens CHỢGAME when tapped.
- The app UI includes the notification bell, separate Admin/member inboxes, and a user-initiated **Bật thông báo** control.

## Recreating the backend in another Supabase project

1. Apply `supabase/sql/chogame-push-notifications.sql` to create the subscription and delivery tables.
2. Enable `pg_net` with `create extension pg_net with schema extensions;`.
3. Create these six Vault secrets in Supabase SQL Editor (use the exact names; values must be entered privately and must never be committed):
   - `chogame_push_project_url`
   - `chogame_push_anon_key`
   - `chogame_vapid_public_key`
   - `chogame_vapid_private_key`
   - `chogame_vapid_subject` (a valid `mailto:` or `https:` contact URI)
   - `chogame_push_webhook_token` (a new random value)
4. Apply `supabase/sql/chogame-push-vault-webhook.sql`.
5. Deploy `supabase/functions/chogame-push` with `verify_jwt = false`. The function uses the built-in `SUPABASE_SERVICE_ROLE_KEY` to read the restricted Vault RPC and process deliveries.
6. Keep the public website on HTTPS.

The webhook trigger uses `apikey` with the project's public anon key and a separate `x-chogame-hook-token`. The Edge Function rejects requests without the matching private token. Never put the private VAPID key, webhook token, or Supabase service-role key in frontend code, Vercel frontend variables, or GitHub.

## Enable Push on each device

Each buyer/seller/admin who wants Push must sign in and click **Bật thông báo** once on each browser/device, then allow the browser permission prompt.

- Desktop Chrome/Edge: allow notifications for the CHỢGAME website.
- Android: Chrome can receive Push after permission is granted.
- iPhone/iPad: add the website to the Home Screen from Safari, open the installed web app, then enable notifications (iOS/iPadOS 16.4 or later).

The app does not request permission automatically. At the last backend check there were **zero active device subscriptions**, so real Push delivery will only begin after at least one person enables notifications on their device.

## Optional email fallback

The Edge Function sends email for selected high-priority order, escrow, payment, withdrawal, and support events. Email is not configured yet. To enable it, set these Edge Function secrets:

- `RESEND_API_KEY`: an API key from a Resend account.
- `EMAIL_FROM`: an address on a sender domain verified with Resend.
- `CHOGAME_APP_URL`: the public CHỢGAME URL (for the email's open-app link).

Recipients use the email address on their CHỢGAME Supabase Auth account. Without a valid Resend API key and verified sender, email is marked `skipped`; the in-app inbox remains available.

## Verification

After one or more devices enable Push:

1. Check `public.chogame_push_subscriptions` for active user/device records. Do not share endpoint keys publicly.
2. Create a notification through the normal CHỢGAME workflow for a consenting test account.
3. Confirm the browser notification appears.
4. Inspect `public.chogame_notification_deliveries` and confirm `channel = 'push'` and `status = 'sent'`.
5. Configure Resend separately and confirm `channel = 'email'` and `status = 'sent'`.

Do not send test notifications to real buyer/seller accounts without their agreement.

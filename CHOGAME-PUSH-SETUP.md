# CHỢGAME – Web Push and email notification delivery

## What is included

- Existing in-app notifications remain in `public.chogame_notifications` and keep using the existing role-aware RPC inbox.
- Browser/PWA Push subscriptions are stored per signed-in account in `public.chogame_push_subscriptions`.
- `public.chogame_notification_deliveries` records Push/email send outcomes.
- Supabase Edge Function `chogame-push` sends Web Push using VAPID and, when configured, sends important notifications by email through Resend.
- `public/sw.js` displays notifications and opens CHỢGAME when tapped.
- The app UI adds a notification bell, separate Admin/member inboxes, and a user-initiated “Bật thông báo” control.

## Live Supabase changes already made

Project: `ifjicfjtvcebvdhgmuku` (CHOGAME).

1. The additive schema for push subscriptions and delivery logs has already been applied.
2. Edge Function `chogame-push` is deployed and active (version 1).
3. The existing notification triggers and RPC inbox were reused; no duplicate notifications table was created.

## Required one-time setup before push messages can arrive

### 1. Add Edge Function secrets

Use the file `chogame-push-secrets.env` privately (it is not committed to this repository). Replace the VAPID subject with a real contact email and set your exact production URL.

On Windows, download the private setup ZIP supplied in this conversation, extract it, open PowerShell in that folder, and run:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\setup-chogame-push.ps1
```

If the CLI asks you to sign in, run `npx supabase@latest login` once, then run the script again. The script sets only the three VAPID variables needed for Web Push and checks the secret names afterward.

Never add the VAPID private key or a Supabase secret key to Vercel frontend variables, GitHub, or browser code.

### 2. Create the Database Webhook

Open Supabase Dashboard → Database → Webhooks and create a webhook:

- Name: `chogame-notification-push`
- Table: `public.chogame_notifications`
- Event: `INSERT` only
- Type: Supabase Edge Functions
- Function: `chogame-push`
- Method: `POST`
- Body: leave the default row event payload
- HTTP headers: `Content-Type: application/json`
- Authentication: choose **Add secret key** so Supabase places the project's default secret API key in the `apikey` header. Do not use `Authorization: Bearer sb_secret_...`.

Supabase's current `withSupabase({ auth: "secret" })` mode validates the default secret key from the `apikey` header.

### 3. Website deployment

The notification UI, service worker, manifest and icon have been merged into `main`. Vercel reported a successful build for the merge commit. The app must be served over HTTPS for browser Push.

### 4. Enable notifications on each device

Every person who wants Push must sign in and click **Bật thông báo** once on each browser/device, then allow the browser permission prompt.

- Desktop Chrome/Edge: allow notifications for the CHỢGAME site.
- Android: Chrome can receive Push after permission is granted.
- iPhone/iPad: add the website to the Home Screen from Safari, open the installed web app, then enable notifications (iOS/iPadOS 16.4 or later).

The app does not request permission automatically; the user must click the button.

## Optional email fallback

The Edge Function only sends email for selected high-priority order, escrow, payment, withdrawal, and support events. Configure:

- `RESEND_API_KEY`: a Resend API key
- `EMAIL_FROM`: a sender address on a verified Resend domain
- `CHOGAME_APP_URL`: the public CHỢGAME URL

Without a verified sender/domain and API key, email delivery is intentionally marked skipped; Push and the in-app inbox remain separate channels. The recipient is the email address on the user's CHỢGAME Supabase Auth account; the sender must be a verified address on a domain you control.

## Verification

After the webhook and secrets are configured:

1. Sign in to CHỢGAME and enable Push on a device.
2. In Supabase, inspect `chogame_push_subscriptions` for that user's endpoint (do not share endpoint keys publicly).
3. Insert a test notification for that signed-in user in `chogame_notifications`.
4. Confirm the browser notification appears, then inspect `chogame_notification_deliveries` for `push = sent`.
5. Configure Resend and repeat to test `email = sent`.

Do not insert test notifications against real buyer/seller accounts unless they have agreed to receive the test.

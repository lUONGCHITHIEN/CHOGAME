# CHỢGAME — source project

This is a working React/Vite application foundation, not a live marketplace yet.

## Run locally
1. Install Node.js LTS.
2. Extract this folder.
3. Open terminal in this folder:
   ```bash
   npm install
   npm run dev
   ```
4. Open the local URL printed by Vite.

## Connect Supabase
1. Create a Supabase project: https://supabase.com/
2. In Project Settings → API, copy Project URL and anon/public key.
3. Copy `.env.example` to `.env` and fill:
   - `VITE_SUPABASE_URL`
   - `VITE_SUPABASE_ANON_KEY`
4. Open Supabase SQL Editor and run `supabase/schema.sql`.
5. In Authentication → Providers, enable Google and configure Google OAuth redirect URLs.
6. Restart `npm run dev`.

## Deploy to Vercel
1. Push this project to a private GitHub repository.
2. Import the repository in Vercel.
3. Add the two VITE_SUPABASE_* environment variables in Vercel project settings.
4. Deploy. Add the deployed domain to Supabase Auth redirect URLs.

## Current implementation
- Responsive marketplace interface and four bottom navigation items.
- Product search/filter, listing form, 5–10 image selection, policy acceptance.
- Optional Supabase Google OAuth and product/order database connection.
- SQL starter schema with basic row-level security.

## Not yet production-ready
- Demo listings are sample content. Payment QR, bank transfer confirmation, invoice, refunds, commission settlement and escrow are NOT connected.
- Admin moderation dashboard and role-based admin permissions are NOT implemented.
- Profile save/read integration is not implemented yet.
- The image upload flow stores private object paths; public image delivery and signed URL rendering need to be added.
- The sample UI's order creation is only a starter flow; it does not accept payment or reveal account credentials.
- Do not enter real account passwords, OTPs, bank secrets or transfer real money in this starter build.
- Before launch, add server-side validation, admin Edge Functions, audit logs, rate limits, privacy/terms, data retention rules, backups and a compliant payment provider. Confirm game/account transfer is permitted by each publisher.


## Cấu hình kết nối đã điền
File `.env` đã được điền Project URL và Publishable key do chủ dự án cung cấp. Không thêm Secret key vào `.env` phía trình duyệt. Cấu trúc bảng hiện tại được đối chiếu theo ảnh Supabase: products dùng `seller_id`, `image_urls`; orders dùng `seller_id`, `transfer_content`. Storage bucket `product-images` cần có policy upload và đọc ảnh phù hợp; chưa xác nhận cấu hình bucket từ ảnh hiện tại.

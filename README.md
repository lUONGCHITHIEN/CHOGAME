# CHỢGAME – Chợ giao dịch tài khoản game

Ứng dụng web Vite + React 18 + Supabase. Trang thành viên dùng chung cho người mua/người bán; trang Admin riêng tại `/admin`.

## Đăng nhập Google (không còn đăng ký riêng)
- Giao diện chỉ có nút **Tiếp tục với Google**.
- Người dùng chọn tài khoản Gmail/Google trong cửa sổ Google.
- Lần đầu đăng nhập, Supabase OAuth tạo Auth user; trigger `chogame_handle_new_user` tự tạo hồ sơ `profiles` với role mặc định `user`.
- Không dùng mật khẩu CHỢGAME và không gửi email confirmation link trong luồng Google OAuth.
- Người dùng quay lại các lần sau bằng cùng Google account.
- Giữ quyền Admin hiện tại: Admin phải đăng nhập bằng đúng Google account đã được cấp `profiles.role='admin'`.

### Cấu hình một lần trong Supabase / Google Cloud
1. Google Cloud Console → Google Auth Platform → Clients → Create OAuth client ID → Web application.
2. Authorized JavaScript origins: `https://chogame.vercel.app`.
3. Authorized redirect URI: sao chép callback URL hiển thị tại Supabase → Authentication → Sign In / Providers → Google.
4. Supabase → Authentication → Sign In / Providers → Google: bật provider, nhập Google Client ID và Client Secret vừa tạo.
5. Supabase → Authentication → URL Configuration: Site URL `https://chogame.vercel.app`; thêm `https://chogame.vercel.app/**` vào Redirect URLs.
6. Lưu cấu hình. Không đưa Client Secret vào GitHub, Vercel frontend variables hoặc cuộc trò chuyện.

Lưu ý: Google OAuth cần Client ID và Client Secret của ứng dụng. Code phía CHỢGAME đã gọi `supabase.auth.signInWithOAuth({provider:'google'})`, nhưng provider vẫn sẽ báo lỗi cho đến khi hoàn tất cấu hình trên.

## Triển khai Vercel
- Framework: Vite
- Root directory: `./`
- Build command: `npm run build`
- Output directory: `dist`

Production environment variables:
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_PUBLISHABLE_KEY` (ưu tiên), hoặc `VITE_SUPABASE_ANON_KEY`.

Chỉ publishable/anon key được đặt ở frontend; không đưa secret/service-role key vào biến `VITE_*`.

## Luồng ứng dụng
- Một tài khoản có thể vừa mua vừa bán.
- Đăng bán: tên game, mô tả, giá nguyên VND, 5–10 ảnh JPG/PNG/WEBP, tối đa 10 MB/ảnh.
- Tin mới/tin đã sửa chờ Admin duyệt.
- Người mua và người bán xác nhận bàn giao ở trang Đơn hàng.
- Admin riêng: duyệt tin, quản lý thành viên, đơn hàng, yêu cầu nạp/rút và sổ ví.
- Trang Admin chỉ cho tài khoản có role Admin trong database.

## Thanh toán
- Hệ thống mã đơn dạng `MD000001`, mã phiếu nạp riêng `CGN...`.
- Webhook SePay đã được tạo, xác thực API Key và chỉ khớp giao dịch khi đúng tài khoản, mã nạp, số tiền và chưa được xử lý trước đó.
- Chưa bật nhận tiền thật: `wallet_enabled=false`, `deposits_enabled=false`, `withdrawals_enabled=false`.
- Cần cấu hình Google OAuth riêng với tích hợp tiền thật; nạp/rút ngân hàng chỉ được bật sau khi hoàn tất cấu hình và thử nghiệm đối tác.

## Kiểm tra build
```bash
npm install
npm run build
```
Build marker: `CHOGAME_CAPACITOR_NATIVE_V61_20261225`.

## Native Android / iOS app (Capacitor 8)

CHỢGAME now includes a Capacitor wrapper and native Google OAuth callback handling. See [NATIVE-APP-SETUP.md](./NATIVE-APP-SETUP.md) for Android/iOS setup, Supabase deep links, push prerequisites, and the store-review blockers. The native folders are generated locally with `npm run cap:add:android` and `npm run cap:add:ios`; do not hand-create them.

The native app is not yet store-ready. Game-account transactions and the current bank-transfer wallet flow require policy review before any Google Play/App Store submission. Native push also needs Firebase/APNs credentials and a token-delivery backend.

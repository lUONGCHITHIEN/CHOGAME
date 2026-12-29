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

## Thanh toán và ví (quy trình thủ công)
- Hệ thống mã đơn dạng `MD000001`, mã phiếu nạp riêng `CGN...`, mã yêu cầu rút `CGR...`.
- **Nạp ví:** Admin cấu hình một tài khoản nhận tiền đang sử dụng tại mục cấu hình thanh toán. Mỗi phiếu tạo QR VietQR và nội dung chuyển khoản riêng; thành viên chuyển khoản đúng thông tin, tải biên lai lên, báo đã chuyển. Admin chỉ xác nhận cộng ví sau khi đối chiếu tiền thực nhận trên ngân hàng/sao kê.
- **Thay tài khoản nhận:** Admin có thể sửa mã ngân hàng, số tài khoản và tên chủ tài khoản trực tiếp trong Admin, không cần sửa mã nguồn. Thông tin mới chỉ áp dụng với phiếu nạp tạo sau khi lưu; phiếu cũ giữ nguyên bản chụp thông tin ngân hàng đã ghi trên phiếu.
- **Rút ví:** Thành viên lưu ngân hàng nhận trong hồ sơ và gửi yêu cầu rút. Số tiền chuyển sang trạng thái chờ rút. Admin duyệt, thực hiện chuyển khoản thật bên ngoài CHỢGAME, nhập mã giao dịch và tải chứng từ trước khi xác nhận đã trả. Nếu từ chối, tiền được hoàn về số dư khả dụng.
- Admin lưu tài khoản nhận doanh thu sàn ở trường riêng; tài khoản này khác với tài khoản nhận nạp của thành viên và khác với ngân hàng rút của từng thành viên.
- **Trạng thái live hiện tại:** `wallet_enabled=true`, `deposits_enabled=false`, `withdrawals_enabled=false`, `deposit_provider=manual`, `payout_provider=manual`. Vì hai cờ nạp/rút đang OFF, thành viên chưa thể tạo yêu cầu tiền thật mới; không tự bật khi chưa đủ điều kiện.
- SePay Edge Function v3 còn được triển khai như tích hợp tương lai, không phải phương thức nạp đang dùng. Không tự đổi provider sang SePay.
- Không sử dụng tài khoản ngân hàng của người khác để che giấu chủ thể nhận tiền hoặc né tránh nghĩa vụ pháp lý/ngân hàng. Tài khoản thay thế phải có sự đồng ý, ủy quyền và phù hợp với cấu trúc vận hành đã được ngân hàng/pháp luật chấp thuận.
- Nạp/rút tiền thật và hoạt động sàn chỉ được mở sau khi hoàn tất rà soát pháp lý, tính hợp lệ của từng loại hàng hóa/tài khoản game, điều kiện vận hành sàn, ngân hàng/đối tác và kiểm thử đối soát.

## Kiểm tra build
```bash
npm install
npm run build
```
Build marker: `CHOGAME_CAPACITOR_NATIVE_V61_20261225`.

## Native Android / iOS app (Capacitor 8)

CHỢGAME now includes a Capacitor wrapper and native Google OAuth callback handling. See [NATIVE-APP-SETUP.md](./NATIVE-APP-SETUP.md) for Android/iOS setup, Supabase deep links, push prerequisites, and the store-review blockers. The native folders are generated locally with `npm run cap:add:android` and `npm run cap:add:ios`; do not hand-create them.

The native app is not yet store-ready. Game-account transactions and the current bank-transfer wallet flow require policy review before any Google Play/App Store submission. Native push also needs Firebase/APNs credentials and a token-delivery backend.

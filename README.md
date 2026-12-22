# CHỢGAME – Chợ giao dịch tài khoản game

Ứng dụng web Vite + React 18 + Supabase. Trang thành viên dùng chung cho người mua/người bán; trang Admin được tách riêng ở `/admin`.

## Triển khai Vercel

- Framework preset: Vite
- Root directory: `./`
- Build command: `npm run build`
- Output directory: `dist`

Biến môi trường Production cần có:
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_PUBLISHABLE_KEY` (ưu tiên), hoặc `VITE_SUPABASE_ANON_KEY` (legacy).

Chỉ đặt publishable/anon key trong biến `VITE_*`. Không bao giờ đặt secret/service-role key trong mã frontend hoặc commit vào GitHub.

## Luồng ứng dụng

- Một tài khoản thành viên có thể vừa mua vừa bán.
- Đăng bán: tên game, mô tả, giá nguyên VND, 5–10 ảnh JPG/PNG/WEBP (tối đa 10 MB/ảnh).
- Tin mới hoặc tin đã sửa chuyển về chờ kiểm duyệt; chỉ tin được duyệt mới xuất hiện công khai.
- Người bán được sửa/ẩn/đăng lại tin của chính mình. Tin đã bán không thể tự mở lại.
- Người mua và người bán xác nhận bàn giao trong trang Đơn hàng.
- Admin duyệt tin, xem hồ sơ thành viên, xem đơn hàng và mã giao dịch, xem yêu cầu nạp/rút, hoàn tiền và ghi có phần người bán vào sổ ví sau khi hai bên xác nhận.
- Trang Admin chỉ cho tài khoản có `profiles.role = 'admin'`; thành viên thường vào `/admin` sẽ bị chuyển về trang thành viên.
- Danh sách rút ở Admin tự làm mới mỗi 15 giây và báo yêu cầu mới ngay trên bảng điều khiển.

## Các migration đã áp dụng trên Supabase CHOGAME

1. `chogame_wallet_escrow_20261222` – ví, sổ cái, nạp/rút, escrow, phí.
2. `chogame_marketplace_security_storage_20261222` – bucket ảnh và chính sách sở hữu dữ liệu.
3. `chogame_prevent_double_sale_20261222` – khóa bán trùng, hoàn đơn đưa tin về kiểm duyệt.
4. `chogame_optimize_rls_policies_20261222` – tối ưu RLS.
5. `chogame_validate_product_images_20261222` – bắt buộc 5–10 ảnh.
6. `chogame_profile_signup_and_trigger_acl` – tự tạo hồ sơ thành viên khi đăng ký.
7. `chogame_restrict_product_direct_updates` – người bán sửa qua RPC kiểm quyền.
8. `chogame_minimum_table_grants` – quyền tối thiểu cho client.
9. `chogame_integer_vnd_prices` – giá bán phải là số nguyên VND.
10. `chogame_admin_member_directory` – Admin xem danh sách thành viên.
11. `chogame_activate_member_profile_after_email_confirm` – trạng thái thành viên chờ xác nhận email.
12. `chogame_dynamic_qr_withdrawal_notices_sepay` – mã nạp/rút riêng, danh sách Admin có thông tin người dùng, lưu giao dịch ngân hàng SePay và xử lý webhook idempotent.
13. `chogame_snapshot_deposit_bank_member_confirmation` – lưu snapshot ngân hàng vào từng phiếu nạp và hiển thị trạng thái xác nhận Gmail.
14. `chogame_order_reference_memo` – tự tạo mã đơn `MD000001`.
15. `chogame_order_memo_include_seller_name` – thêm tên game và tên người bán vào chuỗi tra cứu đơn dạng `MD000001-TEN-GAME-NG-BAN-TEN`.

## Nạp tiền QR động qua SePay

Đã triển khai Edge Function:
`https://ifjicfjtvcebvdhgmuku.supabase.co/functions/v1/chogame-sepay-webhook`

Webhook nhận API Key theo header `Authorization: Apikey <API_KEY>`. Function đọc Supabase secret key từ runtime và chỉ ghi có ví khi:
- Giao dịch là tiền vào.
- Đúng tài khoản nhận đã cấu hình.
- Nội dung có mã phiếu nạp `CGN...`.
- Số tiền trùng chính xác với phiếu đang chờ.
- Mã giao dịch ngân hàng chưa được xử lý trước đó.

Giao dịch sai mã/sai số tiền được ghi vào hàng đợi đối soát; không tự cộng ví. QR hiển thị theo từng phiếu với số tiền và nội dung đã điền trước. Khi mua qua ví, mỗi đơn có mã riêng dạng `MD000001` và chuỗi tra cứu dạng `MD000001-TEN-GAME-SLRxxxxxx`; Admin xem được tên game, người mua, người bán, Gmail và trạng thái giữ tiền.

Để bật nạp tự động:
1. Tạo tài khoản SePay và liên kết chính tài khoản MB Bank nhận tiền. Theo tài liệu SePay, MB Bank hỗ trợ kết nối cá nhân Online, nhận tiền và webhook; tài khoản chỉ dùng QR NAPAS tĩnh thì không phát webhook.
2. Cấu hình cấu trúc mã thanh toán với tiền tố `CGN`.
3. Tạo webhook sự kiện **Có tiền vào**, chọn tài khoản MB Bank đã liên kết, định dạng JSON và xác thực API Key.
4. Dán URL webhook ở trên vào SePay.
5. Trong Supabase Dashboard → Edge Functions → Secrets, thêm key `SEPAY_WEBHOOK_API_KEY` với chính API Key đã tạo trong SePay.
6. Gửi thử webhook từ SePay rồi kiểm tra nhật ký. Sau đó thực hiện một giao dịch nhỏ thực tế và xác nhận ví chỉ cộng đúng một lần.

**Không bật `deposits_enabled` trước khi hoàn tất tất cả bước trên.** Hiện trạng Production vẫn `deposits_enabled=false`, `wallet_enabled=false`, `withdrawals_enabled=false`.

## Rút tiền và escrow

- Thành viên phải lưu ngân hàng, số tài khoản, chủ tài khoản trong Hồ sơ.
- Khi rút (sau khi đối tác chi trả được cấu hình), hệ thống giữ số dư và tạo mã yêu cầu. Admin nhận thông tin Gmail, tên, điện thoại, ngân hàng, số tài khoản, chủ tài khoản và số tiền ở trang Rút tiền.
- Hiện thông báo rút được hiển thị trong Admin và tự làm mới mỗi 15 giây; chưa có email/SMS.
- Xác nhận “đã chuyển” chỉ sau khi có mã chi trả/giao dịch ngân hàng thành công. Muốn chuyển khoản tự động phải tích hợp một đối tác payout hỗ trợ đúng luồng này.
- Admin giải ngân escrow hiện ghi có vào **sổ ví nội bộ**, chưa phải chuyển tiền ngân hàng.

## Điều kiện tiền thật

Tiền thật vẫn khóa mặc định. QR tự sinh chỉ là yêu cầu chuyển khoản có mã; nó không biến tài khoản cá nhân thành ví điện tử hoặc đơn vị lưu ký escrow. Trước khi giữ tiền người mua và chi trả người bán, CHỢGAME cần thỏa thuận với đối tác thanh toán phù hợp, được phép hỗ trợ đúng luồng marketplace/hold/payout, và kiểm thử đối soát hai chiều.

## Kiểm tra build

```bash
npm install
npm run build
```

Build marker: `CHOGAME_MARKETPLACE_V11_20261222`.

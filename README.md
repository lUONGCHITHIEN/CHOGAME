# CHỢGAME – bản triển khai đầy đủ (Vite + React + Supabase)

## Cấu trúc
- `index.html` – entry point, có thẻ kiểm tra phiên bản.
- `src/main.jsx` – ứng dụng chính, bao gồm route `/admin`.
- `src/style.css` – giao diện.
- `package.json` – dependencies và lệnh build.
- `vercel.json` – rewrite để các đường dẫn SPA như `/admin` trả về `index.html`.
- `.env.example` – tên biến môi trường cần cấu hình.

## Cài đặt / triển khai
1. Thay toàn bộ nội dung repository bằng đúng các file trong thư mục này (không lồng thêm một thư mục `CHOGAME-FULL-FIX`).
2. Trên Vercel: Framework `Vite`, Root Directory `./`, Build Command `npm run build`, Output Directory `dist`.
3. Trong Vercel Environment Variables cấu hình `VITE_SUPABASE_URL` và `VITE_SUPABASE_ANON_KEY` (hoặc `VITE_SUPABASE_PUBLISHABLE_KEY`). Chỉ dùng publishable/anon key ở frontend. Tuyệt đối không đưa Secret/service_role key vào biến `VITE_*`.
4. Push lên branch `main`, đợi deployment Ready.
5. Mở `https://chogame.vercel.app/admin`, chạy `Ctrl+F5`. Console kiểm tra:
   `document.querySelector('meta[name="chogame-version"]')?.content`
   Kết quả phải là `CHOGAME_ADMIN_ROUTE_20261222_V2`.

## Quyền admin
Giao diện admin chỉ cho phép tài khoản có `profiles.role = 'admin'`. Đăng nhập bằng tài khoản đã được cấp quyền. Không tự cấp role qua giao diện người dùng.

## Lưu ý quan trọng
- Build thành công không đồng nghĩa đã kết nối đúng Supabase/RLS.
- Admin cần các policy RLS cho phép admin đọc/cập nhật các bảng `profiles`, `products`, `orders`, `transactions`.
- Giao diện cập nhật trạng thái đơn/giao dịch không tự xác nhận tiền ngân hàng, không giữ hộ tiền, không tự hoàn tiền hoặc chuyển tiền thật.
- Không chạy file `schema.sql` cũ lên dự án Supabase hiện tại nếu chưa đối chiếu cấu trúc bảng. Bộ này không yêu cầu chạy lại schema.

## Ví, nạp/rút và quyết toán đơn hàng

Ứng dụng đang dùng entry point `/main.jsx` (file ở thư mục gốc). Không chuyển entry về `/src/main.jsx`.

Migration bổ sung nằm tại:
`supabase/migrations/202612220001_wallet_escrow.sql`

Trước khi dùng phần ví:
1. Sao lưu Supabase, sau đó chạy migration trên bằng Supabase SQL Editor.
2. Kiểm tra RLS và các RPC được tạo thành công.
3. Kết nối đối tác ngân hàng/thanh toán/chi trả có phạm vi dịch vụ phù hợp và ký hợp đồng cần thiết.
4. Tích hợp server-side checkout/QR, webhook đối soát tiền vào và payout webhook/transaction reference.
5. Chỉ sau khi kiểm thử end-to-end mới bật các cờ `wallet_enabled`, `deposits_enabled`, `withdrawals_enabled` trong `chogame_platform_settings`.

Mặc định cả ba cờ trên đều `false`. Khi chưa có đối tác, nạp/rút và thanh toán qua ví sẽ bị từ chối một cách an toàn. Không dùng QR tài khoản cá nhân làm ví lưu trữ/giữ hộ. Không xác nhận nạp chỉ dựa vào ảnh chụp biên lai.

### Quy tắc số tiền
- Nạp/rút: nhận số nguyên VND lớn hơn 0, không đặt hạn mức tối thiểu/tối đa cố định; rút không vượt số dư khả dụng.
- Mua sản phẩm: trừ đủ 100% giá niêm yết trong một giao dịch nguyên tử; số dư thiếu thì không tạo đơn.
- Phí sàn được khóa theo tỷ lệ tại thời điểm thanh toán; đổi tỷ lệ chỉ áp dụng đơn mới.
- Tiền mua nằm trong số dư đang giữ của đơn. Người mua và người bán đều xác nhận bàn giao; Admin mới được quyết toán.
- Admin quyết toán ghi có phần người bán vào sổ ví và ghi nhận phí sàn. Lệnh rút của người bán chỉ hoàn tất khi đối tác xác nhận chi trả.

Các RPC chính:
- `chogame_purchase_product`
- `chogame_confirm_order_handover`
- `chogame_admin_release_escrow`
- `chogame_admin_refund_escrow`
- `chogame_request_deposit`
- `chogame_admin_confirm_deposit`
- `chogame_request_withdrawal`
- `chogame_admin_complete_withdrawal`
- `chogame_admin_set_commission`

Các số dư chỉ được thay đổi qua RPC phía database; client không có quyền ghi trực tiếp vào bảng ví hoặc sổ cái.

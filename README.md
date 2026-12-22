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

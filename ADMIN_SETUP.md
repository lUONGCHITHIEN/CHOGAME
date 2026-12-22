# Thiết lập trang quản trị CHỢGAME

## Có trong bản cập nhật
- Thêm khu vực Quản trị chỉ hiển thị khi `profiles.role = 'admin'`.
- Tổng quan số hồ sơ, sản phẩm, đơn hàng và giao dịch (tối đa 500 dòng mỗi bảng).
- Danh sách thành viên; duyệt/từ chối sản phẩm; cập nhật trạng thái đơn hàng và giao dịch.
- Không hiển thị mật khẩu Gmail, OTP hoặc khóa bí mật.

## Cần làm trước khi dùng
1. Sao lưu database Supabase.
2. Kiểm tra bảng `profiles` có cột `role`, và hàm `public.is_admin()` đã tồn tại.
3. Chạy `admin_migration.sql` trong Supabase SQL Editor. Migration này thêm chốt chống người dùng tự đổi role và policy cho admin đọc hồ sơ.
4. Cấp `role = 'admin'` cho đúng tài khoản quản trị bằng thao tác quản trị an toàn trong Supabase. Không tự cấp quyền bằng giao diện người dùng; không chia sẻ Service Role Key.
5. Đăng nhập lại ứng dụng. Nút Quản trị sẽ xuất hiện nếu hồ sơ được cấp role admin.

## Giới hạn cần biết
- Giao diện không thay thế RLS. Nếu policy admin của `products`, `orders`, `transactions` chưa có hoặc sai, thao tác sẽ bị Supabase từ chối.
- Danh sách thành viên hiện hiển thị hồ sơ và UUID; không truy cập `auth.users` để lấy email vì việc đó cần backend đặc quyền riêng.
- Cập nhật trạng thái giao dịch/đơn hàng chỉ ghi dữ liệu trong database. Nó KHÔNG xác nhận tiền ngân hàng, không thu/giữ tiền, không hoàn tiền và không chuyển khoản cho người bán.
- Chưa tích hợp cổng thanh toán, đối soát ngân hàng hoặc hệ thống chi trả.

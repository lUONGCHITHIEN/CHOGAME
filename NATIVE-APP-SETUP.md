# CHỢGAME – Chuẩn bị ứng dụng Android và iPhone

## Trạng thái hiện tại

- Mã web Vite + React hiện tại được tái sử dụng bằng Capacitor 8.
- Bundle ID / Android application ID đã chọn: `vn.chogame.app`. Kiểm tra tính khả dụng trước khi đăng ký trên các cửa hàng; sau khi phát hành không nên đổi ID.
- `capacitor.config.ts` trỏ ứng dụng tới thư mục build `dist`.
- Luồng đăng nhập Google đã có xử lý callback native bằng custom URL scheme và PKCE.
- Đã thêm Capacitor App, Browser và Push Notifications plugins.
- Các thư mục native `android/` và `ios/` chưa được sinh ra, ký số hoặc build thành APK/AAB/IPA trong môi trường này.
- Push notification native chưa hoạt động: mã web hiện tại dùng Web Push/VAPID cho trình duyệt; app native cần Firebase Cloud Messaging, APNs và backend gửi token native riêng.

## Môi trường cần chuẩn bị

### Android (có thể làm trên Windows)

- Node.js 22 trở lên.
- Android Studio 2025.2.1 trở lên, Android SDK và JDK 21.
- Từ ngày 31/08/2026, app mới và bản cập nhật mới gửi Google Play phải target Android 16 / API 36 trở lên. Sau khi sinh project, kiểm tra `targetSdk` và nâng nếu template không đặt ở mức 36.

Trong thư mục dự án:

```bash
npm install
npm run cap:add:android
npm run cap:open:android
```

Các lần cập nhật mã web/native tiếp theo:

```bash
npm run cap:sync
```

Trong Android Studio, chọn thiết bị thật hoặc emulator rồi Run. Để thử nghiệm riêng có thể build APK debug. Bản phát hành Play Store cần AAB release đã ký bằng upload key/release key của chủ tài khoản.

### iPhone (bắt buộc cần macOS để build tại máy)

- Mac có Xcode 26 trở lên và Xcode Command Line Tools.
- Apple Developer account để ký và đưa lên TestFlight/App Store.
- Capacitor 8 hỗ trợ iOS 15 trở lên.

Trong thư mục dự án trên Mac:

```bash
npm install
npm run cap:add:ios
npm run cap:open:ios
```

Trong Xcode, chọn Team, Bundle Identifier `vn.chogame.app`, thiết bị đích và ký ứng dụng. Archive/TestFlight/App Store phải được tạo từ Xcode trên macOS. Windows không thể tự build và ký IPA bằng Xcode.

## Google OAuth native – Supabase

Luồng web tiếp tục dùng redirect URL website. Luồng native mở phiên Google bằng Browser plugin rồi quay về:

`vn.chogame.app://auth/callback`

Cần cấu hình một lần:

1. Sinh thư mục native bằng `npm run cap:add:android` và `npm run cap:add:ios`.
2. Android: kiểm tra `android/app/src/main/res/values/strings.xml`; `custom_url_scheme` phải là `vn.chogame.app`.
3. iOS: trong `ios/App/App/Info.plist`, đăng ký URL Type với `CFBundleURLSchemes = vn.chogame.app`.
4. Supabase Dashboard → Authentication → URL Configuration → Redirect URLs: thêm `vn.chogame.app://auth/callback`.
5. Giữ nguyên Google OAuth Authorized Redirect URI trỏ về callback Supabase hiện hữu. Không thay nó bằng custom scheme.
6. Test trên thiết bị thật: đăng nhập Google, đóng app rồi mở lại, đăng xuất/đăng nhập lần nữa và xác nhận phiên vẫn còn.

Không đưa Google Client Secret, Supabase service-role key, keystore, Apple private key, APNs key hoặc Firebase service-account key vào GitHub hay biến `VITE_*`.

## Native Push Notifications

Plugin đã được thêm vào dự án nhưng chưa kết nối hoàn chỉnh. Cần làm tiếp trước khi tuyên bố app có push native:

- Tạo Firebase project và Android app có application ID `vn.chogame.app`; thêm `google-services.json` vào `android/app/`.
- Tạo iOS app trong Firebase cùng Bundle ID; cấu hình APNs Authentication Key và bật Push Notifications capability trong Xcode.
- Gọi `PushNotifications.register()` sau khi người dùng đồng ý; gửi FCM token cùng platform và user ID về Supabase qua endpoint/RPC được kiểm soát.
- Thêm bảng lưu token native; cập nhật Edge Function `chogame-push` để gửi FCM HTTP v1. Edge Function hiện gửi Web Push qua VAPID, chưa gửi FCM.
- Thử nghiệm token mới, đăng xuất/đổi tài khoản, thu hồi token, notification tap và deep link.

Không yêu cầu người dùng cấp quyền push ngay khi mở app; chỉ hỏi khi họ bật thông báo.

## Rà soát chính sách trước khi gửi cửa hàng

**Chưa nên nộp bản hiện tại lên Google Play hoặc App Store.** Hai vấn đề lớn cần xử lý trước:

### 1. Giao dịch tài khoản game và thanh toán

CHỢGAME cho phép mua/bán tài khoản game, có số dư ví, nạp tiền và chuyển khoản ngân hàng. Đây là luồng có rủi ro chính sách cao:

- Google Play yêu cầu Play Billing cho hàng hóa/dịch vụ số được mua trong app, trừ trường hợp ngoại lệ hoặc chương trình thay thế được Google cho phép. Việc dùng chuyển khoản ngân hàng trong app để mua một tài khoản số không được mặc nhiên coi là ngoại lệ.
- Apple yêu cầu In-App Purchase khi người dùng mua hàng hóa số được tiêu thụ/dùng trong app. Ngoại lệ thanh toán khác áp dụng cho một số loại dịch vụ/hàng hóa cụ thể, không khớp rõ ràng với việc mua bán tài khoản game.
- Không nên chỉ đổi tên nút hay ẩn dòng “thanh toán” để né chính sách. Cần xác định rõ mô hình giao dịch được phép, phương án thanh toán phù hợp từng storefront và hỏi trước bộ phận review nếu còn mơ hồ.

### 2. Quyền của nhà phát hành game và nội dung bên thứ ba

- Kiểm tra điều khoản của từng game có cho phép chuyển nhượng tài khoản hay không. Không đưa vào sàn tài khoản mà chủ game cấm mua bán/chuyển nhượng.
- Chỉ dùng logo, ảnh quảng cáo, ảnh game và nhãn hiệu mà CHỢGAME có quyền sử dụng hoặc có căn cứ cho phép. Cần lưu bằng chứng cho phép nếu cửa hàng yêu cầu.

### 3. Nội dung do thành viên đăng và chat

App có tin đăng, hình ảnh và tin nhắn do thành viên tạo. Trước khi phát hành cần có điều khoản sử dụng, lọc nội dung, cơ chế báo cáo tin/người dùng, chặn người dùng và quy trình xử lý báo cáo rõ ràng. Duyệt tin trước khi đăng là một lớp kiểm soát tốt nhưng chưa thay thế các chức năng báo cáo/chặn theo yêu cầu UGC.

### 4. Tài khoản và quyền riêng tư

Rà soát mã hiện tại cho thấy chưa thấy tính năng người dùng tự yêu cầu xóa tài khoản và chưa thấy trang Privacy Policy công khai được nối trong app. Cần bổ sung:

- Privacy Policy công khai, mô tả thông tin Gmail, hồ sơ, số điện thoại, thông tin ngân hàng, tin nhắn, ảnh sản phẩm, dữ liệu giao dịch, thời hạn lưu trữ và bên xử lý dữ liệu.
- Lối yêu cầu xóa tài khoản ngay trong app và URL xóa tài khoản trên website; phải xử lý dữ liệu cá nhân tương ứng, đồng thời nêu rõ hồ sơ giao dịch nào phải lưu theo quy định.
- Data Safety (Google Play) và App Privacy (Apple) khai đúng với dữ liệu thực tế và SDK đang dùng.
- Apple yêu cầu Sign in with Apple tương đương khi dùng Google làm đăng nhập chính, trừ trường hợp được miễn. Luồng Google hiện có chưa thay thế yêu cầu này.
- Cung cấp tài khoản demo cho reviewer và đảm bảo backend hoạt động trong quá trình review.

### 5. App phải có trải nghiệm ứng dụng thực sự

Apple Guideline 4.2 cảnh báo ứng dụng chỉ đóng gói lại một website có thể bị từ chối. Native deep link đã được thêm; push native, xử lý chia sẻ/liên kết, màn hình lỗi/mất mạng và kiểm tra giao dịch trên thiết bị thật vẫn cần hoàn thiện.

## Phí tài khoản nhà phát triển (chưa bao gồm thuế/biến động theo quốc gia)

- Google Play Console: 25 USD, thanh toán một lần.
- Apple Developer Program: 99 USD mỗi năm.

Không cần mua hai tài khoản này chỉ để hoàn thiện bộ khung hoặc chạy thử ứng dụng local. Chỉ đăng ký khi đã sẵn sàng thử nghiệm/phát hành.

## Nguồn chính sách và kỹ thuật chính thức

- Capacitor: https://capacitorjs.com/docs/getting-started
- Capacitor Android: https://capacitorjs.com/docs/android
- Capacitor iOS: https://capacitorjs.com/docs/ios
- Supabase native deep links: https://supabase.com/docs/guides/auth/native-mobile-deep-linking
- Google Play Payments: https://support.google.com/googleplay/android-developer/answer/10281818
- Google Play UGC: https://support.google.com/googleplay/android-developer/answer/9876937
- Google Play User Data / deletion: https://support.google.com/googleplay/android-developer/answer/10144311
- Apple App Review Guidelines: https://developer.apple.com/app-store/review/guidelines/
- Apple account deletion: https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion/

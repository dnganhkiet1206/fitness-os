# Apple Developer Program — tính năng nào cần membership trả phí

Audit của E theo chỉ thị #527 6093754296, trên HEAD `8c71699b`. Nguồn là bảng chính thức
"Supported capabilities (iOS)" (developer.apple.com/help/account/reference/supported-capabilities-ios),
đọc ngày 10/10/2026. Bảng có ba cột:

- **ADP:** Apple Developer Program, $99/năm.
- **ADEP:** Enterprise.
- **Apple Developer:** tài khoản miễn phí / Personal Team. Apple ghi rõ cột này *"can't distribute apps"*.

Cấu hình đối chiếu: `project.yml`, `ASCND/ASCND.entitlements`, `ASCNDWidgets/ASCNDWidgets.entitlements`.

## Bảng tính năng

Cột (a) là chạy trên simulator, (b) là chạy trên máy thật với Personal Team miễn phí, (c) là cần ADP.

| Tính năng | Capability / entitlement trong repo | (a) | (b) | (c) | Điểm vào UI | Trạng thái native |
|---|---|---|---|---|---|---|
| Đăng nhập / đăng ký / quên mật khẩu bằng email | không | ✅ | ✅ | — | `AuthView` | bật |
| **Sign in with Apple** | `com.apple.developer.applesignin` (**chưa khai** trong `project.yml`) | ❌ | ❌ | **✅ chỉ ADP**[^1] | nút dưới form ở `AuthView` | **ẩn**: cờ `ASCNDSignInWithApple` = `NO` |
| Apple Health: đọc sinh trắc / bước / giấc ngủ, ghi ngược buổi tập | `com.apple.developer.healthkit` | 🟡 không có dữ liệu cảm biến thật | ✅ HealthKit có ở cột Apple Developer | — | Today (`HealthSyncCard`), Trợ lý, Sinh trắc học | bật |
| Widget màn hình chính, dữ liệu dùng chung qua App Group | `com.apple.security.application-groups` (app + widget) | ✅ | ✅ App groups có ở cột Apple Developer | — | widget hệ thống | bật |
| Live Activity / Dynamic Island quãng nghỉ | không (`NSSupportsLiveActivities`, không dùng push update) | ✅ | ✅ | — | màn tập | bật |
| Nhắc nhở cục bộ | không (`UNUserNotificationCenter` cục bộ, không dùng push) | ✅ | ✅ | — | Cài đặt → Nhắc nhở | bật |
| Ảnh tiến trình: chụp bằng camera | không (`NSCameraUsageDescription`) | ❌ simulator không có camera | ✅ | — | Trợ lý → Ảnh tiến trình | bật; chọn ảnh từ thư viện chạy được cả (a) |
| Deep link `ascnd://` (email xác nhận / đặt lại mật khẩu) | không (URL scheme) | ✅ | ✅ | — | — | bật |
| Phát hành TestFlight / App Store | — | — | ❌ | **✅ chỉ ADP** | — | ngoài app |

[^1]: Bảng của Apple: Sign in with Apple chỉ có ở cột ADP, không có ở ADEP và cột Apple Developer.

Không dùng: Push notifications, Time Sensitive Notifications, Associated domains, iCloud, Apple Pay, WeatherKit. Theo bảng, các mục này đều cần ADP. Repo không khai entitlement nào trong số đó.

**In-App Purchase (17/11, nhánh `agent/c/storekit-purchase`):** app đã có code StoreKit 2 + màn paywall, nhưng chưa bán được — cần ADP, product trong App Store Connect, deploy `verify-purchase` / `store-webhook`, và quyết định sản phẩm (quyền lợi, giá, chu kỳ). Khi chưa đủ điều kiện, màn paywall hiện "chưa mở bán" và không có nút mua nào chạy (cùng lý do như nút Sign in with Apple: không hứa sai). IAP không cần entitlement riêng.

**Kết luận:** chỉ một tính năng người dùng bị chặn bởi membership là nút Sign in with Apple. Mọi tính năng
khác chạy được với Personal Team miễn phí, nên **không ẩn**.

## Sign in with Apple — cách đang ẩn và cách bật

- **Cơ chế ẩn:**
  - `AppleFeatureGates.signInWithApple(info:)` (Core) đọc khoá Info.plist `ASCNDSignInWithApple`.
  - Khoá này lấy giá trị từ build setting `ASCND_SIGN_IN_WITH_APPLE`, mặc định `"NO"` trong `project.yml`.
  - Nút chỉ hiện khi giá trị rõ ràng là `YES` / `true` / `1`.
  - Test: `AppleFeatureGatesTests`.
- **Khi đã có ADP:**
  1. Đặt `ASCND_SIGN_IN_WITH_APPLE: "YES"` trong `project.yml`.
  2. Thêm entitlement `com.apple.developer.applesignin: [Default]` cho target `ASCND`.
  3. Bật capability cho App ID `com.ascnd.fitnessos` (và `.dev`) trên developer.apple.com.
  4. Đăng nhập email vẫn giữ nguyên.
- **Lý do không để nút hiện khi chưa đủ điều kiện:** thiếu entitlement thì `ASAuthorizationController`
  trả lỗi ngay. Nút hiện ra mà bấm không chạy là lời hứa sai với người dùng.

## PENDING — chưa xác minh được, cần thử trên máy / Kiệt duyệt

1. **`DEVELOPMENT_TEAM: Z54JL44R9Z`** cứng trong `project.yml`. Ký bằng Personal Team khác phải đổi team.
   Bundle ID `com.ascnd.fitnessos.dev` / `.dev.widgets` và App Group `group.com.ascnd.fitnessos` phải đăng ký
   được dưới team ấy. Nếu một team khác đã giữ các ID này thì có thể phải đổi hậu tố. Chưa thử trên máy:
   **PENDING**.
2. **Giới hạn của Personal Team** (hạn profile, số app / App ID): chưa đối chiếu nguồn chính thức trong
   lượt này. **PENDING**, không dựa vào để ẩn tính năng nào.
3. **HealthKit trên simulator:** chỉ ghi "không có dữ liệu cảm biến thật". Hành vi chi tiết chưa thử ở lượt này.

## Checklist trước khi phát hành (bắt buộc)

- [x] ~~**Tắt chế độ test linh vật:** đổi `CommunityMascots.testUnlockAll` thành `false`.~~ **27/12/2026:** cờ tự tắt ở
  bản Release (`#if DEBUG`), không còn phải lật tay. Bản Debug vẫn mở mọi linh vật như Kiệt quyết (#527 6093754296).
- [ ] **Sign in with Apple:** ~~bật theo mục trên nếu bản phát hành có nút này (RN có nút).~~ **27/12/2026: bắt buộc** khi
  bản phát hành có nút Google (đang bật): App Store Review 4.8 đòi một cách đăng nhập tương đương, giữ kín email. Hoặc bật
  Apple, hoặc đặt `ASCND_SIGN_IN_WITH_GOOGLE: "NO"`.
- [x] **Xin phép trước khi gửi dữ liệu cho AI:** App Store Review 5.1.2(i) đòi nói rõ và xin phép trước khi chia sẻ dữ liệu cá
  nhân với AI của bên thứ ba. ~~Hiện chỉ có chữ trong trang Pháp lý, chưa có bước đồng ý. Cần mock + Kiệt duyệt.~~
  **27/12/2026:** hỏi một lần ở lần đầu dùng AI (`AIConsent`), tắt được trong Cài đặt › Dữ liệu AI. Đổi loại dữ liệu gửi hay
  đổi nhà cung cấp thì tăng `AIConsent.version` và sửa `AIDataSentList`.
- [ ] **Khoá Gemini trả phí:** với khoá miễn phí đang dùng, điều khoản của Google cho người của họ đọc dữ liệu gửi lên, và yêu
  cầu không gửi thông tin cá nhân. Phải đổi sang khoá trả phí trước khi có người dùng thật.
- [ ] **Email hỗ trợ:** `legal-content.json` còn chữ "[email hỗ trợ]" (hiện ra trong app), `apps/site/site.config.json` còn
  `supportEmail`, `operatorName` trống và `draft: true`.
- [ ] **Màn Gói:** bản Release tự giấu thẻ Gói khi chưa có product (27/12). Muốn bán: tạo product, deploy
  `verify-purchase` / `store-webhook`, Kiệt chốt giá.
- [ ] **Ký và phát hành:** cần ADP (TestFlight / App Store).

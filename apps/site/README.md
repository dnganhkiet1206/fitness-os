# Trang hỗ trợ ASCND (tĩnh)

Site tĩnh cho những gì App Store và luồng tài khoản cần (#527, 23/10/2026), cộng landing ở trang gốc (Kiệt yêu cầu 23/10). Không blog, không đo lường, không thu email; app chưa phát hành nên landing chỉ ghi "Sắp có trên App Store".

| Trang | Đường dẫn (en · vi · es) | Vì sao |
|---|---|---|
| Chính sách quyền riêng tư | `/privacy/` · `/vi/privacy/` · `/es/privacy/` | App Store Connect bắt buộc (`TESTFLIGHT-CHECKLIST.md` bước 3–4) |
| Điều khoản sử dụng | `/terms/` … | Đi cùng chính sách; gồm miễn trừ sức khoẻ |
| Dữ liệu và AI | `/ai-data/` … | Cài đặt → nút thông tin; chữ "mỗi tính năng gửi gì" lấy từ `aiconsent.*` của app |
| Giấy phép mã nguồn mở | `/licenses/` … | Cài đặt → nút thông tin → Giấy phép (MIT / BSD / Apache đòi kèm nguyên văn) |
| Landing (trang gốc) | `/` · `/vi/` · `/es/` | Giới thiệu thương hiệu: một rep squat trong studio tối, điện thoại 3D có app bấm được, Koa gánh tạ |
| Trợ giúp và hỗ trợ | `/help/` … | Support URL của App Store |
| Đổi / đặt lại mật khẩu | `/reset-password/` … | Cài đặt → Đổi mật khẩu mở trang này: nhập email, nhận link, chọn mật khẩu mới |
| Xoá tài khoản | `/delete-account/` … | Apple yêu cầu lối xoá tài khoản xem được từ ngoài app |
| Giới thiệu | `/about/` … | Ngắn |

## Build

```sh
node apps/site/build.mjs                              # ra apps/site/dist (không cần npm install)
SITE_URL=http://localhost:4321 node apps/site/build.mjs && python3 -m http.server 4321 --directory apps/site/dist
node apps/site/tools/check.mjs                        # link, ảnh, CSP, ba thứ tiếng; chạy trong cổng native/tools/check.mjs
```

Nguồn dữ liệu — **một nguồn duy nhất cho mỗi thứ**:
- Văn bản pháp lý: `apps/ios/ASCND/Resources/legal-content.json` (app không hiện bản riêng nữa, chỉ dẫn sang web). Sửa luật ở RN `legal-content.ts` rồi chạy `apps/ios/tools/legal-content/gen.mjs`; web tự theo.
- Supabase host + key publishable: `apps/ios/Config/Backend.xcconfig`.
- Giấy phép: `apps/ios/ASCND/Resources/third-party-notices.json` và chữ `licenses.*` trong `Localizable.xcstrings`.
- Logo: đọc từ mã nguồn `ASCNDCore` lúc dựng (`RoomLook.logo`).
- Chữ riêng của site: `content/{en,vi,es}.json`. Tên miền, email hỗ trợ, tên đơn vị vận hành: `site.config.json`.

## Đổi tên miền

Đường dẫn trong trang đều tính từ `siteUrl`, nên đổi miền (vd. `ascnd.pages.dev` → `help.ascnd.app`, hay GitHub Pages `…github.io/fitness-os`) chỉ cần:
1. `siteUrl` trong `site.config.json`;
2. `ASCND_SITE_HOST` trong `apps/ios/Config/Backend.xcconfig` (mọi trang chính sách, giấy phép, trợ giúp và đổi mật khẩu của app chỉ có trên web, nên không được để trống);
3. danh sách Redirect URLs của Supabase Auth (mục dưới).

## Đang chạy ở đâu

**GitHub Pages**, từ 01/01/2027 (Kiệt duyệt): `https://dnganhkiet1206.github.io/fitness-os/`. Đăng bản mới: `sh apps/site/tools/deploy.sh` (dựng, kiểm, đẩy `dist` lên nhánh `gh-pages`); mỗi lần đăng vẫn cần Kiệt duyệt. Pages không đọc `_headers`; CSP nằm sẵn trong thẻ meta. Các nơi khác nếu muốn chuyển:

| Lựa chọn | Địa chỉ | Cần gì | Ghi chú |
|---|---|---|---|
| Cloudflare Pages | `ascnd.pages.dev` | Tài khoản Cloudflare, nối repo; build `node apps/site/build.mjs`, output `apps/site/dist` | Không cần sửa `.github/workflows`; gắn tên miền riêng sau rất dễ |
| Vercel | `ascnd.vercel.app` | Tài khoản Vercel, như trên | Tương tự |
| GitHub Pages | `dnganhkiet1206.github.io/fitness-os` | Repo public (đang public); `tools/deploy.sh` | **Đang dùng**; địa chỉ có đường con `/fitness-os` |

## Đặt lại mật khẩu: cần đổi cấu hình Supabase (production, cần Kiệt duyệt)

App xin link bằng PKCE: mã xác minh nằm **trong app trên iPhone**, nên web không đổi được `?code=` lấy phiên. Trang web xử lý cả hai, nhưng chỉ đặt được mật khẩu trên web khi email mang `token_hash`:

1. **Auth → URL Configuration → Redirect URLs:** thêm `https://<site>/reset-password/` (và `/vi/…`, `/es/…`, hoặc `https://<site>/**`).
2. **Auth → Email Templates → Reset Password:** đổi link thành
   ```
   {{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=recovery
   ```
   (thay cho `{{ .ConfirmationURL }}`). Trang web chỉ gọi `POST /auth/v1/verify` khi người dùng bấm Lưu, nên máy quét link trong hộp thư không làm cháy link.
3. App: `SupabaseAuthAPI.recoveryRedirect` → `https://<site>/reset-password/`; "Mở trong app ASCND" trao `ascnd:///auth?type=recovery&token_hash=…`, app đổi bằng `verifyOTP(tokenHash:type:.recovery)` (làm trong PR nối app).

Link xin từ **web** không cần đổi mẫu email, chỉ cần bước 1. Link xin từ **app**, chưa đổi mẫu email thì vẫn mang `?code=` → trang hiện "Mở link này trên iPhone" + nút mở app (đúng như hôm nay).

| Link mang | Trang làm gì |
|---|---|
| `token_hash` | Form mật khẩu mới → verify → `PUT /auth/v1/user` → đăng xuất phiên web |
| `#access_token` (implicit) | Form, dùng token thẳng |
| `code` (PKCE) | "Mở link này trên iPhone" + nút `ascnd:///auth?type=recovery&code=…` |
| `error_code=otp_expired` … | "Link đã hết hạn" + cách xin link mới |
| không có gì | Form nhập email → `POST /auth/v1/recover` (không PKCE) → email mang `#access_token` về chính trang này. Không JS thì hiện hướng dẫn "Quên mật khẩu?" trong app |

Trang này thêm: `Referrer-Policy: no-referrer`, `noindex`, `no-store`; token bị gỡ khỏi thanh địa chỉ ngay khi đọc (giữ trong `sessionStorage` của tab để đổi ngôn ngữ không mất link).

## Bảo mật

- **CSP ở mọi trang** (`csp()` trong `build.mjs`): `default-src 'none'`, script / style / ảnh / font chỉ từ chính trang, không viết liền. `connect-src 'none'`, trừ trang đặt lại mật khẩu được gọi Supabase.
- **`_headers`** (Cloudflare Pages đọc): HSTS, `nosniff`, chặn nhúng khung, `Permissions-Policy`, COOP / CORP. GitHub Pages và Vercel bỏ qua tệp này, nên Cloudflare Pages là lựa chọn an toàn hơn.
- Không cookie, không đo lường, không thu email, không tải gì từ bên thứ ba. `localStorage` chỉ giữ ngôn ngữ đã chọn.
- Chưa làm được: `/.well-known/security.txt` (cần email), `apple-app-site-association` (cần Team ID).

## Yêu cầu của Apple mà trang này lo

| Điều | Ở đâu |
|---|---|
| 5.1.1(i) chính sách quyền riêng tư: thu gì, ai xử lý, giữ bao lâu, rút lại đồng ý | `/privacy/` |
| 5.1.2(i) nói rõ dữ liệu gửi cho AI bên thứ ba | `/privacy/#data-ai`, Trợ giúp |
| 5.1.1(v) xoá tài khoản | `/delete-account/` |
| 1.5 cách liên hệ | `/help/#contact` (**chờ `supportEmail`**) |
| 2.3 quảng cáo đúng những gì app có | `tools/check.mjs` chặn nhắc tính năng đang ẩn |

## Trước khi bỏ chữ "Bản nháp"

- [ ] Kiệt duyệt văn bản pháp lý (đây **không** phải tư vấn pháp lý). Luật áp dụng hiện ghi Delaware, Mỹ — kế thừa từ RN, cần Kiệt xác nhận.
- [ ] `supportEmail` và `operatorName` trong `site.config.json` (đang trống → trang hiện ô "chưa đặt").
- [ ] `draft: false`.

## Một ngôn ngữ thiết kế

Trang chủ luôn là phòng tập tối: nền đen, chữ phấn, đèn cam hắt từ trên. Trang chỉ có chữ cùng bố cục, cùng chữ Mona Sans đậm, và theo chế độ sáng / tối của máy (Kiệt 01/01/2027). Hai bộ màu nằm ở đầu `src/style.css`; đừng ghi màu cứng ở trang chữ.

## Trang chủ chuyển động thế nào

- Mỗi cảnh là một chuỗi ảnh quay sẵn, vẽ lên canvas theo vị trí cuộn (`src/site.js`). Tải thưa trước rồi lấp dần, nên mạng chậm vẫn cuộn được.
- Phần giới thiệu app là một chiếc điện thoại 3D không thương hiệu, app trên máy bấm được.
- Cuộn chuột mượt bằng [Lenis](https://github.com/darkroomengineering/lenis) 1.3.32 (MIT, `src/vendor/`, chép vào repo nên không tải gì từ ngoài). Màn cảm ứng cuộn như thường. Không dùng GSAP: giấy phép của nó không phải mã nguồn mở.
- Đổi ngôn ngữ (nút trên đầu trang hay ba nút ở phần "Nói tiếng của bạn") thì ở nguyên chỗ đang đọc.
- Bật Giảm chuyển động, hay không có JavaScript: trang hiện ảnh tĩnh, đủ nội dung.

## Điện thoại 3D và bản dùng thử (`src/phone.js`, `src/demo.js`)

- Trang chủ có một chiếc điện thoại 3D **không thương hiệu** (Kiệt 01/01/2027: đừng dựng iPhone): không khoét màn, không giờ, không pin, lưng trơn có logo ASCND và một ống kính nhỏ nằm phẳng.
- Thân máy vẽ bằng WebGL thuần, không thư viện. Màn hình là **HTML thật** đặt đúng mặt kính bằng `matrix3d`, canvas nằm trên và không nhận chuột, nên mọi nút bấm được và chữ vẫn nét. Máy đứng yên thẳng mặt thì phép biến đổi chỉ còn dời chỗ.
- Cuộn tới thì máy xoay từ lưng ra mặt trước; chuột ở đâu máy nghiêng theo đó; rê vào màn thì quay thẳng để bấm; kéo ngang để xoay cả vòng. Đã bấm một nút hay một mục thì máy đứng thẳng và yên, không tự xoay nữa. Giảm chuyển động: máy đứng yên. Không có WebGL: khung phẳng bằng CSS, app vẫn bấm được.
- App trong máy **nói tiếng Anh ở cả ba trang** (Kiệt 01/01/2027); lời dẫn bên cạnh theo ngôn ngữ trang. Không dùng Koa mặt buồn ngủ.
- Tám màn: Hôm nay, Tập luyện, đang tập, nghỉ, xong buổi, Dinh dưỡng (kèm nước), Giấc ngủ, Tiến bộ (kèm cân nặng). Một trạng thái chung: ghi gì thì trang Tiến bộ đổi theo. Ước tính 1RM theo Epley và điểm ngủ theo `SleepSurvey` như app.
- Chữ lấy từ `Localizable.xcstrings`: viết `t('khoá')` trong `demo.js` là `build.mjs` tự gom, thiếu khoá thì dựng lỗi. Tên món ăn là ví dụ, nằm trong `FOODS`.
- Hình ở `src/img/demo/`: `WorkoutArt`, `Medals`, `Day*Scene`, Koa từ `tools/export-koa.sh`.
- Không lưu, không gửi gì. `tools/check.mjs` bấm ngẫu nhiên 7.200 lần mỗi thứ tiếng để bắt màn vỡ.
- Đổi các màn này trong app thì xem lại tệp này: nó vẽ lại bằng tay, không tự theo.

## Cái gì lên trang, cái gì không

Trang chủ nói về tập luyện, tiến bộ và Koa (Kiệt 27/12/2026). Từ 01/01/2027 bản dùng thử có thêm ăn uống, nước, giấc ngủ và cân nặng (Kiệt: đưa thêm nhiều tính năng quan trọng vào demo).

| Lên trang | Không lên trang | Vì sao |
|---|---|---|
| Kế hoạch hôm nay, ghi set, nghỉ, tiến bộ | ~~Bữa ăn, giấc ngủ, nước, cân nặng~~ | Vào bản dùng thử từ 01/01/2027 |
| Gợi ý tăng tạ, nghỉ không mất tiến bộ, ghi khi mất mạng | Chụp món, đo mỡ, tóm tắt tuần bằng AI | Có giới hạn theo gói; Apple 2.3.2 đòi ghi rõ phần phải mua, mà gói chưa chốt |
| Koa gánh tạ | Xu, nhiệm vụ, cửa hàng, phòng Koa | Nhìn giống game |
| Ba thứ tiếng, quyền riêng tư | Apple Watch, Live Activity, push | Chưa kiểm trên máy thật |
| | Trình xem 3D, Koa Coach, Cộng đồng | Chỉ có ở bản Debug, hoặc đang ẩn |

## Ảnh

- **Cảnh tập** (`src/img/film/{wide,tall,turn}/`): quay bằng Blender từ Motion Kit của ASCND; quay lại bằng `apps/site/tools/render-film.sh [wide|tall|turn]`. Bản xem 3D trong app chỉ có ở bản Debug, nên lời trên trang **không** được hứa tính năng đó.
- **Koa** (`src/img/film/koa/`, `src/img/scene/koa-bedtime.webp`): xuất thẳng từ `ASCNDCore`, không vẽ lại; đổi Koa trong app thì chạy `apps/site/tools/export-koa.sh`.
- **Tấm xin phép AI** (`src/img/app/{vi,en,es}-consent.webp`): chụp thật trên simulator bằng backend giả; chụp lại bằng `apps/site/tools/capture-app-screens.sh <UDID>`.
- **Ảnh khi chia sẻ link** (`src/img/og.jpg`, 1200 × 630): chụp phần mở đầu của trang tiếng Anh.
- **Chữ:** Mona Sans (giấy phép OFL, `src/font/OFL.txt`), bản rút gọn có đủ dấu tiếng Việt, đặt ngay trên trang.

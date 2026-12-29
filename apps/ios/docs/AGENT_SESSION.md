# Cách làm việc cho session mới — app iOS native (ASCND)

> **Trước hết, bắt buộc:** đọc [`CONSTRAINTS_AND_DEFERRED.md`](CONSTRAINTS_AND_DEFERRED.md) (hạn chế, việc hoãn, đầu tư, người dùng thật) và [`PRODUCT_DECISION_V1.md`](PRODUCT_DECISION_V1.md) (hướng sản phẩm, Kiệt chốt 21/10).
> App **chưa phát hành được**. Giai đoạn này tập trung cải thiện sản phẩm để khi phát hành thì ít phải sửa.

Đọc hết trang này trước khi sửa gì. Đây là quy trình hiện hành, Kiệt chốt ngày 17/10/2026:
- session chạy **cục bộ trên Mac có Xcode**;
- **không còn chia vai A / B / C / D / E**;
- mỗi việc đi qua **PR riêng** → CI xanh → **tự gộp** vào `native/ios-rewrite`.

Chỗ nào trong `docs/WORKFLOW.md` khác trang này thì **trang này thắng**: bảng reviewer chéo, cấm tác giả tự merge, nhánh `agent/x/...`.

## 1. Vai trò

- **Kiệt** (`dnganhkiet1206`) là Product Authority. Mọi quyết định sản phẩm do Kiệt chốt.
- Trả lời Kiệt bằng **tiếng Việt**.
- App đã khá ổn định. Ưu tiên giữ chất lượng: sửa nhỏ, chắc, có kiểm chứng. Không đập đi làm lại thứ đang tốt.
- Bảng điều phối và nơi báo cáo là **issue #527**. Đọc khoảng 20–30 comment cuối trước khi bắt đầu.

## 2. Nhánh, PR và gộp

`native/ios-rewrite` là nhánh tích hợp. Không commit thẳng lên nó; mọi thay đổi đi qua PR.

**Mỗi việc:**

1. Tạo nhánh từ đầu `native/ios-rewrite`:
   ```sh
   git fetch origin native/ios-rewrite
   git switch -c claude/<slug> origin/native/ios-rewrite
   ```
   Tiền tố `claude/` làm `Cổng chất lượng` chạy ngay khi đẩy.
2. Làm việc. Mỗi commit một ý. Kiểm cục bộ theo mục 6: cổng nhanh, `swift test`, build và chạy simulator.
3. Đẩy rồi mở PR vào `native/ios-rewrite`:
   ```sh
   git push -u origin claude/<slug>
   gh pr create --base native/ios-rewrite
   ```
   Body PR theo `.github/pull_request_template.md` (các mục của template, điền từ thay đổi thật).
4. **Đợi CI xanh trên đúng head của PR**:
   - `Cổng chất lượng` (gate);
   - `iOS` (core-linux + app-macos), workflow này chạy khi PR chạm `apps/ios/**`.

   Lệnh kiểm: `gh pr checks <số>`. Đỏ thì sửa, đẩy lên, đợi lại. **Không gộp khi đỏ hoặc còn đang chạy.**
5. `native/ios-rewrite` đã tiến lên trong lúc chờ (có thể do Kiệt đẩy commit) → merge nó vào nhánh PR:
   ```sh
   git merge origin/native/ios-rewrite
   ```
   Hoặc rebase, nếu nhánh mới chỉ có mình dùng. Sau đó đẩy và **đợi CI xanh lại**. Xung đột thì giữ cả hai phía; hay gặp ở `Localizable.xcstrings`, `AppServices.swift`.
6. **Tự gộp bằng merge commit, không squash** (Kiệt chốt ở #523: giữ dấu vết CI và topology):
   ```sh
   gh pr merge <số> --merge --delete-branch
   ```
7. Báo cáo trên #527 (mục 7), có link PR và SHA merge.

**Không bao giờ:**
- `--force` / `--force-with-lease` lên `native/ios-rewrite` hay `main`;
- `reset --hard` trên commit đã đẩy;
- gộp vào `main` (chỉ Kiệt);
- sửa `.github/workflows/**` khi Kiệt chưa duyệt.

**Commit:**
- Message nói *làm gì và vì sao*, thường kèm `(#527)`.
- Kết thúc bằng các dòng attribution mà harness yêu cầu.
- **Không ghi tên hay ID model** trong commit, PR, comment code hay comment GitHub.

**Việc dở trên nhánh đã xoá (29/11/2026):** repo đã dọn từ 595 nhánh còn 16. Việc chưa gộp
nằm ở tag `archive/<nhánh>` (hoặc `refs/pull/<N>/head` nếu có PR) — bảng đầy đủ ở
[`docs/BRANCH_ARCHIVE.md`](../../../docs/BRANCH_ARCHIVE.md). Trước khi làm lại một việc, tra
bảng ấy: có thể đã có nửa đường. Làm tiếp: `git switch -c <nhánh> archive/<nhánh>`.

## 3. Ràng buộc (nguyên văn của Kiệt — không ngoại lệ)

- "Tôi KHÔNG muốn workaround nguy hiểm hoặc grant ownership cho Supabase system table"
- "Không reset database" · "Không xóa migration" · "Không thực hiện destructive operation"
- Không đổi schema / RPC / RLS / luật kinh tế xu / workflow CI nếu Kiệt chưa duyệt rõ.
- Không ghi ngược vào HealthKit.
- Không đưa secret vào repo, không xin token trong chat. Key nào cần thì nằm trong secret của environment hoặc config của CLI.

## 4. Nguyên tắc tính năng

> **Bỏ RN (Kiệt chốt 17/11/2026, xác nhận lại 28/11):** app React Native ở `native/` không còn là tham chiếu hành vi. Mục 1, 2, 4 và vế "golden sinh từ mã RN" của mục 5 dưới đây **hết hiệu lực từ 17/11** (giữ chữ làm lịch sử): tính năng mới theo `PRODUCT_DECISION_V1.md` và quyết định của Kiệt; không viết `RN-PARITY.md` mới, không sinh golden mới từ mã RN. Golden RN đã có vẫn chạy làm test hồi quy và `native/tools/check.mjs` vẫn là cổng — giữ nguyên. Mục 3, 5 (logic thuần ở `ASCNDCore`, có test), 6 vẫn áp dụng.
>
> **20/12/2026 (Kiệt: "gỡ tài liệu so sánh với bản RN vì nó k còn trong mục tiêu và source of truth nữa"):** đã gỡ `PARITY_MATRIX.md`, `PORTING_INVENTORY.md`, `NATIVE_IMPROVEMENTS.md`, `design/*/RN-PARITY.md` (còn trong lịch sử git). Không ghi đối chiếu RN ở đâu nữa; khác biệt sản phẩm ghi ở sổ `CONSTRAINTS_AND_DEFERRED.md` và #527.

1. **Tính năng phải dựa trên RN.** RN gốc ở `native/src/**` (tham chiếu @ `fac9ac2`). Port hành vi thật, không làm theo ảnh dựng.
2. Chỉ khi RN **không có** thì mới phát triển thêm. Làm khác RN có chủ ý thì ghi vào `apps/ios/docs/NATIVE_IMPROVEMENTS.md`.
3. Đừng bày nút không làm gì, như ô khoá kiểu "sắp có". Chưa có màn thì không hiện lối vào.
4. Mỗi màn được audit thì ghi đối chiếu vào `apps/ios/docs/design/<màn>/RN-PARITY.md`, theo mẫu `today/` và `nutrition/`: thứ tự khối, giữ / đổi / bỏ có chủ ý, còn thiếu kèm lý do.
5. Logic thuần đặt ở `ASCNDCore`, có test. Nếu có số liệu thì kèm **golden sinh từ chính mã RN biên dịch** (`apps/ios/tools/*-golden`, `insights-golden/build.sh`).
6. Ghi dạng cờ / tick (đã uống, đi chợ, yêu thích) đi qua **`StateWriter`** (#161, `ASCNDCore/Sync/StateWriter.swift`). Ghi dạng sự kiện (bữa, nước, cân…) đi qua outbox / `SupabaseRemoteWriter`.

## 5. Ngôn ngữ thiết kế (Kiệt đã duyệt)

- **Nền:** giấy ấm trên mọi màn. Gọi `.ascndPage()` (`ASCND/App/AscndPage.swift`) ngay sau `.navigationTitle`.
- **Thẻ:** kính kiểu Apple Music.
  - Dùng `DSCard`, hoặc `todayCard(radius:)` + `TodayPressStyle` (`Features/Today/TodayGlass.swift`).
  - iOS 26 dùng `glassEffect`; bản cũ hơn dùng material; khi bật Reduce Transparency thì nền đặc.
  - Tôn trọng Reduce Motion.
- **Ambient:** **một** quầng sáng nhẹ, `TodayAmbient(accent:)`. Không đa sắc. Kiệt đã yêu cầu "tối giản, clean".
- **Thanh / ống rỗng:** không được hoà vào thẻ. Dùng rãnh lõm có tô màu tín hiệu.
- **Chuyển động:** mượt và tinh tế (`.smooth`, `todayEntrance`, `todayZoom`), không phô trương.
- **Chữ:** mọi chuỗi hiển thị nằm trong `Localizable.xcstrings`, đủ **en / vi / es**. Khoá viết thường kiểu `khu.vực.tên`.

## 6. Kiểm tra trước khi mở / gộp PR

**Cổng nhanh** (chạy từ `native/`):

```sh
for t in native-internal-api native-expect-keypath native-xcstrings-contract native-i18n-forensic native-l10n-override native-xcstrings-plural native-uitest-mode; do node ../apps/ios/tools/$t.mjs >/dev/null 2>&1 && echo "ok $t" || echo "FAIL $t"; done
```

Cổng đầy đủ, cũng từ `native/`: `node tools/check.mjs`.

**Test Swift:** giống CI. Chạy `swift test` lần lượt trong `apps/ios/Packages/ASCNDKit`, `ASCNDBackend`, `ASCNDStore`. `ASCNDCore` không được import SwiftUI/UIKit (CI `core-linux` build nó trên Linux).

**Build và chạy trên simulator (Xcode cục bộ):**

```sh
cd apps/ios
xcodegen generate        # sau mỗi lần đổi project.yml hoặc thêm/xoá tệp; project không commit
xcrun simctl list devices available            # chọn một iPhone, iOS 26 nếu có
xcodebuild build -project ASCND.xcodeproj -scheme ASCND -configuration Debug \
  -destination 'platform=iOS Simulator,name=<tên iPhone>' -derivedDataPath build/dd \
  | grep -E "error:|warning:|BUILD (SUCCEEDED|FAILED)"
xcrun simctl boot "<tên iPhone>" 2>/dev/null; open -a Simulator
xcrun simctl install booted build/dd/Build/Products/Debug-iphonesimulator/ASCND.app
xcrun simctl launch booted com.ascnd.fitnessos.dev
xcrun simctl io booted screenshot /tmp/ascnd.png   # rồi XEM ảnh
```

Xcode báo "watchOS … must be installed" (máy không có watchOS Simulator): sinh project riêng không kèm app Watch, không commit. CI vẫn dựng đủ cả Watch.

```sh
sed -e '/- target: ASCNDWatch$/,/embed: true/d' project.yml > project-local.yml
xcodegen generate --spec project-local.yml; rm project-local.yml
```

- Bản Debug có tên **ASCND Dev**, bundle `com.ascnd.fitnessos.dev`.
- Chế độ tối: `xcrun simctl ui booted appearance dark`, trả lại bằng `light`.
- Chữ lớn: `xcrun simctl ui booted content_size extra-extra-large`.
- **Phải tự đi qua luồng vừa sửa và xem ảnh chụp.** Build xanh chưa đủ. Có công cụ điều khiển simulator (computer use / Xcode MCP) thì bấm thật. Không có thì nói rõ phần nào chưa bấm thử được.
- Simulator **không phải** thiết bị thật. Ký và chạy trên iPhone thật là việc của Kiệt.

**Bot kiểm hệ thống** (nhánh, server Supabase, Sentry, PostHog — chỉ đọc): `node .github/scripts/system-check.mjs`, chi tiết ở `SYSTEM_CHECK.md`. Chạy trước khi báo "server ổn".

**CI:** chỉ ghi xanh khi đã thấy kết quả trên đúng SHA (`gh pr checks`, hoặc `gh api repos/dnganhkiet1206/fitness-os/commits/<sha>/check-runs`). CI đỏ trên `native/ios-rewrite` mà không do PR của mình gây ra → báo trên #527, ghi rõ commit và lỗi.

## 6b. Đi nhanh: gộp PR, CI, công cụ tìm lỗi (Kiệt 28/10)

**Gộp việc nhỏ.** Nhiều sửa nhỏ trong một đợt → **một PR**, mỗi sửa một commit. Một lượt CI (~15 phút) thay vì N lượt, và chỉ gộp nhánh gốc một lần. Tách PR riêng khi việc lớn, rủi ro, hay cần Kiệt duyệt riêng.

~~**E2E (Maestro) chỉ khi cần.** Workflow `iOS E2E` chỉ chạy trên PR có nhãn `e2e` (35–45 phút / lượt, giới hạn job 60 phút, chạy lại sau mỗi lần gộp nhánh). Gắn nhãn khi đổi lớn bố cục / điều hướng ở các màn 8 flow đi qua (`apps/ios/.maestro/`). PR nhỏ: không gắn, gộp khi `gate`, `app-macos`, `core-linux`, `release-gate` xanh. E2E đỏ: xem ảnh chụp trong artifact trước khi kết luận — flow từng hỏng vì cuộn chưa tới (không phải lỗi app).~~

**Bỏ E2E (Kiệt chốt 03/12/2026).** Đã xoá `ios-e2e.yml` và `apps/ios/.maestro/`: flow đỏ sẵn từ 09/11 ở các màn không liên quan PR, mỗi lượt 40+ phút máy macOS. Gộp khi `gate`, `app-macos`, `core-linux` xanh. `release-gate` (nay ở `ios-release-gate.yml`) chạy hằng đêm, khi PR chạm chế độ UI test / `project.yml`, hay khi gắn nhãn `release-gate` — khi nó chạy thì phải xanh. Kiểm hành vi màn bằng simulator (`-uiTestFakeBackend`) và báo trên #527.

**Sổ hạn chế tự gộp.** `.gitattributes` đặt `merge=union` cho `CONSTRAINTS_AND_DEFERRED.md`: `git merge origin/native/ios-rewrite` trên máy giữ dòng của cả hai phía, không còn xung đột ở §4 / §5. Sau khi gộp, đọc lại `git diff origin/native/ios-rewrite -- apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md`: union có thể giữ cả bản CŨ lẫn bản MỚI của một dòng ai đó vừa sửa (gạch ngang) — xoá bản cũ.

**CI đã tăng tốc:**
- Cache: `irgaly/xcode-cache` (DerivedData + mtime) và `.build` của ba package cho `app-macos`; `.build` cho `core-linux`; Chromium cho `gate`. Cache hỏng chỉ làm chậm, không làm sai.
- `iOS` không chạy khi commit chỉ sửa `apps/ios/docs/**` hay `*.md`. `gate` vẫn chạy.
- Commit mới trong PR huỷ lượt CI cũ (`concurrency`).

**Công cụ tìm lỗi (không chặn merge — đèn báo, không phải cổng):**

| Công cụ | Ở đâu | Khi nào chạy | Đọc kết quả |
|---|---|---|---|
| SwiftLint 0.65.1 (chỉ luật bắt lỗi: `force_cast`, `force_try`, `unhandled_throwing_task`, `identical_operands`…) | `apps/ios/.swiftlint.yml`, job `swiftlint` của `ios-analysis.yml` | PR chạm Swift — lint ĐÚNG tệp đổi | chú thích trên PR + Summary |
| Periphery 3.8.0 (mã chết) | job `periphery` của `ios-analysis.yml` | commit Swift mới trên `native/ios-rewrite`, hằng tuần, bấm tay, PR có nhãn `periphery` | Summary của lượt chạy |
| Dependabot (Actions + gói Swift) | `.github/dependabot.yml` | hằng tuần — **chỉ sau khi tệp lên `main`** | PR của Dependabot vào `native/ios-rewrite` |
| Sentry (lỗi khi chạy) | đã có trong app | bản Release | MCP Sentry nếu phiên có |

CodeQL đã bỏ ngày 04/11/2026 (Kiệt chốt): ba lượt quét đầy đủ không tìm ra lỗi nào, mỗi lượt giữ một máy macOS gần một tiếng, và 56/60 lượt bị huỷ giữa chừng. Kiểm hành vi dựa vào test, Maestro trên simulator và SwiftLint.

Chạy trên máy (cần cài `brew install swiftlint periphery`):

```sh
cd apps/ios
swiftlint lint --config .swiftlint.yml ASCND/Features/Today/TodayExtras.swift   # một vài tệp
periphery scan --project ASCND.xcodeproj --schemes ASCND --retain-public        # sau xcodegen generate
gh workflow run "iOS phân tích" --ref native/ios-rewrite                         # chạy Periphery trên CI
```

Lịch hằng tuần (`schedule`) và Dependabot chỉ hoạt động khi tệp workflow nằm trên nhánh mặc định (`main`) — Kiệt gộp. Trước đó, chúng chạy theo commit trên `native/ios-rewrite` hoặc bấm tay.

**Mẹo khác:** chạy CI xong mới gộp nhánh gốc (gộp lại làm CI chạy lại từ đầu); làm việc khác trong lúc chờ CI (`gh pr checks <số> --watch` chạy nền); merge chuỗi PR theo thứ tự, mỗi PR một lần gộp.

## 6c. Snapshot test (ảnh chuẩn các màn Koa, #795)

`apps/ios/ASCNDTests/KoaSnapshotTests.swift` chụp mỗi màn ở ba kiểu (sáng, tối, chữ lớn) bằng [swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing) (MIT, ghim 1.19.7 trong `project.yml`, chỉ target test). Ảnh chuẩn: `apps/ios/ASCNDTests/__Snapshots__/KoaSnapshotTests/<test>.<kiểu>.png`. Chạy trong job `app-macos` (bước "Test SwiftUI trong app") và trong E2E.

- **Thẻ chụp ở cao vừa nội dung** (`fixedSize(vertical:)`, như trong ScrollView của app); màn có khung cao cố định (`height:`) thì chụp nguyên khung. Đừng bỏ `fixedSize`: `.sizeThatFits` đề nghị cao 0 nên chữ bị cắt "…" mà app không cắt.
- **Ảnh chuẩn = ảnh của CI**, không phải của máy riêng: simulator iPhone Pro của runtime iOS mới nhất trên runner, tỉ lệ cố định 2x. So bằng `ASCNDTests/KoaImageDiff.swift` (CPU): điểm ảnh lệch quá 16/255 ở một kênh mới tính, đỏ khi quá 0,01% ảnh — không dùng phép so "cảm nhận" bằng Metal của thư viện (sai trên máy ảo CI). Ảnh chụp trên Mac khác (Xcode / runtime khác) có thể lệch vài điểm ảnh; đừng commit ảnh chụp trên máy riêng.
- **Thêm màn / đổi giao diện có chủ ý:** xoá ảnh cũ của màn ấy (hoặc thêm test mới) rồi push. Thiếu ảnh chuẩn thì thư viện ghi ảnh mới và test đỏ (đúng thiết kế); bước "Ảnh snapshot mới / lệch" tải lên artifact `snapshots-<sha>`. Tải artifact (`gh run download <run> -n snapshots-<sha>`), **xem từng ảnh**, chép vào `__Snapshots__/KoaSnapshotTests/`, commit, push → lượt sau xanh.
- **Test đỏ vì lệch mà không đổi giao diện:** ảnh vừa chụp nằm trong `snapshot-artifacts/` của cùng artifact — so với ảnh chuẩn. Lệch thật (lỗi giao diện) thì sửa code; runner đổi bản Xcode / runtime làm lệch hàng loạt thì ghi lại cả bộ như trên và ghi lý do vào sổ hạn chế.
- Ghi lại hết trên máy có Xcode: `SNAPSHOT_TESTING_RECORD=all` trong scheme (hoặc `TEST_RUNNER_SNAPSHOT_TESTING_RECORD=all xcodebuild test …`) — chỉ để xem, ảnh để commit vẫn lấy từ CI.

## 6d. Kiểm accessibility tự động (#795 đợt 2)

`apps/ios/ASCNDUITests/KoaAccessibilityAuditTests.swift` mở app ở chế độ UI test (máy chủ giả, đã đăng nhập, tiếng Anh), đi tới Hôm nay / sheet Tạm nghỉ / Tiến bộ › Tập luyện (Nhịp) / Hành trình bằng cùng định danh với các flow Maestro, rồi gọi `performAccessibilityAudit()` (độ tương phản, vùng chạm, nhãn VoiceOver, Dynamic Type, chữ bị cắt, trait).

- Chạy ở `.github/workflows/ios-a11y.yml` bằng scheme `ASCNDA11y` (hằng đêm, bấm tay, PR có nhãn `e2e` hoặc `a11y`). Không chạy trong `app-macos` hay E2E: E2E đã chạm trần thời gian.
- **Đợt 2a (hiện tại): thu thập.** Mỗi vấn đề một dòng `A11Y|màn|loại|mô tả|phần tử` trong log; trang lượt chạy có bảng đếm theo màn × loại; artifact `ios-a11y-<run>` có log và `.xcresult`. Test chỉ đỏ khi không mở được màn. Màn lớn (Hôm nay) mà kiểm một lần không xong ("Audit failed to complete in time") thì kiểm lại từng loại một; loại nào vẫn không xong được ghi thành một dòng `không kiểm xong`.
- **Đợt 2b:** sửa vấn đề thật theo bảng; loại nào đã sạch trên một màn thì cho handler trả `false` (test đỏ khi tái phát). Vấn đề chấp nhận được (ví dụ Koa vẽ bằng Canvas) thì bỏ qua có lý do trong code, không tắt cả loại.
- Thêm màn: thêm một hàm `test…` đi tới màn ấy bằng định danh có sẵn rồi `try audit("tên-màn")`.

## 7. Báo cáo trên #527

**Khi bắt đầu một việc lớn:** đăng một comment ngắn, gồm việc gì, tệp nào, link PR nếu đã có. Việc nhỏ thì chỉ cần báo cáo khi xong.

**Khi xong một lát:** đăng báo cáo, có hai dạng.
- **Báo cáo đầy đủ 6 mục** (mẫu ở comment 6087990744) cho task lớn hoặc khi bàn giao:
  1. Đã hoàn thành: nguồn RN, tệp Swift, lối vào.
  2. Bằng chứng: SHA, test, CI đã hoặc chưa xác nhận, simulator.
  3. Gap còn lại kèm ưu tiên.
  4. Đề xuất sửa: P0–P3.
  5. Việc tiếp theo.
  6. Ownership và bàn giao.
- **Báo cáo ngắn** cho sửa nhỏ, theo kiểu các comment gần đây: tiêu đề + SHA, việc gì, vì sao, đã thử ở đâu.

**Luật trung thực:**
- Ghi rõ **đã chạy trên simulator nào**, và **"Thiết bị thật: NOT RUN"** cho tới khi Kiệt thử. Không tự đánh dấu DONE.
- Chỉ ghi CI xanh khi đã thấy kết quả. Chưa có thì ghi "chưa xác nhận", rồi sửa comment khi có.

**Cuối mỗi comment GitHub** thêm footer:

```
---
_Generated by [Claude Code](https://claude.ai/code)_
```

## 8. Tìm việc tiếp theo

Không có danh sách việc cố định trong trang này, vì nó cũ rất nhanh. Các việc N1–N6 ở bàn giao 6117089224 đã được làm (Đi chợ, sao yêu thích, `TrainingCard`, `ActivityRings`, quét ảnh/mã vạch).

Cách chọn việc:
1. Kiệt giao trực tiếp → làm việc đó.
2. Nếu không: đọc các comment mới nhất trên #527 (việc mở, việc bàn giao, CI đỏ), rồi `CONSTRAINTS_AND_DEFERRED.md` (hạn chế còn mở).
3. Chọn việc có giá trị nhất với người dùng; việc lớn thì nói kế hoạch với Kiệt trước.

## 9. Tài liệu cần biết

| Tệp | Dùng để |
|---|---|
| `apps/ios/docs/EVIDENCE_BASED_PLANNING.md` | **hướng chính thức cho Hôm nay, Daily Plan, Koa (04/12)**: kiến trúc, sổ quyết định, mốc M0–M8 |
| `native/docs/OFFLINE-POLICY.md` | ba lớp ghi: sự kiện / trạng thái / online-only |
| `apps/ios/.swiftlint.yml`, `.github/workflows/ios-analysis.yml` | công cụ tìm lỗi — §6b |

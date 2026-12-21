# ADR-0004: Bỏ React Native làm tham chiếu hành vi

*English: [en/0004-drop-rn-reference.md](en/0004-drop-rn-reference.md)*

- **Trạng thái:** Accepted. Kiệt chốt 17/11/2026, xác nhận lại trong chat ngày 28/11/2026 ("Chỉ thị bỏ RN là thật"). Ghi thành ADR ngày 29/11/2026 (Master Audit 28/11, D-02).
- **Thay thế một phần:** [ADR-0001](0001-native-ios-platform-strategy.md), các vế liệt kê ở dưới.

## Bối cảnh

ADR-0001 (05/10) đặt app iOS native ở `apps/ios/`, giữ `native/` (React Native) làm app Android, và khoá logic dùng chung bằng golden vector chạy ở cả TS lẫn Swift. Từ đó đến giữa tháng 11, mọi việc native đều "port hành vi thật từ RN" (`AGENT_SESSION.md` §4) và đối chiếu từng màn ở `design/*/RN-PARITY.md`.

Ngày 17/11 Kiệt chốt bỏ RN. Chỉ thị này chưa từng được ghi vào tài liệu của repo, nên `AGENTS.md`, `AGENT_SESSION.md` §4 và ADR-0001 vẫn bảo agent dùng RN làm tham chiếu (Master Audit 28/11, D-01 / D-02). Banner ở `AGENTS.md`, `AGENT_SESSION.md` và các trang đối chiếu RN đã được thêm ở #1020 (28/11).

## Quyết định

1. **App React Native ở `native/` không còn là tham chiếu hành vi.** Tính năng mới theo [`apps/ios/docs/PRODUCT_DECISION_V1.md`](../../apps/ios/docs/PRODUCT_DECISION_V1.md) và quyết định của Kiệt. Không port hay đối chiếu với RN nữa, không viết `RN-PARITY.md` mới.
2. **Thư mục `native/` giữ nguyên trong repo, không xoá.**
3. **Bộ kiểm `native/tools/check.mjs` vẫn là cổng CI** (`gate`), và các golden đã sinh từ mã RN vẫn chạy làm test hồi quy. Giữ nguyên, không gỡ. Không sinh golden mới từ mã RN.

## Những vế của ADR-0001 hết hiệu lực

| ADR-0001 | Nay |
|---|---|
| Quyết định 2: "`native/` … tiếp tục là app Android" | Không còn app Android từ RN; `native/` chỉ còn giữ bộ kiểm và lịch sử. |
| Quyết định 3, vế sau: logic dùng chung "được khoá bằng golden vectors chạy ở cả TS và Swift" | Golden đã có vẫn chạy (hồi quy); logic mới khoá bằng test Swift ở `ASCNDCore`, không cần bản TS. |
| Quyết định 3, vế giữa: "iOS không tự tính lại số liệu mà server đã tính" | Đã không còn đúng ở một số chỗ (ví dụ readiness tính ở app, Master Audit SEC-05 / AUD-20). Ghi nhận sự thật ở đây; sửa hay chấp nhận là việc P0-03 của audit, chờ Kiệt. |

Các quyết định còn lại của ADR-0001 (SwiftUI, XcodeGen, ASCNDKit, iOS tối thiểu, backend dùng chung, chưa có `apps/web`, chưa dọn legacy gốc) giữ nguyên.

## Hệ quả

- Agent đọc `AGENTS.md` → banner bỏ RN; đọc ADR-0001 → banner trỏ sang ADR này.
- `PARITY_MATRIX.md`, `PORTING_INVENTORY.md`, `design/*/RN-PARITY.md` là lịch sử, không phải danh sách việc phải làm. **20/12/2026:** Kiệt cho gỡ hẳn các tài liệu này cùng `NATIVE_IMPROVEMENTS.md` khỏi cây thư mục (còn trong lịch sử git); `native/tools/check.mjs` và golden cũ vẫn là cổng CI.

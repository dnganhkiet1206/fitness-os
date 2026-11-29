import ASCNDCore
import Observation

/// Trạng thái xoá tài khoản ở Cài đặt: đang xoá và kết quả.
///
/// Không để ở `@State` của `SettingsView`: trang ấy bị dựng lại ngay khi nó trình bày một
/// hộp thoại (đo trên simulator 28/11 — state của nó về mặc định trước cả khi bấm nút của
/// hộp), nên kết quả ghi vào `@State` từ nút "Xoá vĩnh viễn" rơi vào bản đã bỏ: không có
/// "Đang xoá…", không có câu báo lỗi. Một bản cho cả app, giữ trong `AppServices`; preview
/// không có `AppServices` thì dùng bản riêng.
@MainActor @Observable
final class AccountDeletionFlow {
  var deleting = false
  var result: AccountDeletion?
}

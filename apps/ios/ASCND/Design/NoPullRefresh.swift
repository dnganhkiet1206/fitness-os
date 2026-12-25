import SwiftUI

extension View {
  /// Bỏ thao tác kéo để làm mới thừa từ trang ngoài. SwiftUI truyền `refreshable` xuống mọi khung cuộn bên trong, kể cả hàng
  /// lướt ngang và trang mở tiếp: hàng ngang bị kéo xuống thì hiện vòng xoay và bị cắt mất nửa (Kiệt báo 24/12).
  /// `refreshable` đặt bên trong vẫn chạy như thường.
  @ViewBuilder func noPullRefresh() -> some View {
    if let key = \EnvironmentValues.refresh as? WritableKeyPath<EnvironmentValues, RefreshAction?> {
      environment(key, nil)
    } else {
      self
    }
  }
}

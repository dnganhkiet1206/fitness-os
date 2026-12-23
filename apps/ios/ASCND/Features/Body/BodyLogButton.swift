import ASCNDDesignSystem
import SwiftUI

/// Nút "+" trên thanh điều hướng của màn Cơ thể — như "+" của
/// `ProgressPhotosView` (vùng chạm 44 pt).
struct BodyLogToolbarButton: ToolbarContent {
  let label: String
  let action: () -> Void

  var body: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Button(action: action) {
        Image(systemName: "plus").frame(minWidth: 44, minHeight: 44)
      }
      .accessibilityLabel(Text(label))
    }
  }
}

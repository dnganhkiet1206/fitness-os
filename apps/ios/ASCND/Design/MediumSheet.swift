import SwiftUI

/// Sheet nửa màn, cao vừa đúng nội dung, chịu được chữ cỡ trợ năng.
///
/// Cao vừa nội dung (Kiệt 04/12: "các sheet thừa một khoảng"): trước đây detent `.medium` cố định
/// (~nửa màn) cao hơn nội dung ngắn (xác nhận mua, Tạm nghỉ, khẩu phần…) nên nội dung bị đặt giữa,
/// thừa một khoảng trống trên và dưới. Nay đo chiều cao nội dung và mở sheet đúng chiều cao đó
/// (`.height`), không quá `.large`.
///
/// Cỡ trợ năng (#795 đợt 2b, 03/11): `.medium` từng cắt nút "Bắt đầu nghỉ" dưới mép màn — cỡ trợ
/// năng thì mở `.large`; nội dung vẫn cao hơn màn thì cuộn được.
struct MediumSheet: ViewModifier {
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Chiều cao nội dung đã đo; 0 = chưa đo (lần dựng đầu).
  @State private var contentHeight: CGFloat = 0
  /// Detent đang chọn. Đổi tập detent mà bỏ mất detent đang dùng thì sheet tự đóng, nên mỗi lần đo
  /// xong chọn luôn detent mới (`fitted`) trong cùng lần cập nhật.
  @State private var selected: PresentationDetent = .medium

  func body(content: Content) -> some View {
    ScrollView {
      content
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0; selected = current }
    }
    .scrollBounceBehavior(.basedOnSize)
    .presentationDetents([current], selection: $selected)
    .onChange(of: typeSize) { selected = current }
  }

  /// Detent theo chiều cao đã đo.
  private var current: PresentationDetent {
    if typeSize.isAccessibilitySize { return .large }
    guard contentHeight > 0 else { return .medium }
    return .height(contentHeight)
  }
}

extension View {
  /// Sheet cao vừa nội dung; chữ cỡ trợ năng thì cả màn và cuộn được (xem `MediumSheet`).
  func mediumSheet() -> some View { modifier(MediumSheet()) }
}

import SwiftUI

/// Mở màn con theo một mục, thay cho `.navigationDestination(item:)` của SwiftUI. **Đừng dùng bản của SwiftUI.**
///
/// Tìm ra 22/12 bằng sheet thử: sheet khai báo bên trong `.navigationDestination(item:)` mà màn ấy lại đang nằm trong
/// một sheet khác (Hồ sơ → Thông tin cá nhân, Cài đặt) thì cứ có hộp nào mở là SwiftUI DỰNG LẠI nội dung sheet: chữ
/// vừa nhập mất sạch, nút trong `.alert` không gọi hành động (16/10, 31/10), luồng chính đứng ~1,4 giây lúc mở. Bản
/// `isPresented` không bị. Hàm này là bản ấy, giữ mục cuối để màn con không trống trong lúc trượt về.
extension View {
  func pushes<Item, Destination: View>(
    _ item: Binding<Item?>, @ViewBuilder destination: @escaping (Item) -> Destination
  ) -> some View {
    modifier(PushItem(item: item, destination: destination))
  }
}

private struct PushItem<Item, Destination: View>: ViewModifier {
  @Binding var item: Item?
  @ViewBuilder let destination: (Item) -> Destination
  @State private var last = Last<Item>()

  func body(content: Content) -> some View {
    content.navigationDestination(isPresented: Binding(get: { item != nil }, set: { if !$0 { item = nil } })) {
      if let shown = item ?? last.value {
        destination(shown)
          .onAppear { last.value = shown }
      }
    }
  }
}

/// Hộp tham chiếu: ghi vào không làm vẽ lại.
private final class Last<Item> { var value: Item? }

import SwiftUI

/// Builds its content in a step of its own, with its type hidden from the screen around it.
///
/// The workout screen used to build everything, from the navigation stack down to the last menu, inside one chain of nested
/// calls whose view type grew with every row. An iPhone gives the main thread 1 MB of stack; on 23 Dec 2026 opening the
/// screen used all of it and the app crashed (the simulator gives 8 MB, so it never showed there). Wrapping a large part
/// in `OwnStep` lets SwiftUI build it after the part around it has returned, and keeps both types small.
///
/// Dựng nội dung ở một bước riêng. Dùng cho phần lớn của màn dài; đừng bọc thứ nhỏ, mỗi lần bọc là thêm một nút trong cây.
struct OwnStep: View {
  private let make: () -> AnyView

  init<Content: View>(@ViewBuilder _ content: @escaping () -> Content) {
    make = { AnyView(content()) }
  }

  var body: some View { make() }
}

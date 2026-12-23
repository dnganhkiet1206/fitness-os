import SwiftUI

extension View {
  /// Reads a page's data when the page appears. Same moment as `.task`, with one difference: leaving the page for a
  /// while (opening a sub-page, switching tab) does not cancel a read in flight.
  ///
  /// SwiftUI cancels `.task` as soon as its view leaves the screen. The request then fails, every book takes that for
  /// "could not load", and because most pages only read while they are still `.loading`, or only once, the page stayed
  /// broken until the person tapped Retry. On a slow connection, opening the app and tapping anything within a few
  /// seconds was enough. Keep `.task` for work that should stop with the view: animations, countdowns, loops, search
  /// as you type.
  ///
  /// Đọc dữ liệu của trang lúc trang hiện (22/12). Khác `.task` đúng một điều: rời trang một lát (mở trang con, đổi tab)
  /// không huỷ lượt đọc đang chạy. SwiftUI huỷ `.task` ngay khi view rời màn; yêu cầu hỏng, sổ nào cũng hiểu là "không
  /// tải được", mà phần lớn trang chỉ đọc khi còn `.loading` hay chỉ đọc một lần, nên trang hỏng luôn tới khi bấm Thử
  /// lại: Koa ở Hôm nay kẹt khung xám, Huy chương báo lỗi dù mạng vẫn có. Cổng `native-load-task.mjs` canh chỗ này.
  /// Hoạt cảnh, đếm giờ, vòng lặp, ô tìm vừa gõ vừa tìm thì vẫn `.task`.
  func loadTask(_ read: @escaping @MainActor () async -> Void) -> some View {
    modifier(LoadTask(id: 0, read: read))
  }

  /// Như trên, và đọc lại khi `id` đổi. Lượt của `id` cũ vẫn chạy nốt, nên sổ phải tự bỏ kết quả của ngày / người cũ.
  func loadTask<ID: Equatable>(id: ID, _ read: @escaping @MainActor () async -> Void) -> some View {
    modifier(LoadTask(id: id, read: read))
  }
}

/// Runs a read to its end even if the task that asked for it is cancelled meanwhile.
///
/// Chạy lượt đọc tới cùng dù việc gọi nó đã bị huỷ (rời phòng Koa giữa chừng: ví xu đọc dở thành "có thể chưa mới").
@MainActor func finishing(_ read: @escaping @MainActor () async -> Void) async {
  await Task { await read() }.value
}

/// Runs reads that do not need each other at the same time and waits for all of them. One after the other, a slow
/// connection is paid once per read: Today took 19 seconds to show Koa's rank at 0.9 s a request.
///
/// Chạy cùng lúc các lượt đọc không cần nhau, chờ cả nhóm. Đọc lần lượt thì mạng chậm bao nhiêu phải trả bấy nhiêu lần:
/// mỗi yêu cầu 0,9 giây là hạng của Koa ở Hôm nay hiện sau 19 giây (đo 22/12).
@MainActor func together(_ reads: (@MainActor () async -> Void)...) async {
  await withTaskGroup(of: Void.self) { group in
    for read in reads { group.addTask { await read() } }
  }
}

private struct LoadTask<ID: Equatable>: ViewModifier {
  let id: ID
  let read: @MainActor () async -> Void
  @State private var last = LastLoad<ID>()

  func body(content: Content) -> some View {
    content.task(id: id) {
      // Quay lại trang lúc lượt trước chưa xong: đọc SAU nó. Trang đọc một lần thì lượt sau không làm gì; trang đọc lại
      // mỗi lần hiện thì lượt sau mới thấy điều trang con vừa ghi.
      let before = last.id == id ? last.task : nil
      let task = Task {
        await before?.value
        await read()
      }
      last.id = id
      last.task = task
      await task.value
    }
  }
}

/// Lượt đọc gần nhất. Là class để ghi vào mà không dựng lại trang.
@MainActor private final class LastLoad<ID> {
  var id: ID?
  var task: Task<Void, Never>?
  nonisolated init() {}
}

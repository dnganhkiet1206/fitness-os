import ASCNDCore

/// Nhớ kết quả của một phép tính danh sách đắt (lọc / xếp hạng cả thư viện) theo một khoá rẻ, để
/// SwiftUI dựng lại thân màn (gõ một chữ, bật bàn phím, mở sheet) không phải tính lại khi đầu vào
/// không đổi. Giữ trong `@State` (một lớp, nên ghi vào nó không làm màn dựng lại).
///
/// 18/12 (Kiệt: "quét lag danh sách"): đo bản release trên Mac với 900 bài — xếp hạng khi tìm
/// ~33 ms, sửa chính tả khi không thấy ~160 ms, chia nhóm + xếp cá nhân ~7 ms; trước đây chạy lại
/// mỗi lần dựng, có chỗ hai lần.
@MainActor
final class ListMemo<Key: Equatable, Value> {
  private var key: Key?
  private var cached: Value?

  func value(for key: Key, _ make: () -> Value) -> Value {
    if let cached, key == self.key { return cached }
    let v = make()
    cached = v
    self.key = key
    return v
  }
}

/// Dấu rẻ cho "thư viện bài đã đổi chưa": số bài + id đầu / cuối. Sửa tên một bài ở giữa mà không đổi
/// số bài thì chưa nhận ra tới lần đổi khoá kế tiếp (ghi trong sổ hạn chế).
struct LibrarySignature: Equatable {
  let count: Int
  let firstId: String?
  let lastId: String?

  init(_ list: [LibraryExercise]) {
    count = list.count
    firstId = list.first?.id
    lastId = list.last?.id
  }
}

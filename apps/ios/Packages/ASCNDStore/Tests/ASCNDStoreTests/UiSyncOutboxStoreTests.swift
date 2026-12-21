import ASCNDCore
@testable import ASCNDStore
import Foundation
import Testing

/// Đào lỗi UI/sync 21/12: bản ghi `dead` gửi lại rồi mở lại app vẫn đứng
/// đúng chỗ theo thứ tự tạo, không tụt xuống cuối làn vì `seq` mới.
struct UiSyncOutboxStoreTests {
  private func entry(_ id: String, at: Int64) -> OutboxEntry {
    OutboxEntry(
      id: id, userId: "u1", kind: "workout", payload: .object(["id": .string(id)]),
      createdAt: EpochMillis(at))
  }

  @Test func retriedDeadKeepsCreationOrderAfterReload() throws {
    let store = try OutboxStore()
    var box = Outbox()
    for e in [entry("d1", at: 100), entry("d2", at: 200), entry("p", at: 300)] {
      box.enqueue(e)
      try store.append(e)
    }
    // d1, d2 bị từ chối hẳn; p còn chờ.
    for id in ["d1", "d2"] {
      _ = box.next(now: EpochMillis(0), online: true, signedInUser: "u1")
      box.failed(id: id, .server(code: "23514"), now: EpochMillis(0))
    }
    try store.persist(box, settled: [])
    #expect(try store.load().pending.map(\.id) == ["p"])
    // Hồi sinh cả hai (như mở app) rồi ghi đĩa: hàng chèn lại mang `seq`
    // mới ở cuối bảng, nhưng thứ tự nạp phải là thứ tự tạo.
    // Như hồi sinh lúc mở app: đi ngược danh sách dead.
    let r2 = box.retryDead(id: "d2")
    try store.persist(box, settled: [])
    let r1 = box.retryDead(id: "d1")
    #expect(r1 && r2)
    try store.persist(box, settled: [])
    #expect(box.pending.map(\.id) == ["d1", "d2", "p"])
    #expect(try store.load().pending.map(\.id) == ["d1", "d2", "p"])
    #expect(try store.load().dead.isEmpty)
  }
}

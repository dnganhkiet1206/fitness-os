import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Test thuộc tính cho `Outbox` (giá trị thuần), nhiều tài khoản — bổ sung cho
/// `SyncWorkerFuzzTests` (một tài khoản, qua worker). Kiệt giao 29/11 (#527):
/// biến các bug đã sửa ở hàng đợi thành bất biến chạy trên chuỗi thao tác ngẫu
/// nhiên, seed cố định (`SplitMix64`) nên tất định, không flaky.
///
/// Mỗi bước, một thao tác ngẫu nhiên chạy trên `Outbox` thật; sau bước đó các
/// bất biến dưới đây phải đúng. Mỗi bất biến ứng với một bug đã sửa:
///
/// - **B1 (AUD-06, #241 (b)) — không gửi chéo tài khoản:** `next` dưới phiên
///   `u` chỉ trả bản ghi của `u`, và đúng ĐẦU làn của `u` (thứ tự tạo).
/// - **B2 (AUD-06, #241 (b)) — hết phiên thì đỗ, không xoá:** `park()` giữ
///   nguyên `pending` và `dead`, chỉ bỏ lượt đang bay.
/// - **B3 (R2-SYNC-01) — xoá theo đúng người:** `purge(userId:)` chỉ bỏ bản ghi
///   của người ấy; của người khác còn nguyên, đúng thứ tự.
/// - **B4 (AUD-62) — gửi lại bản ghi đã bỏ cuộc:** `retryDead` giữ nguyên `id`
///   (idempotency key), ngân sách thử lại trắng, và đứng TRƯỚC mọi bản ghi
///   đang chờ của cùng chủ (nó được tạo trước chúng).
/// - **B5 (R2-SYNC-03) — trần chẩn đoán:** `dead` không bao giờ quá
///   `maxDeadEntries`; khi tràn, chỉ bản ghi `dead` cũ nhất rời đi.
/// - **B6 — không mất, không nhân đôi bản ghi:** mỗi id từng xếp hàng nằm ở
///   đúng một nơi: chờ gửi, `dead`, đã tới server, đã bị `purge`, hoặc đã rời
///   `dead` vì trần (B5). `pending` không trùng id (enqueue bỏ trùng).
/// - **B7 (ADR-0003 §6) — mất mạng không bao giờ thành `dead`**, và lý do
///   `wrongAccount` chỉ đến từ lỗi `wrongAccount`.
/// - **B8 — lưu / nạp:** mã hoá rồi giải mã giữ nguyên `pending` và `dead`;
///   `inFlight` không lưu (app chết giữa chừng thì gửi lại, server bỏ trùng).
///
/// Phép thử ngược đã chạy khi viết (mỗi dòng: gài lại bug cũ → bất biến nào đỏ):
/// - `next` lấy `pending.first` bất kể chủ (bug trước AUD-06) → B1.
/// - `park()` xoá sạch `pending` / `dead` (baseline `clearPersistedCache`) → B2.
/// - `purge` xoá mọi bản ghi, không lọc `userId` (R2-SYNC-01) → B3.
/// - `retryDead` nối bản ghi vào CUỐI hàng (thay vì đầu làn của chủ) → B4.
/// - bỏ dòng cắt `dead` theo `maxDeadEntries` → B5.
@Suite struct OutboxPropertyTests {
  private static let users = ["alice", "bob", "carol"]

  /// Nơi một id đang ở, theo dõi bên ngoài để kiểm B6.
  private enum Place: Equatable { case pending, dead, delivered, purged, capDropped }

  private struct Run {
    var outbox = Outbox()
    var places: [String: Place] = [:]
    var now = EpochMillis(1_000_000)
    var nextId = 0
    var rng: SplitMix64

    mutating func pick<T>(_ xs: [T]) -> T { xs[Int(rng.next(below: UInt64(xs.count)))] }
    mutating func chance(_ percent: UInt64) -> Bool { rng.next(below: 100) < percent }
  }

  private static func entry(_ id: String, _ user: String, at t: EpochMillis) -> OutboxEntry {
    OutboxEntry(id: id, userId: user, kind: "workout", payload: .object(["id": .string(id)]), createdAt: t)
  }

  private static let failures: [WriteFailure] = [
    .offline, .server(code: "500"), .server(code: "503"), .server(code: nil),
    .server(code: "23514"), .server(code: "42501"), .wrongAccount, .unusable,
  ]

  /// Một bước ngẫu nhiên + kiểm bất biến. Trả mô tả bước để in khi đỏ.
  @discardableResult
  private static func step(_ r: inout Run) -> String {
    let before = r.outbox
    r.now = EpochMillis(r.now.millis + Int64(r.rng.next(below: 120_000)))
    switch r.rng.next(below: 100) {
    case 0..<30:  // enqueue: mới, hoặc trùng id đã có (phải bỏ trùng)
      // Trùng id chỉ thử với bản ghi đang chờ: id là UUID sinh một lần mỗi bản
      // ghi, nên ngoài đời chỉ có "xếp lại cùng bản ghi" (vd nạp lại từ đĩa).
      // Id đã ở `dead` thì xem `enqueueOfDeadIdIsToleratedAndRetryDeadResolvesIt`.
      let known = r.outbox.pending.map(\.id)
      if r.chance(15), !known.isEmpty {
        let dup = r.pick(known)
        let owner = r.outbox.pending.first(where: { $0.id == dup })!.userId
        r.outbox.enqueue(entry(dup, owner, at: r.now))
        #expect(r.outbox.pending.filter { $0.id == dup }.count <= 1, "B6: enqueue trùng id \(dup)")
        return "enqueue-dup \(dup)"
      }
      let id = "e\(r.nextId)"
      r.nextId += 1
      let user = r.pick(users)
      r.outbox.enqueue(entry(id, user, at: r.now))
      r.places[id] = .pending
      return "enqueue \(id)/\(user)"

    case 30..<55:  // next
      let user: String? = r.chance(10) ? nil : r.pick(users)
      let online = r.chance(80)
      let result = r.outbox.next(now: r.now, online: online, signedInUser: user)
      switch result {
      case .send(let e):
        // B1: đúng chủ, đúng đầu làn.
        #expect(e.userId == user, "B1: gửi \(e.id) của \(e.userId) dưới phiên \(user ?? "nil")")
        let head = before.pending.first(where: { $0.userId == user })
        #expect(head?.id == e.id, "B1: gửi \(e.id) mà đầu làn của \(user ?? "nil") là \(head?.id ?? "nil")")
        #expect(r.outbox.inFlight == e.id)
      case .idle:
        if before.inFlight == nil, let user {
          #expect(!before.pending.contains { $0.userId == user }, "idle khi làn của \(user) còn hàng")
        }
      case .busy:
        #expect(before.inFlight != nil)
      case .wait, .waitForNetwork:
        break
      }
      return "next \(user ?? "nil") online=\(online)"

    case 55..<70:  // succeeded
      let id = (r.outbox.inFlight != nil && r.chance(85)) ? r.outbox.inFlight! : "bogus"
      r.outbox.succeeded(id: id)
      if before.inFlight == id {
        #expect(!r.outbox.pending.contains { $0.id == id })
        r.places[id] = .delivered
      } else {
        #expect(r.outbox == before, "succeeded \(id) khi không đang bay đã đổi hàng đợi")
      }
      return "succeeded \(id)"

    case 70..<85:  // failed
      guard let id = r.outbox.inFlight else { return "failed (nothing in flight)" }
      let failure = r.pick(failures)
      let oldestDead = before.dead.first?.entry.id
      let outcome = r.outbox.failed(id: id, failure, now: r.now)
      switch outcome {
      case .dead(let reason)?:
        // B7
        #expect(failure != .offline, "B7: mất mạng làm \(id) thành dead")
        #expect((reason == .wrongAccount) == (failure == .wrongAccount), "B7: lý do \(reason) cho lỗi \(failure)")
        r.places[id] = .dead
        if before.dead.count == Outbox.maxDeadEntries, let o = oldestDead { r.places[o] = .capDropped }
      case .willRetry?:
        // Bản ghi sẽ gửi lại giữ nguyên vị trí trong hàng (`failed`: "giữ vị trí
        // đầu hàng nếu còn gửi lại"). Không đòi nó còn ĐẦU làn: `retryDead` lúc
        // nó đang bay có thể đã đưa một bản ghi tạo trước nó về đầu làn — đúng
        // thiết kế (thứ tự tạo).
        #expect(r.outbox.pending.map(\.id) == before.pending.map(\.id), "bản ghi gửi lại đổi thứ tự hàng")
      case nil:
        Issue.record("failed(\(id)) đang bay mà trả nil")
      }
      #expect(r.outbox.inFlight == nil)
      return "failed \(id) \(failure)"

    case 85..<90:  // park — hết phiên
      r.outbox.park()
      // B2
      #expect(r.outbox.pending == before.pending, "B2: park đổi pending")
      #expect(r.outbox.dead == before.dead, "B2: park đổi dead")
      #expect(r.outbox.inFlight == nil)
      return "park"

    case 90..<93:  // purge — tài khoản bị xoá trên server
      let user = r.pick(users)
      let removed = r.outbox.purge(userId: user)
      // B3
      #expect(r.outbox.pending == before.pending.filter { $0.userId != user }, "B3: purge \(user) chạm người khác")
      #expect(r.outbox.dead == before.dead.filter { $0.entry.userId != user }, "B3: purge \(user) chạm dead người khác")
      #expect(removed == before.pending.filter { $0.userId == user }.count)
      for e in before.pending where e.userId == user { r.places[e.id] = .purged }
      for d in before.dead where d.entry.userId == user { r.places[d.entry.id] = .purged }
      return "purge \(user)"

    default:  // retryDead
      let target = (!before.dead.isEmpty && r.chance(85)) ? r.pick(before.dead).entry : nil
      let id = target?.id ?? "bogus"
      let ok = r.outbox.retryDead(id: id)
      if let target {
        #expect(ok)
        // B4
        let i = r.outbox.pending.firstIndex { $0.id == id }
        let lane = r.outbox.pending.firstIndex { $0.userId == target.userId }
        #expect(i != nil && i == lane, "B4: \(id) không đứng đầu làn của \(target.userId)")
        if let i {
          let e = r.outbox.pending[i]
          #expect(e.history == FailureHistory() && e.notBefore == nil && !e.needsNetwork, "B4: ngân sách không trắng")
          #expect(e.userId == target.userId && e.kind == target.kind && e.createdAt == target.createdAt)
        }
        #expect(!r.outbox.dead.contains { $0.entry.id == id })
        r.places[id] = .pending
      } else {
        #expect(!ok)
        #expect(r.outbox == before)
      }
      return "retryDead \(id)"
    }
  }

  /// B5 + B6 + B8: kiểm sau mỗi bước.
  private static func checkGlobal(_ r: Run, after op: String) {
    let pendingIds = r.outbox.pending.map(\.id)
    #expect(Set(pendingIds).count == pendingIds.count, "B6: pending trùng id sau \(op)")
    #expect(r.outbox.dead.count <= Outbox.maxDeadEntries, "B5: dead \(r.outbox.dead.count) > trần sau \(op)")
    let deadIds = Set(r.outbox.dead.map(\.entry.id))
    #expect(Set(pendingIds).isDisjoint(with: deadIds), "B6: id vừa chờ vừa dead sau \(op)")
    for (id, place) in r.places {
      let inPending = pendingIds.contains(id)
      let inDead = deadIds.contains(id)
      switch place {
      case .pending: #expect(inPending && !inDead, "B6: \(id) phải đang chờ sau \(op)")
      case .dead: #expect(inDead && !inPending, "B6: \(id) phải ở dead sau \(op)")
      case .delivered, .purged, .capDropped: #expect(!inPending && !inDead, "B6: \(id) (\(place)) còn trong hàng sau \(op)")
      }
    }
  }

  private static func roundTrip(_ o: Outbox) throws -> Outbox {
    try JSONDecoder().decode(Outbox.self, from: JSONEncoder().encode(o))
  }

  @Test(arguments: [0x0B0_0001, 0x0B0_0002, 0x0B0_0003, 0x0B0_0004, 0x0B0_0005, 0xC0FF_EE01] as [UInt64])
  func randomMultiAccountRunsKeepInvariants(seed: UInt64) throws {
    var r = Run(rng: SplitMix64(seed: seed))
    for _ in 0..<1_500 {
      let op = Self.step(&r)
      Self.checkGlobal(r, after: op)
    }
    // B8
    let back = try Self.roundTrip(r.outbox)
    #expect(back.pending == r.outbox.pending && back.dead == r.outbox.dead, "B8: lưu / nạp lệch")
    #expect(back.inFlight == nil, "B8: inFlight không được lưu")
  }

  /// Phát hiện khi viết test (29/11): `enqueue` chỉ bỏ trùng trong `pending`,
  /// không so với `dead` — một id có thể vừa chờ vừa nằm ở `dead`. Code đã
  /// lường trước trạng thái này: `retryDead` gặp id đã có trong hàng chờ thì chỉ
  /// bỏ bản sao `dead` ("đĩa lệch"). Không phải lỗi: id là UUID sinh một lần
  /// mỗi bản ghi nên ngoài đời không xếp lại id đã bỏ cuộc. Test ghim hành vi
  /// này để nếu nó đổi thì có người phải quyết lại.
  @Test func enqueueOfDeadIdIsToleratedAndRetryDeadResolvesIt() {
    var o = Outbox()
    let t = EpochMillis(0)
    o.enqueue(Self.entry("x", "alice", at: t))
    _ = o.next(now: t, online: true, signedInUser: "alice")
    _ = o.failed(id: "x", .server(code: "23514"), now: t)
    #expect(o.dead.map(\.entry.id) == ["x"] && o.pending.isEmpty)
    o.enqueue(Self.entry("x", "alice", at: t))
    #expect(o.pending.map(\.id) == ["x"] && o.dead.map(\.entry.id) == ["x"], "hành vi đã ghim: id ở cả hai nơi")
    let resolved = o.retryDead(id: "x")
    #expect(resolved)
    #expect(o.pending.map(\.id) == ["x"] && o.dead.isEmpty, "retryDead bỏ bản sao dead, không xếp trùng")
  }

  /// B5 có trường hợp riêng: chuỗi ngẫu nhiên hiếm khi đẩy `dead` tới 100.
  /// Ở đây ép 250 bản ghi bỏ cuộc liên tiếp và kiểm chỉ cái cũ nhất rời đi.
  @Test func deadCapDropsOnlyTheOldest() {
    var o = Outbox()
    var t = EpochMillis(0)
    for i in 0..<250 {
      o.enqueue(Self.entry("d\(i)", "alice", at: t))
      guard case .send = o.next(now: t, online: true, signedInUser: "alice") else {
        Issue.record("không gửi được d\(i)")
        return
      }
      _ = o.failed(id: "d\(i)", .server(code: "23514"), now: t)
      t = EpochMillis(t.millis + 1)
      #expect(o.dead.count == min(i + 1, Outbox.maxDeadEntries))
    }
    #expect(o.dead.map(\.entry.id) == (150..<250).map { "d\($0)" }, "B5: còn lại phải là 100 bản ghi mới nhất")
  }
}

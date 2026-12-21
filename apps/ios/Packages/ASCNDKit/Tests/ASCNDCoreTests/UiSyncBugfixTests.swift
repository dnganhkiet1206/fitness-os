@testable import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Đào lỗi UI/sync 21/12: hàng rào tài khoản của `retryDead`, `purge` hỏng
/// không hồi sinh hàng, backoff dậy khi có việc mới, thứ tự tạo khi hồi
/// sinh nhiều bản ghi `dead`, `StateWriter.adopt` lúc lượt cũ còn bay, mốc
/// tắt dải báo theo tài khoản, vòng eo theo inch.

private func entry(_ id: String, user: String = "u1", at: Int64 = 0) -> OutboxEntry {
  OutboxEntry(
    id: id, userId: user, kind: "workout", payload: .object(["id": .string(id)]),
    createdAt: EpochMillis(at))
}

private func deadEntry(_ id: String, user: String = "u1", at: Int64 = 0) -> DeadEntry {
  DeadEntry(entry: entry(id, user: user, at: at), reason: .refused, failure: .server(code: "23514"), at: EpochMillis(0))
}

/// Store mà `purge` hỏng `purgeFailures` lần đầu — đĩa còn hàng của tài
/// khoản đã xoá trong lúc worker tưởng đã bỏ xong.
private actor FailingPurgeStore: OutboxPersistence {
  private(set) var pending: [OutboxEntry]
  private(set) var dead: [DeadEntry]
  private var purgeFailures: Int
  private(set) var purgeCalls = 0

  init(pending: [OutboxEntry], dead: [DeadEntry] = [], purgeFailures: Int) {
    self.pending = pending
    self.dead = dead
    self.purgeFailures = purgeFailures
  }

  struct Failure: Error {}

  func load() -> Outbox { Outbox(pending: pending, dead: dead) }

  func persist(_ outbox: Outbox, settled: Set<String>) {
    let finished = settled.union(outbox.dead.map(\.entry.id)).subtracting(outbox.pending.map(\.id))
    pending.removeAll { finished.contains($0.id) }
    for e in outbox.pending {
      if let i = pending.firstIndex(where: { $0.id == e.id }) { pending[i] = e } else { pending.append(e) }
    }
    let queued = Set(outbox.pending.map(\.id))
    dead.removeAll { queued.contains($0.entry.id) }
    for d in outbox.dead where !dead.contains(where: { $0.entry.id == d.entry.id }) { dead.append(d) }
  }

  func purge(userId: String) throws -> Int {
    purgeCalls += 1
    if purgeFailures > 0 {
      purgeFailures -= 1
      throw Failure()
    }
    let n = pending.filter { $0.userId == userId }.count
    pending.removeAll { $0.userId == userId }
    dead.removeAll { $0.entry.userId == userId }
    return n
  }
}

/// Cổng ngủ: lượt chờ backoff đứng yên tới khi test mở — chứng minh việc
/// mới đánh thức nó chứ không phải đồng hồ chạy hết.
private actor SleepGate {
  private(set) var calls = 0
  private var released = false
  private var held: [CheckedContinuation<Void, Never>] = []

  func sleep(_ ms: Int64) async {
    calls += 1
    if released { return }
    await withCheckedContinuation { held.append($0) }
  }

  func release() {
    released = true
    let h = held
    held = []
    for c in h { c.resume() }
  }
}

@MainActor
private func eventually(_ condition: @MainActor () async -> Bool) async {
  for _ in 0..<500 where !(await condition()) {
    try? await Task.sleep(for: .milliseconds(2))
  }
}

@MainActor
struct UiSyncBugfixTests {
  /// `retryDead` chỉ động vào bản ghi của người đang đăng nhập: hồi sinh
  /// lúc mở app / nút Retry ở Lab không đưa bản ghi đỗ lại của tài khoản
  /// khác về hàng chờ (mất dấu `dead` của họ).
  @Test func retryDeadOnlyForSignedInOwner() async {
    let store = InMemoryOutboxStore()
    try? await store.persist(
      Outbox(pending: [], dead: [deadEntry("mine"), deadEntry("theirs", user: "u9")]), settled: [])
    let server = FakeServer()
    let w = SyncWorker(
      store: store, remote: server, clock: ManualClock(), online: true, signedInUser: "u1",
      sleep: { _ in })
    w.kick()
    await w.settle()
    #expect(await w.retryDead(id: "theirs") == false)
    #expect(w.outbox.dead.map(\.entry.id).sorted() == ["mine", "theirs"])
    #expect(await w.retryDead(id: "mine"))
    await w.settle()
    #expect(await server.attempts == ["mine"])
    #expect(w.outbox.dead.map(\.entry.id) == ["theirs"], "của người khác còn nguyên dấu dead")
    // Chưa đăng nhập: không ai được gửi lại.
    w.setSignedInUser(nil)
    #expect(await w.retryDead(id: "theirs") == false)
  }

  /// Nhiều bản ghi `dead` đưa về liên tiếp giữ thứ tự TẠO (hồi sinh lúc mở
  /// app), không đảo ngược vì chèn đầu làn từng cái.
  @Test func retryDeadKeepsCreationOrder() {
    var box = Outbox(
      pending: [entry("p", at: 300)],
      dead: [deadEntry("d1", at: 100), deadEntry("d2", at: 200)])
    let r1 = box.retryDead(id: "d1")
    let r2 = box.retryDead(id: "d2")
    #expect(r1 && r2)
    #expect(box.pending.map(\.id) == ["d1", "d2", "p"])
  }

  /// `purge` xuống đĩa hỏng: hàng của tài khoản đã xoá không hồi sinh vào
  /// bộ nhớ ở lượt nạp kế, và lượt nạp ấy thử bỏ lại trên đĩa.
  @Test func failedPurgeDoesNotResurrectDeletedAccount() async {
    let store = FailingPurgeStore(
      pending: [entry("gone", user: "u9"), entry("mine")],
      dead: [deadEntry("gone-dead", user: "u9")], purgeFailures: 1)
    let server = FakeServer()
    let w = SyncWorker(
      store: store, remote: server, clock: ManualClock(), online: true, signedInUser: "u1",
      sleep: { _ in })
    #expect(await w.purge(userId: "u9") == 0, "chưa nạp nên bộ nhớ chưa có hàng nào để bỏ")
    await w.settle()
    #expect(await server.attempts == ["mine"], "hàng của tài khoản đã xoá không được gửi")
    #expect(w.outbox.pending.isEmpty)
    #expect(w.outbox.dead.isEmpty)
    #expect(await store.pending.isEmpty, "lượt nạp đã thử purge lại và đĩa sạch")
    #expect(await store.dead.isEmpty)
    #expect(await store.purgeCalls == 2)
  }

  /// Đầu hàng đang backoff, người dùng gửi lại một bản ghi `dead` tạo
  /// TRƯỚC nó: bản ghi ấy đi ngay, không chờ hết backoff (cổng ngủ chưa mở).
  @Test func retryDeadWakesBackoffWait() async {
    let store = InMemoryOutboxStore([entry("a", at: 100)])
    try? await store.persist(Outbox(pending: [entry("a", at: 100)], dead: [deadEntry("d", at: 0)]), settled: [])
    let server = FakeServer()
    await server.script("a", .fail(.server(code: nil)))
    let clock = ManualClock()
    let gate = SleepGate()
    let w = SyncWorker(
      store: store, remote: server, clock: clock, online: true, signedInUser: "u1",
      sleep: { ms in await gate.sleep(ms) })
    w.kick()
    await eventually { await gate.calls == 1 }
    #expect(await server.attempts == ["a"])
    #expect(await w.retryDead(id: "d"))
    await eventually { await server.attempts == ["a", "d"] }
    #expect(await server.attempts == ["a", "d"], "gửi lại bằng tay không chờ backoff của đầu hàng")
    clock.advance(10_000)
    await gate.release()
    await w.settle()
    #expect(await server.attempts == ["a", "d", "a"])
    #expect(w.pendingCount == 0)
  }

  /// Đăng xuất lúc đang chờ backoff: về ngay, không đợi hết lịch thử lại.
  @Test func signOutWakesBackoffWait() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    await server.script("a", .fail(.server(code: nil)))
    let gate = SleepGate()
    let w = SyncWorker(
      store: store, remote: server, clock: ManualClock(), online: true, signedInUser: "u1",
      sleep: { ms in await gate.sleep(ms) })
    w.kick()
    await eventually { await gate.calls == 1 }
    #expect(await w.signOut() == 1)
    await gate.release()
  }

  /// Mốc tắt dải "không gửi được" theo tài khoản: người trước tắt 3 lần
  /// không giấu dải của người sau.
  @Test func deadBannerAckIsPerAccount() {
    let stored = DeadBannerAck.stored(userId: "U1", count: 3)
    #expect(DeadBannerAck.count(stored: stored, userId: "u1") == 3)
    #expect(DeadBannerAck.count(stored: stored, userId: "u2") == 0)
    #expect(DeadBannerAck.count(stored: stored, userId: nil) == 0)
    #expect(!DeadBannerAck.shouldShow(deadCount: 3, stored: stored, userId: "u1"))
    #expect(DeadBannerAck.shouldShow(deadCount: 4, stored: stored, userId: "u1"))
    #expect(DeadBannerAck.shouldShow(deadCount: 1, stored: stored, userId: "u2"))
    #expect(DeadBannerAck.count(stored: "rác", userId: "u1") == 0)
    #expect(DeadBannerAck.stored(userId: nil, count: 2) == "")
  }

  /// Vòng eo trên tấm so sánh theo inch khi tài khoản dùng inch, như màn
  /// Số đo — cân đã theo lb từ trước, vòng eo từng kẹt cm.
  @Test func waistTextFollowsLengthUnit() {
    #expect(ProgressPhotos.waistText(80.25) == "80.25cm")
    #expect(ProgressPhotos.waistText(80.25, unit: .inches) == "31.6in")
    #expect(ProgressPhotos.waistDeltaText(-2.54, unit: .inches) == "-1in")
    #expect(ProgressPhotos.waistDeltaText(1.5) == "+1.5cm")
    #expect(ProgressPhotos.waistDeltaText(nil, unit: .inches) == "—")
  }
}

/// Nơi lưu ý luôn trả một ý khôi phục — dựng cảnh `restore` sau `clear`.
private final class StubIntentPersistence: StateIntentPersistence, @unchecked Sendable {
  let intent: StateIntent
  init(_ intent: StateIntent) { self.intent = intent }
  func load() throws -> [StateIntent] { [intent] }
  func save(_ intents: [StateIntent]) throws {}
}

@MainActor
struct StateWriterAdoptBugfixTests {
  /// Ý khôi phục mang cờ bay của lượt mồ côi: `adopt` gắn `send` và lượt cũ
  /// về thì ý được gửi — trước đây `adopt` từ chối và ý đứng yên mãi.
  @Test func adoptDuringOrphanFlightStillSends() async {
    let w = StateWriter(environment: .init(online: { true }, isOffline: { _ in false }))
    w.attachPersistence(
      StubIntentPersistence(StateIntent(key: "k", desired: false, server: true)))
    // Lượt cũ của khoá k đang bay thì đăng xuất (`clear`): ý khôi phục về
    // sau mang cờ bay của lượt mồ côi ấy.
    var release: CheckedContinuation<Void, Never>?
    w.set(key: "k", value: true, server: false) { _ in
      await withCheckedContinuation { release = $0 }
      return .ok
    }
    for _ in 0..<20 where release == nil { await Task.yield() }
    w.clear()
    w.restore()
    #expect(w.pending("k") == false)
    var sent: [Bool] = []
    #expect(w.adopt(key: "k", server: true) { v in sent.append(v); return .ok })
    #expect(sent.isEmpty, "chưa gửi song song với lượt cũ")
    release?.resume()
    for _ in 0..<50 where w.size > 0 { await Task.yield() }
    #expect(sent == [false], "lượt cũ về là ý khôi phục được gửi")
    #expect(w.size == 0)
  }

  /// `clear` (đăng xuất) bỏ cả lời báo của người vừa rời đi.
  @Test func clearDropsNotice() async {
    struct Boom: Error {}
    let w = StateWriter(environment: .init(online: { true }, isOffline: { _ in false }))
    w.set(key: "k", value: true, server: false) { _ in throw Boom() }
    for _ in 0..<50 where w.notice == nil { await Task.yield() }
    #expect(w.notice == .failed)
    w.clear()
    #expect(w.notice == nil)
  }
}

/// Auth giả: `signOut` đứng ở cổng tới khi test mở, sự kiện bắn tay.
private final class GatedAuth: AuthAPI, @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: AsyncStream<(AuthEvent, AuthSession?)>.Continuation?
  private var gate: CheckedContinuation<Void, Never>?
  private(set) var signOutStarted = false

  func emit(_ e: AuthEvent, _ s: AuthSession?) { lock.withLock { continuation }?.yield((e, s)) }
  func currentSession() async throws -> AuthSession? { nil }
  func stateChanges() -> AsyncStream<(AuthEvent, AuthSession?)> {
    AsyncStream { c in lock.withLock { continuation = c } }
  }
  func signUp(email: String, password: String, name: String) async throws {}
  func signIn(email: String, password: String) async throws {}
  func signInWithApple(identityToken: String, rawNonce: String) async throws {}
  func resetPassword(email: String) async throws {}
  func updatePassword(_ password: String) async throws {}
  func signOut() async throws {
    await withCheckedContinuation { c in
      lock.withLock {
        signOutStarted = true
        gate = c
      }
    }
  }
  func releaseSignOut() {
    lock.withLock {
      gate?.resume()
      gate = nil
    }
  }
}

@MainActor
struct SessionSignOutRaceTests {
  /// Phiên mới mở trong lúc chờ server đăng xuất: `signOut()` về muộn
  /// không đè phiên mới thành signedOut, không dọn lần hai.
  @Test func signOutDoesNotOverwriteNewSession() async {
    let api = GatedAuth()
    let store = SessionStore(api: api)
    var cleanups = 0
    store.onSignedOut { cleanups += 1 }
    await store.start()
    let alice = AuthSession(userId: "u-alice", email: nil)
    let bob = AuthSession(userId: "u-bob", email: nil)
    api.emit(.signedIn, alice)
    await eventually { store.session?.userId == "u-alice" }
    let signingOut = Task { await store.signOut() }
    await eventually { api.signOutStarted }
    api.emit(.signedIn, bob)
    await eventually { store.session?.userId == "u-bob" && cleanups == 1 }
    api.releaseSignOut()
    await signingOut.value
    #expect(store.session?.userId == "u-bob")
    #expect(cleanups == 1)
  }
}

import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

private func entry(_ id: String, user: String = "u1") -> OutboxEntry {
  OutboxEntry(id: id, userId: user, kind: "workout", payload: .object(["id": .string(id)]), createdAt: EpochMillis(0))
}

@MainActor
private func worker(
  _ store: InMemoryOutboxStore, _ server: FakeServer, _ clock: ManualClock = ManualClock(),
  online: Bool = true, user: String? = "u1"
) -> SyncWorker {
  SyncWorker(store: store, remote: server, clock: clock, online: online, signedInUser: user, sleep: clock.sleeper)
}

@MainActor
private func run(_ w: SyncWorker) async {
  w.kick()
  await w.settle()
}

@MainActor
struct SyncWorkerTests {
  /// Gửi theo đúng thứ tự tạo, đĩa rỗng khi xong.
  @Test func drainsInOrder() async {
    let store = InMemoryOutboxStore([entry("a"), entry("b"), entry("c")])
    let server = FakeServer()
    let w = worker(store, server)
    await run(w)
    #expect(await server.attempts == ["a", "b", "c"])
    #expect(await store.pending.isEmpty)
    #expect(w.pendingCount == 0)
  }

  /// Offline: không gửi gì, không mất gì. Có mạng lại: gửi.
  @Test func offlineHoldsThenSendsWhenOnline() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    let w = worker(store, server, online: false)
    await run(w)
    #expect(await server.attempts.isEmpty)
    #expect(await store.pending.map(\.id) == ["a"])
    w.setOnline(true)
    await w.settle()
    #expect(await server.rows.keys.sorted() == ["a"])
    #expect(await store.pending.isEmpty)
  }

  /// Lỗi tạm: giữ đầu hàng, ngủ theo lịch (1 s, 2 s), gửi lại cùng id, thành.
  /// Hàng sau không vượt lên — một làn tuần tự.
  @Test func transientFailureBacksOffThenSucceeds() async {
    let store = InMemoryOutboxStore([entry("a"), entry("b")])
    let server = FakeServer()
    await server.script("a", .fail(.server(code: nil)), .fail(.server(code: "503")))
    let clock = ManualClock()
    let w = worker(store, server, clock)
    await run(w)
    #expect(await server.attempts == ["a", "a", "a", "b"])
    #expect(clock.slept == [1000, 2000])
    #expect(await store.pending.isEmpty)
    #expect(w.deadCount == 0)
  }

  /// Lỗi vĩnh viễn (CHECK constraint): sang `dead` ngay, nằm trên đĩa để còn
  /// báo, và KHÔNG chặn hàng sau.
  @Test func permanentFailureGoesDeadAndUnblocks() async {
    let store = InMemoryOutboxStore([entry("a"), entry("b")])
    let server = FakeServer()
    await server.script("a", .fail(.server(code: "23514")))
    let w = worker(store, server)
    await run(w)
    #expect(await server.attempts == ["a", "b"])
    #expect(await store.dead.map(\.entry.id) == ["a"])
    #expect(await store.dead.first?.reason == .refused)
    #expect(await store.pending.isEmpty)
  }

  /// Hết ngân sách lỗi tạm: `exhausted`, có trên đĩa.
  @Test func transientBudgetRunsOut() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    for _ in 0..<10 { await server.script("a", .fail(.server(code: "XX000"))) }
    let w = worker(store, server)
    await run(w)
    #expect(await store.dead.first?.reason == .exhausted)
    #expect(await server.rows.isEmpty)
    #expect(w.deadCount == 0 && w.pendingCount == 1, "chưa bị từ chối: vẫn là bản ghi chờ gửi")
  }

  /// 22/12: hết lượt thử không phải là mất. Ra tiền cảnh, đăng nhập lại hay có mạng lại thì gửi tiếp, đúng thứ tự.
  @Test func exhaustedEntriesAreSentAgainInOrder() async {
    let store = InMemoryOutboxStore([entry("a"), entry("b"), entry("c")])
    let server = FakeServer()
    for id in ["a", "b"] { for _ in 0..<4 { await server.script(id, .fail(.server(code: "XX000"))) } }
    let w = worker(store, server)
    await run(w)
    #expect(await store.dead.map(\.entry.id) == ["a", "b"])
    #expect(await server.rows.keys.sorted() == ["c"])
    w.resume()
    await w.settle()
    #expect(await server.attempts.suffix(2) == ["a", "b"])
    #expect(await server.rows.keys.sorted() == ["a", "b", "c"])
    #expect(w.pendingCount == 0)
    #expect(await store.dead.isEmpty)
  }

  /// Timeout sau khi server ĐÃ ghi: worker gửi lại cùng id, server bỏ trùng —
  /// một hàng, không phải hai.
  @Test func lostResponseRetriesWithoutDuplicating() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    await server.script("a", .lostResponse)
    let w = worker(store, server)
    await run(w)
    #expect(await server.attempts == ["a", "a"])
    #expect(await server.rows.count == 1)
    #expect(await store.pending.isEmpty)
  }

  /// Màn tập chốt buổi trong lúc worker đang gửi: `kick` làm lượt đang chạy
  /// nạp lại, buổi mới đi luôn trong lượt ấy.
  @Test func pickUpWorkAppendedMidDrain() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    await server.script("a", .fail(.server(code: nil)))
    let clock = ManualClock()
    let w = worker(store, server, clock)
    w.kick()
    await store.append(entry("late"))
    w.kick()
    await w.settle()
    #expect(await server.rows.keys.sorted() == ["a", "late"])
    #expect(await store.pending.isEmpty)
  }

  /// Chốt buổi đúng lúc worker đang đọc đĩa: lượt ấy cầm bản chụp cũ (không
  /// có buổi mới) và thấy hàng rỗng. Nó phải nạp lại trước khi dừng — không
  /// thì buổi nằm chờ tới lần app ra tiền cảnh hay có mạng lại.
  @Test func kickDuringLoadIsNotLost() async {
    let store = InMemoryOutboxStore()
    let server = FakeServer()
    let w = worker(store, server)
    await store.holdLoads()
    w.kick()
    while await store.parked < 1 { await Task.yield() }
    await store.append(entry("late"))
    await store.release()
    w.kick()
    await w.settle()
    #expect(await server.rows.keys.sorted() == ["late"])
  }

  /// Bản ghi của tài khoản khác ở đầu hàng: không gửi, không chặn, và vẫn nằm
  /// trên đĩa cho chủ của nó (AUD-06).
  @Test func otherAccountIsNeverSentButKept() async {
    let store = InMemoryOutboxStore([entry("x", user: "someone-else"), entry("a")])
    let server = FakeServer()
    let w = worker(store, server)
    await run(w)
    #expect(await server.attempts == ["a"])
    #expect(await store.dead.isEmpty)
    #expect(await store.pending.map(\.id) == ["x"])
    #expect(w.pendingCount == 0)
  }

  @Test func notSignedInSendsNothing() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    let w = worker(store, server, user: nil)
    await run(w)
    #expect(await server.attempts.isEmpty)
    #expect(await store.pending.count == 1)
  }

  /// Ghi đĩa hỏng sau khi gửi thành: bộ nhớ vẫn đúng, worker không gửi lại
  /// trong lượt này, và lần ghi sau đưa đĩa về đúng.
  @Test func persistFailureDoesNotResendOrLose() async {
    let store = InMemoryOutboxStore([entry("a"), entry("b")])
    let server = FakeServer()
    await store.failNext()
    let w = worker(store, server)
    await run(w)
    #expect(await server.attempts == ["a", "b"])
    #expect(await store.pending.isEmpty, "lần ghi sau mang theo `a` đã xong")
    #expect(w.unsaved == nil)
  }

  /// Ghi đĩa hỏng sau lần gửi CUỐI: không có bước nào sau đó mang nó theo.
  /// Lượt kế (có hàng mới, có mạng lại) phải ghi lại — và không gửi lại `a`
  /// dù đĩa vẫn còn nó.
  @Test func failedFinalPersistIsRetriedNotResent() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    await store.failNext(2)  // ghi sau lần gửi, và lần ghi lại ở bước idle
    let w = worker(store, server)
    await run(w)
    #expect(w.unsaved != nil)
    #expect(await store.pending.map(\.id) == ["a"])
    await run(w)
    #expect(await server.attempts == ["a"])
    #expect(await store.pending.isEmpty)
    #expect(w.unsaved == nil)
  }

  /// App chết sau khi gửi thành nhưng trước khi ghi đĩa: lần mở sau gửi lại
  /// cùng id — ít nhất một lần, và server bỏ trùng nên vẫn một hàng.
  @Test func crashBeforePersistResendsSameId() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    await store.failNext(2)  // mọi lần ghi của lượt này hỏng = app chết trước khi ghi
    let first = worker(store, server)
    await run(first)
    #expect(await store.pending.map(\.id) == ["a"], "đĩa chưa kịp ghi")
    let reopened = worker(store, server)
    await run(reopened)
    #expect(await server.attempts == ["a", "a"])
    #expect(await server.rows.count == 1)
    #expect(await store.pending.isEmpty)
  }

  /// AUD-06: đăng xuất ĐỖ hàng đợi — trên đĩa còn nguyên; màn hình không đếm khi
  /// không ai đăng nhập; chính chủ đăng nhập lại thì gửi.
  @Test func signOutParksQueueAndOwnerSendsItLater() async {
    let store = InMemoryOutboxStore([entry("a"), entry("b")])
    let server = FakeServer()
    let w = worker(store, server, online: false)
    await run(w)
    #expect(await w.signOut() == 2)
    #expect(await store.pending.map(\.id) == ["a", "b"])
    #expect(w.pendingCount == 0)
    w.setOnline(true)
    w.setSignedInUser("u1")
    await w.settle()
    #expect(await server.attempts == ["a", "b"])
    #expect(await store.pending.isEmpty)
  }

  /// #335: người khác đăng nhập sau không thấy / không gửi bản ghi đỗ của người trước.
  @Test func anotherUserNeverSeesParkedEntries() async {
    let store = InMemoryOutboxStore([entry("x", user: "u9")])
    let server = FakeServer()
    let w = worker(store, server)
    await run(w)
    #expect(await server.attempts.isEmpty)
    #expect(w.pendingCount == 0)
    #expect(w.deadCount == 0)
    #expect(await store.pending.map(\.id) == ["x"])
  }

  /// R2-OPS-03: bản ghi bị server từ chối phát một sự cố (loại, lý do, mã) cho app báo lên Sentry.
  @Test func refusedEntryRaisesAnIncident() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    await server.script("a", .fail(.server(code: "23514")))
    let w = worker(store, server)
    var seen: [SyncWorker.Incident] = []
    w.onIncident = { seen.append($0) }
    await run(w)
    #expect(seen == [.dead(kind: entry("a").kind, reason: .refused, code: "23514")])
  }

  /// Tài khoản bị xoá: bỏ hẳn bản ghi của nó trên máy, giữ của người khác.
  @Test func purgeDropsOnlyTheDeletedAccount() async {
    let store = InMemoryOutboxStore([entry("x", user: "u9"), entry("a")])
    let w = worker(store, FakeServer(), online: false)
    await run(w)
    #expect(await w.purge(userId: "u9") == 1)
    #expect(await store.pending.map(\.id) == ["a"])
    #expect(w.outbox.pending.map(\.id) == ["a"])
  }

  /// R2-SYNC-02: hàng không giải mã được hiện ra — Lab thấy số lượng, app báo
  /// một sự cố khi số lượng tăng, không báo lại cùng một số ở lần nạp sau.
  @Test func undecodableRowsAreCountedAndReportedOncePerRise() async {
    let store = InMemoryOutboxStore()
    await store.setUndecodable(2)
    let w = worker(store, FakeServer())
    var seen: [SyncWorker.Incident] = []
    w.onIncident = { seen.append($0) }
    await run(w)
    #expect(w.undecodableCount == 2)
    #expect(seen == [.undecodable(count: 2)])
    await run(w)
    #expect(seen == [.undecodable(count: 2)], "cùng số lượng: không báo lại")
    await store.setUndecodable(3)
    await run(w)
    #expect(seen == [.undecodable(count: 2), .undecodable(count: 3)])
    #expect(w.undecodableCount == 3)
  }

  /// R2-SYNC-03: lần nạp đầu cắt bảng `dead`; lần nạp sau không cắt lại.
  @Test func firstLoadPrunesDeadOnce() async {
    let store = InMemoryOutboxStore([entry("a")])
    let w = worker(store, FakeServer())
    await run(w)
    #expect(await store.pruneCalls == 1)
    await run(w)
    #expect(await store.pruneCalls == 1)
  }

  /// AUD-62: bản ghi đã bỏ cuộc gửi lại được qua worker — cùng id, lên server,
  /// không cần nhập lại; đĩa hết hàng `dead` của nó.
  @Test func retryDeadResendsWithTheSameId() async {
    let store = InMemoryOutboxStore([entry("a")])
    let server = FakeServer()
    await server.script("a", .fail(.server(code: "23514")))
    let w = worker(store, server)
    await run(w)
    #expect(w.deadCount == 1)
    #expect(await store.dead.map(\.entry.id) == ["a"])
    #expect(await w.retryDead(id: "a"))
    await w.settle()
    #expect(await server.attempts == ["a", "a"], "gửi lại cùng id")
    #expect(await server.rows.keys.sorted() == ["a"])
    #expect(w.deadCount == 0)
    #expect(await store.dead.isEmpty)
    #expect(await store.pending.isEmpty)
    #expect(await w.retryDead(id: "nope") == false)
  }
}

/// Đầu-cuối trong Core: màn tập chốt → outbox → worker → server.
@MainActor
struct WorkoutToServerTests {
  @Test func finishedWorkoutReachesServerOnce() async throws {
    let rows = [PlannedSet(key: "b1", exerciseId: "ex", exerciseName: "Bench", ordinal: 1, of: 1, weightKg: 60, reps: 8, plannedRest: 0)]
    let outbox = InMemoryOutboxStore()
    let server = FakeServer()
    let w = worker(outbox, server, online: false)
    let days = BridgingStore(outbox: outbox)
    let c = WorkoutSessionController(
      plan: .init(date: LocalDate("2026-10-05")!, templateId: "t", templateName: "Push", rows: rows),
      userId: "u1", store: days, clock: FixedWallClock(iso8601: "2026-10-05T10:00:00Z"),
      timeZone: TimeZone(identifier: "UTC")!, makeId: { "sess-1" }, onEnqueued: { _ in w.kick() })
    await c.load()
    await c.toggle("b1")
    _ = try await c.finish()
    await w.settle()
    #expect(await server.rows.isEmpty, "offline: đã lưu trên máy, chưa gửi")
    #expect(await outbox.pending.map(\.id) == ["sess-1"])

    w.setOnline(true)
    await w.settle()
    let row = await server.rows["sess-1"]?.payload
    #expect(row?["id"] == .string("sess-1"))
    #expect(row?["volume_load"] == .number(480))
    #expect(await outbox.pending.isEmpty)
  }

  // MARK: - Việc cuối lượt (AUD-50, R2-SYNC-04)

  /// Lượt gửi 5 entry thì `drainCompleted` chạy đúng MỘT lần, sau khi mọi
  /// entry đã gửi.
  @Test func drainCompletedFiresOncePerDrain() async {
    let store = InMemoryOutboxStore([entry("a"), entry("b"), entry("c"), entry("d"), entry("e")])
    let writer = CountingWriter()
    let clock = ManualClock()
    let w = SyncWorker(store: store, remote: writer, clock: clock, online: true, signedInUser: "u1", sleep: clock.sleeper)
    await run(w)
    #expect(await writer.sent == ["a", "b", "c", "d", "e"])
    #expect(await writer.drainCompletions == 1)
    // Lượt thứ hai (hàng mới tới sau) báo thêm một lần nữa.
    await store.append(entry("f"))
    w.kick()
    await w.settle()
    #expect(await writer.drainCompletions == 2)
  }

  /// Lượt trống hay ngoại tuyến (không gửi được gì) thì không báo xong lượt.
  @Test func noDrainCompletedWithoutASend() async {
    let empty = InMemoryOutboxStore([])
    let writer = CountingWriter()
    let clock = ManualClock()
    let w = SyncWorker(store: empty, remote: writer, clock: clock, online: true, signedInUser: "u1", sleep: clock.sleeper)
    await run(w)
    #expect(await writer.drainCompletions == 0)

    let held = InMemoryOutboxStore([entry("a")])
    let offline = SyncWorker(
      store: held, remote: writer, clock: clock, online: false, signedInUser: "u1", sleep: clock.sleeper)
    await run(offline)
    #expect(await writer.drainCompletions == 0)
    offline.setOnline(true)
    await offline.settle()
    #expect(await writer.drainCompletions == 1)
  }

  /// D-04: hàng mới tới + `kick()` trong lúc việc cuối lượt (`drainCompleted`)
  /// đang chạy không bị nuốt — lượt hiện tại phải nạp và gửi nó, rồi báo
  /// xong lượt thêm một lần cho phần việc mới.
  @Test func kickDuringDrainCompletedIsNotLost() async {
    let store = InMemoryOutboxStore([entry("a")])
    let writer = GatedDrainWriter()
    let clock = ManualClock()
    let w = SyncWorker(store: store, remote: writer, clock: clock, online: true, signedInUser: "u1", sleep: clock.sleeper)
    w.kick()
    while await writer.drainStarts == 0 { await Task.yield() }
    await store.append(entry("late"))
    w.kick()
    await writer.releaseFirstDrain()
    await w.settle()
    #expect(await writer.sent == ["a", "late"])
    #expect(await writer.drainCompletions == 2)
    #expect(await store.pending.isEmpty)
    #expect(w.pendingCount == 0)
  }
}

/// Writer đếm lần gửi và lần báo xong lượt.
private actor CountingWriter: RemoteWriter {
  private(set) var sent: [String] = []
  private(set) var drainCompletions = 0

  func send(_ entry: OutboxEntry) async throws(WriteFailure) { sent.append(entry.id) }
  func drainCompleted() async { drainCompletions += 1 }
}

/// Writer giữ lần `drainCompleted` đầu tiên ở một cổng để test chèn hàng mới
/// đúng cửa sổ lost-wakeup.
private actor GatedDrainWriter: RemoteWriter {
  private(set) var sent: [String] = []
  private(set) var drainStarts = 0
  private(set) var drainCompletions = 0
  private var gate: CheckedContinuation<Void, Never>?

  func send(_ entry: OutboxEntry) async throws(WriteFailure) { sent.append(entry.id) }

  func drainCompleted() async {
    drainStarts += 1
    if drainStarts == 1 {
      await withCheckedContinuation { gate = $0 }
    }
    drainCompletions += 1
  }

  func releaseFirstDrain() {
    gate?.resume()
    gate = nil
  }
}

/// `WorkoutStore` mà `commitFinish` đẩy hàng vào cùng `InMemoryOutboxStore` mà
/// worker đọc — thứ mà một database chung làm ở bản GRDB (#264).
private actor BridgingStore: WorkoutStore {
  let outbox: InMemoryOutboxStore
  var days: [String: DayState] = [:]
  init(outbox: InMemoryOutboxStore) { self.outbox = outbox }
  func loadDay(_ key: String) async throws -> DayState? { days[key] }
  func saveDay(_ key: String, _ state: DayState, userId: String) async throws { days[key] = state }
  func commitFinish(_ key: String, _ state: DayState, _ entry: OutboxEntry) async throws -> Bool {
    days[key] = state
    await outbox.append(entry)
    return true
  }
  func commitDelete(sessionId: String, _ entry: OutboxEntry) async throws {
    await outbox.append(entry)
  }
}

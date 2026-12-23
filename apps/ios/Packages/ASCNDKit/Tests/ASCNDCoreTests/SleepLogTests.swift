@testable import ASCNDCore
import Foundation
import Testing

/// Ghi giấc ngủ (#527, `log-sleep`). Golden: `sleep-window.ts` / `plausible.ts`
/// / `health-owned.ts` @ fac9ac2 biên dịch + các khối của màn chép nguyên văn
/// (`gen-sleep-log.mjs`).
struct SleepLogGoldenTests {
  static func golden() throws -> JSONValue {
    let url = try #require(Bundle.module.url(forResource: "sleep-log-golden", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
  }

  static func array(_ v: JSONValue?) -> [JSONValue] {
    if case .array(let a)? = v { return a }
    return []
  }

  static func int(_ v: JSONValue?) -> Int? { v?.doubleValue.map { Int($0) } }

  static func clock(_ v: JSONValue?) -> SleepLog.Clock? {
    let a = array(v)
    guard a.count == 2, let h = int(a[0]), let m = int(a[1]) else { return nil }
    return SleepLog.Clock(hour: h, minute: m)
  }

  static func text(_ v: JSONValue?) -> String {
    if case .string(let s)? = v { return s }
    return ""
  }

  @Test func boundsMatchRN() throws {
    let b = try Self.golden()["BOUNDS"]
    #expect(SleepLog.durationBounds.lowerBound == b?["duration"]?["min"]?.doubleValue)
    #expect(SleepLog.durationBounds.upperBound == b?["duration"]?["max"]?.doubleValue)
    #expect(SleepLog.stageBounds.lowerBound == b?["stage"]?["min"]?.doubleValue)
    #expect(SleepLog.stageBounds.upperBound == b?["stage"]?["max"]?.doubleValue)
  }

  /// `sleepSpan` ở 4 múi giờ, gồm hai ngày đổi giờ của New York.
  @Test func sleepSpanMatchesRN() throws {
    let cases = Self.array(try Self.golden()["span"])
    #expect(cases.count == 600)
    for c in cases {
      guard case .string(let id)? = c["tz"], let tz = TimeZone(identifier: id),
        let ref = c["ref"]?.doubleValue, let bed = Self.clock(c["bed"]), let wake = Self.clock(c["wake"])
      else {
        Issue.record("ca hỏng: \(c)")
        continue
      }
      let s = SleepLog.span(bed: bed, wake: wake, ref: EpochMillis(Int64(ref)), in: tz)
      #expect(Double(s.bed.millis) == c["bedAt"]?.doubleValue, "\(c)")
      #expect(Double(s.wake.millis) == c["wakeAt"]?.doubleValue, "\(c)")
      #expect(s.minutes == Self.int(c["minutes"]), "\(c)")
    }
  }

  /// Thời lượng / ô giai đoạn / tổng vượt / hàng ghi.
  @Test func stageChecksMatchRN() throws {
    let cases = Self.array(try Self.golden()["stage"])
    #expect(cases.count == 300)
    for c in cases {
      let texts = [Self.text(c["deep"]), Self.text(c["rem"]), Self.text(c["light"])]
      let minutes = try #require(Self.int(c["duration"]))
      #expect(SleepLog.durationBad(minutes) == (c["durationBad"] == .bool(true)), "\(c)")
      let bad = c["stageBad"] == .bool(true)
      #expect(texts.allSatisfy(SleepLog.stageOK) == !bad, "\(c)")
      #expect(SleepLog.stageSum(texts) == c["stageSum"]?.doubleValue, "\(c)")
      let want: SleepLog.StageProblem? =
        bad ? .outOfRange
        : c["stagesOverrun"] == .bool(true)
          ? .overrun(sum: c["stageSum"]?.doubleValue ?? .nan, total: minutes) : nil
      #expect(SleepLog.stageProblem(texts, minutes: minutes) == want, "\(c)")
      let span = SleepLog.Span(bed: EpochMillis(Int64(0)), wake: EpochMillis(Int64(minutes) * 60_000), minutes: minutes)
      let row = SleepLog.row(userId: "u1", span: span, quality: 8, stages: texts)
      for k in SleepLog.stageColumns {
        #expect(row[k]?.doubleValue == c["row"]?[k]?.doubleValue, "\(k) \(c)")
      }
    }
  }

  /// `sleepRowToReplace`: hàng đầu tiên chồng lấn; mốc hỏng bị bỏ qua.
  @Test func replaceMatchesRN() throws {
    let cases = Self.array(try Self.golden()["replace"])
    #expect(cases.count == 150)
    #expect(cases.contains { $0["expected"] != .null })
    for c in cases {
      let got = SleepLog.replaceId(bed: Self.text(c["bedtime"]), wake: Self.text(c["waketime"]), rows: Self.array(c["rows"]))
      let want: String? = if case .string(let s)? = c["expected"] { s } else { nil }
      #expect(got == want, "\(c)")
    }
  }

  /// Đêm của Health: nhận ra nguồn, giai đoạn của Health, số thứ bị sửa.
  @Test func healthMatchesRN() throws {
    let cases = Self.array(try Self.golden()["health"])
    #expect(cases.count == 200)
    for c in cases {
      let night = c["night"]
      #expect(SleepLog.fromHealth(night) == (c["fromHealth"] == .bool(true)), "\(c)")
      var want: [String: Double] = [:]
      if case .object(let o)? = c["stages"] {
        for (k, v) in o { if let d = v.doubleValue { want[k] = d } }
      }
      #expect(SleepLog.healthStages(night) == want, "\(c)")
      let typed = Self.array(c["typed"]).map { Self.text($0) }
      let bed = try #require(c["bedAt"]?.doubleValue)
      let wake = try #require(c["wakeAt"]?.doubleValue)
      let span = SleepLog.Span(bed: EpochMillis(Int64(bed)), wake: EpochMillis(Int64(wake)), minutes: 0)
      #expect(SleepLog.healthChanges(night: night, typed: typed, span: span) == Self.int(c["changes"]), "\(c)")
    }
  }
}

/// Kho hàng giả: `sleep_logs` + `daily_logs` trong bộ nhớ.
private final class Rows: RowStore, @unchecked Sendable {
  private let lock = NSLock()
  private var _sleeps: [JSONValue]
  private var _inserted: [[String: JSONValue]] = []
  private var _updated: [(String, [String: JSONValue])] = []
  var failWrite = false
  var neverSent = false
  var vanished = false
  var failRead = false

  init(sleeps: [JSONValue] = []) { _sleeps = sleeps }

  var inserted: [[String: JSONValue]] { lock.withLock { _inserted } }
  var updatedIds: [String] { lock.withLock { _updated.map(\.0) } }
  var updates: [[String: JSONValue]] { lock.withLock { _updated.map(\.1) } }
  private var _rebuilt: [String] = []
  /// Các ngày đã đọc lại để dựng `daily_logs`.
  var rebuilt: Set<String> { lock.withLock { Set(_rebuilt) } }

  func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
    if q.table == "daily_logs" {
      for f in q.filters { if case .eq("date", .string(let d)) = f { lock.withLock { _rebuilt.append(d) } } }
    }
    if q.table == "sleep_logs", failRead { throw RowStoreError(code: "500", message: "boom") }
    return q.table == "sleep_logs" ? lock.withLock { _sleeps } : []
  }
  func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {
    if table == "sleep_logs" {
      if failWrite { throw RowStoreError(code: "500", message: "boom") }
      if neverSent { throw RowStoreError(code: nil, message: "offline", neverSent: true) }
      lock.withLock { _inserted.append(row) }
    }
  }
  func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
    -> Int
  {
    guard table == "sleep_logs" else { return 1 }
    if vanished { return 0 }
    var id = ""
    for f in filters { if case .eq("id", .string(let s)) = f { id = s } }
    lock.withLock { _updated.append((id, row)) }
    return 1
  }
}

private final class Queue: PlanWriteStore, @unchecked Sendable {
  private let lock = NSLock()
  private var rows: [OutboxEntry] = []
  var entries: [OutboxEntry] { lock.withLock { rows } }
  func enqueue(_ entries: [OutboxEntry]) async throws { lock.withLock { rows += entries } }
  func pending(userId: String) async throws -> [OutboxEntry] { lock.withLock { rows } }
}

private struct FixedClock: WallClock {
  let date: Date
  func now() -> Date { date }
}

@MainActor
struct SleepLoggerTests {
  /// 2026-10-10 05:30 UTC — 12:30 ở Hà Nội.
  private static let clock = FixedClock(date: Date(timeIntervalSince1970: 1_791_610_200))
  private static let hanoi = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

  private static func make(_ rows: Rows, _ queue: Queue? = Queue()) -> SleepLogger {
    SleepLogger(userId: "u1", store: rows, outbox: queue, clock: clock, timeZone: hanoi, makeId: { "ROW-1" })
  }

  private static let night = SleepLog.Span(
    bed: EpochMillis(iso8601: "2026-10-09T16:00:00.000Z")!, wake: EpochMillis(iso8601: "2026-10-10T00:00:00.000Z")!,
    minutes: 480)

  /// Chưa có giấc nào: thêm một hàng đúng cột, giai đoạn trống là 0.
  @Test func newNightInserts() async {
    let rows = Rows()
    let l = Self.make(rows)
    #expect(await l.submit(span: Self.night, quality: 6, stages: ["90", "", "200"], online: true) == .saved)
    #expect(
      rows.inserted == [
        [
          "user_id": .string("u1"), "bedtime": .string("2026-10-09T16:00:00.000Z"),
          "waketime": .string("2026-10-10T00:00:00.000Z"), "quality": .number(6), "deep_min": .number(90),
          "rem_min": .number(0), "light_min": .number(200),
        ]
      ])
    #expect(l.done)
  }

  /// Tưởng có mạng mà yêu cầu chưa hề tới máy chủ (audit 28/10: trước báo "Có lỗi
  /// xảy ra" và mất lần ghi): vào hàng chờ như lúc offline. Lỗi server thì vẫn báo.
  @Test func neverSentInsertFallsBackToOutbox() async {
    let rows = Rows()
    rows.neverSent = true
    let queue = Queue()
    let l = Self.make(rows, queue)
    #expect(await l.submit(span: Self.night, quality: 6, stages: [], online: true) == .queued)
    #expect(queue.entries.count == 1)
    #expect(queue.entries.first?.kind == SleepLog.kind)
    #expect(rows.inserted.isEmpty)
    #expect(l.done)

    let rows2 = Rows()
    rows2.failWrite = true
    let queue2 = Queue()
    #expect(await Self.make(rows2, queue2).submit(span: Self.night, quality: 6, stages: [], online: true) == .failed)
    #expect(queue2.entries.isEmpty)
  }

  /// Ghi lại cùng đêm (chồng lấn) là SỬA hàng ấy, không thêm.
  @Test func sameNightUpdates() async {
    let rows = Rows(sleeps: [
      .object(["id": .string("n1"), "bedtime": .string("2026-10-09T15:30:00.000Z"), "waketime": .string("2026-10-09T23:00:00.000Z")])
    ])
    let l = Self.make(rows)
    #expect(await l.submit(span: Self.night, quality: 8, stages: [], online: true) == .saved)
    #expect(rows.updatedIds == ["n1"])
    #expect(rows.inserted.isEmpty)
  }

  /// 22/12: đã biết hôm nay có một đêm mà không đọc lại được nó thì báo hỏng, không thêm đêm thứ hai nằm cạnh (giấc
  /// chính là giấc dài nhất, nên lần sửa ngắn lại mất tác dụng). Chưa biết có đêm nào thì vẫn ghi.
  @Test func aKnownNightThatCannotBeReadIsNotDuplicated() async {
    let rows = Rows(sleeps: [
      .object(["id": .string("n1"), "bedtime": .string("2026-10-09T15:30:00.000Z"), "waketime": .string("2026-10-09T23:00:00.000Z")])
    ])
    let l = Self.make(rows)
    await l.load()
    rows.failRead = true
    #expect(await l.submit(span: Self.night, quality: 8, stages: [], online: true) == .failed)
    #expect(rows.inserted.isEmpty)
    #expect(!l.done)
    rows.failRead = false
    #expect(await l.submit(span: Self.night, quality: 8, stages: [], online: true) == .saved)
    #expect(rows.updatedIds == ["n1"])

    let blind = Rows()
    blind.failRead = true
    #expect(await Self.make(blind).submit(span: Self.night, quality: 8, stages: [], online: true) == .saved)
    #expect(blind.inserted.count == 1)
  }

  private static let watchNight: JSONValue = .object([
    "id": .string("n1"), "bedtime": .string("2026-10-09T16:00:00.000Z"), "waketime": .string("2026-10-10T01:00:00.000Z"),
    "source": .string("apple_health"), "asleep_min": .number(500), "deep_min": .number(60), "quality": .number(7),
  ])

  /// 22/12: sửa giờ một đêm của Apple Health thì đêm ấy thành đêm ghi tay (lượt đồng bộ sau không ghi đè, số phút ngủ
  /// cũ không còn đúng), và điểm đã chấm còn nguyên.
  @Test func correctingAHealthNightMakesItMine() async {
    let rows = Rows(sleeps: [Self.watchNight])
    let l = Self.make(rows)
    await l.load()
    #expect(await l.submit(span: Self.night, quality: nil, stages: [], online: true) == .saved)
    let row = rows.updates.first ?? [:]
    #expect(row["source"] == .string("manual"))
    #expect(row["asleep_min"] == .null)
    #expect(row["quality"] == nil)
  }

  /// Chỉ trả lời câu hỏi, giờ giữ nguyên: vẫn là đêm của Health, giữ số phút ngủ của đồng hồ.
  @Test func answeringOnlyKeepsTheHealthNight() async {
    let rows = Rows(sleeps: [Self.watchNight])
    let l = Self.make(rows)
    await l.load()
    let same = SleepLog.Span(bed: Self.night.bed, wake: EpochMillis(iso8601: "2026-10-10T01:00:00.000Z")!, minutes: 540)
    #expect(await l.submit(span: same, quality: 8, stages: [], online: true) == .saved)
    let row = rows.updates.first ?? [:]
    #expect(row["source"] == nil && row["asleep_min"] == nil)
    #expect(row["quality"] == .number(8))
  }

  /// Ghi bù (22/12): chọn đêm cũ thì đọc đúng đêm ấy, giờ rơi đúng ngày ấy, và dựng lại ngày ấy.
  @Test func aForgottenNightIsLoggedOnItsOwnDay() async {
    let rows = Rows()
    let l = Self.make(rows)
    #expect(l.pastDays.first == LocalDate("2026-10-09") && l.pastDays.count == 7)
    await l.choose(LocalDate("2026-10-07"))
    let span = l.span(bed: .init(hour: 23, minute: 0), wake: .init(hour: 7, minute: 0))
    #expect(span.bed == EpochMillis(iso8601: "2026-10-06T16:00:00.000Z"))
    #expect(span.wake == EpochMillis(iso8601: "2026-10-07T00:00:00.000Z"))
    #expect(await l.submit(span: span, quality: nil, stages: [], online: true) == .saved)
    #expect(rows.rebuilt.contains("2026-10-07"))
  }

  /// Ngày ngoài bảy đêm gần nhất, hay hôm nay: về đêm qua.
  @Test func onlyRecentNightsCanBeChosen() async {
    let l = Self.make(Rows())
    await l.choose(LocalDate("2026-10-07"))
    await l.choose(LocalDate("2026-10-10"))
    #expect(l.pastDay == nil)
    await l.choose(LocalDate("2026-09-01"))
    #expect(l.pastDay == nil)
  }

  @Test func missingNightsAreTheUnloggedOnes() {
    let wakes = ["2026-10-10T00:00:00.000Z", "2026-10-08T00:00:00.000Z"].compactMap { EpochMillis(iso8601: $0) }
    let missing = SleepLog.missingNights(wakes: wakes, today: LocalDate("2026-10-10")!, in: Self.hanoi)
    #expect(missing.map(\.description) == [
      "2026-10-09", "2026-10-07", "2026-10-06", "2026-10-05", "2026-10-04", "2026-10-03",
    ])
  }

  /// Ghi lúc nửa đêm cho giấc của hôm qua: dựng lại cả ngày thức dậy.
  @Test func rebuildsTheDayOfWaking() async {
    let rows = Rows()
    let l = Self.make(rows)
    let earlier = SleepLog.Span(
      bed: EpochMillis(iso8601: "2026-10-08T16:00:00.000Z")!, wake: EpochMillis(iso8601: "2026-10-09T00:00:00.000Z")!, minutes: 480)
    #expect(await l.submit(span: earlier, quality: 6, stages: [], online: true) == .saved)
    #expect(rows.rebuilt.isSuperset(of: ["2026-10-09", "2026-10-10"]))
  }

  /// Hàng cần sửa vừa bị xoá ở máy khác: lỗi có tên, không "đã lưu".
  @Test func vanishedRowIsNamed() async {
    let rows = Rows(sleeps: [
      .object(["id": .string("n1"), "bedtime": .string("2026-10-09T15:30:00.000Z"), "waketime": .string("2026-10-09T23:00:00.000Z")])
    ])
    rows.vanished = true
    let l = Self.make(rows)
    #expect(await l.submit(span: Self.night, quality: 8, stages: [], online: true) == .replaceGone)
    #expect(!l.done)
  }

  /// Mất mạng: một hàng outbox `sleep` mang id cố định; chạm lần hai không xếp thêm.
  @Test func offlineQueuesOnce() async throws {
    let queue = Queue()
    let rows = Rows()
    let l = Self.make(rows, queue)
    #expect(await l.submit(span: Self.night, quality: 8, stages: ["60"], online: false) == .queued)
    #expect(await l.submit(span: Self.night, quality: 8, stages: ["60"], online: false) == .unavailable)
    let e = try #require(queue.entries.first)
    #expect(queue.entries.count == 1)
    #expect(e.kind == SleepLog.kind)
    #expect(e.payload["id"] == .string("row-1"))
    #expect(SleepLog.isRow(e))
    #expect(SleepLog.replayDay(e, in: Self.hanoi) == LocalDate("2026-10-10"))
    #expect(rows.inserted.isEmpty)
  }

  /// Sai thời lượng / giai đoạn: không gửi gì.
  @Test func invalidSendsNothing() async {
    let rows = Rows()
    let l = Self.make(rows)
    let short = SleepLog.Span(bed: Self.night.bed, wake: Self.night.bed, minutes: 5)
    #expect(await l.submit(span: short, quality: 8, stages: [], online: true) == .invalid)
    #expect(await l.submit(span: Self.night, quality: 8, stages: ["300", "200", "100"], online: true) == .invalid)
    #expect(await l.submit(span: Self.night, quality: 8, stages: ["abc"], online: true) == .invalid)
    #expect(rows.inserted.isEmpty)
  }

  /// Lỗi ghi: thất bại, thử lại được.
  @Test func writeFailureKeepsButtonLive() async {
    let rows = Rows()
    rows.failWrite = true
    let l = Self.make(rows)
    #expect(await l.submit(span: Self.night, quality: 8, stages: [], online: true) == .failed)
    #expect(!l.done)
  }

  /// Đêm của Health hôm nay được nhận ra; đêm ghi tay thì không.
  @Test func loadsOnlyHealthNights() async {
    let health = Rows(sleeps: [
      .object([
        "id": .string("h"), "source": .string("apple_health"), "bedtime": .string("2026-10-09T16:00:00.000Z"),
        "waketime": .string("2026-10-10T00:00:00.000Z"), "deep_min": .number(70),
      ])
    ])
    let l = Self.make(health)
    await l.load()
    #expect(l.healthNight?["id"] == .string("h"))
    #expect(l.healthChanges(span: Self.night, stages: ["70", "", ""]) == 0, "không sửa gì → không hỏi")
    #expect(l.healthChanges(span: Self.night, stages: ["80", "", ""]) == 1)
    let manual = Rows(sleeps: [
      .object(["id": .string("m"), "source": .string("manual"), "bedtime": .string("2026-10-09T16:00:00.000Z"),
        "waketime": .string("2026-10-10T00:00:00.000Z")])
    ])
    let m = Self.make(manual)
    await m.load()
    #expect(m.healthNight == nil)
  }

  /// Giờ dậy thật của giấc chính hôm nay (ghi tay hay Health), cho thứ tự thẻ "Hôm nay của bạn".
  @Test func loadReadsTodaysWakeTime() async {
    let manual = Rows(sleeps: [
      .object(["id": .string("m"), "source": .string("manual"), "bedtime": .string("2026-10-09T16:00:00.000Z"),
        "waketime": .string("2026-10-10T00:00:00.000Z")])
    ])
    let m = Self.make(manual)
    #expect(m.wakeToday == nil)
    await m.load()
    #expect(m.wakeToday == SleepLog.Clock(hour: 7, minute: 0), "00:00Z = 7:00 giờ Hà Nội")
    let none = Self.make(Rows())
    await none.load()
    #expect(none.wakeToday == nil)
  }

  /// Kiệt 14/12: đã ghi rồi mà mở lại thì màn hỏi trước và bắt đầu từ giờ đã lưu.
  @Test func loadReadsTheLoggedNight() async {
    let manual = Rows(sleeps: [
      .object(["id": .string("m"), "source": .string("manual"), "bedtime": .string("2026-10-09T16:02:00.000Z"),
        "waketime": .string("2026-10-10T00:04:00.000Z")])
    ])
    let m = Self.make(manual)
    #expect(m.logged == nil)
    await m.load()
    #expect(m.logged?.bed == SleepLog.Clock(hour: 23, minute: 2))
    #expect(m.logged?.wake == SleepLog.Clock(hour: 7, minute: 4))
    #expect(m.logged?.minutes == 482)
    let none = Self.make(Rows())
    await none.load()
    #expect(none.logged == nil)
  }

  /// Hàng outbox hỏng không bao giờ được gửi.
  @Test func badQueueRowsAreRefused() {
    func e(_ p: [String: JSONValue], user: String = "u1") -> OutboxEntry {
      OutboxEntry(id: "x", userId: user, kind: SleepLog.kind, payload: .object(p), createdAt: EpochMillis(Int64(0)))
    }
    var ok = SleepLog.row(userId: "u1", span: Self.night, quality: 8, stages: [])
    ok["id"] = .string("x")
    #expect(SleepLog.isRow(e(ok)))
    #expect(!SleepLog.isRow(e(ok, user: "u2")))
    var noId = ok
    noId["id"] = nil
    #expect(!SleepLog.isRow(e(noId)))
    var badTime = ok
    badTime["waketime"] = .string("yesterday")
    #expect(!SleepLog.isRow(e(badTime)))
  }
}

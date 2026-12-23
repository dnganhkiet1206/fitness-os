import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// `localDayRangeISO` của RN (`lib/local-date.ts`), chạy bằng CHÍNH mã RN dưới
/// `TZ=<múi>` (node, tsc biên dịch nguyên tệp) — gồm ngày đổi giờ của Mỹ
/// (08/03, 01/11) và Anh (29/03, 25/10): 23 / 25 giờ, không phải 24.
struct SupplementDayRangeTests {
  static let cases: [(String, String, String, String)] = [
    ("UTC", "2026-10-08", "2026-10-08T00:00:00.000Z", "2026-10-09T00:00:00.000Z"),
    ("Asia/Ho_Chi_Minh", "2026-10-08", "2026-10-07T17:00:00.000Z", "2026-10-08T17:00:00.000Z"),
    ("America/New_York", "2026-10-08", "2026-10-08T04:00:00.000Z", "2026-10-09T04:00:00.000Z"),
    ("America/New_York", "2026-03-08", "2026-03-08T05:00:00.000Z", "2026-03-09T04:00:00.000Z"),
    ("America/New_York", "2026-11-01", "2026-11-01T04:00:00.000Z", "2026-11-02T05:00:00.000Z"),
    ("Europe/London", "2026-10-08", "2026-10-07T23:00:00.000Z", "2026-10-08T23:00:00.000Z"),
    ("Europe/London", "2026-03-29", "2026-03-29T00:00:00.000Z", "2026-03-29T23:00:00.000Z"),
    ("Europe/London", "2026-10-25", "2026-10-24T23:00:00.000Z", "2026-10-26T00:00:00.000Z"),
  ]

  @Test func dayRangeMatchesRN() throws {
    for (tz, day, start, end) in Self.cases {
      let r = Supplements.dayRange(try #require(LocalDate(day)), in: try #require(TimeZone(identifier: tz)))
      #expect(r.start == start && r.end == end, "\(tz) \(day)")
    }
  }

  /// `useAddSupplement`: tên / liều cắt khoảng trắng, `category: 'other'`,
  /// `notes: ''`; tên rỗng thì không có hàng nào.
  @Test func newRowIsTheRNInsert() {
    #expect(Supplements.newRow(userId: "u1", name: "  Creatine ", dose: " 5g ", timing: "morning") == .object([
      "user_id": .string("u1"), "name": .string("Creatine"), "category": .string("other"), "dose_text": .string("5g"),
      "timing": .string("morning"), "notes": .string(""),
    ]))
    #expect(Supplements.newRow(userId: "u1", name: "   ", dose: "5g", timing: "morning") == nil)
  }

  /// `[dose_text, timingLabel(timing)].filter(Boolean).join(' · ')`.
  @Test func detailJoinsWhatIsThere() {
    #expect(Supplements.detail(dose: "5g", timingLabel: "Sáng") == "5g · Sáng")
    #expect(Supplements.detail(dose: "", timingLabel: "Sáng") == "Sáng")
    #expect(Supplements.detail(dose: nil, timingLabel: nil) == "")
  }

  @Test func timingsAreTheRNFive() {
    #expect(Supplements.timings == ["morning", "pre-workout", "post-workout", "with meals", "before bed"])
    #expect(Supplements.defaultTiming == "morning")
  }
}

// MARK: - Đồ giả

private actor SupplementServer: SupplementSource {
  struct Item: Sendable { var id: String; var user: String; var name: String; var timing: String }
  var items: [Item] = []
  /// (người, id) đã uống, kèm thời điểm ISO.
  var intakes: [(user: String, id: String, at: String)] = []
  var failList: (any Error)?
  var failIntakes: (any Error)?
  var failWrite: (any Error)?
  var deleteCountOverride: Int?
  var writes = 0
  var ranges: [(String, String)] = []
  private var held: [CheckedContinuation<Void, Never>] = []
  private var holding = false

  func put(_ i: Item) { items.append(i) }
  func take(user: String, id: String, at: String) { intakes.append((user, id, at)) }
  func setFailList(_ e: (any Error)?) { failList = e }
  func setFailIntakes(_ e: (any Error)?) { failIntakes = e }
  func setFailWrite(_ e: (any Error)?) { failWrite = e }
  func setDeleteCount(_ n: Int?) { deleteCountOverride = n }
  func hold() { holding = true }
  func release() {
    holding = false
    let h = held
    held = []
    for c in h { c.resume() }
  }
  var parked: Int { held.count }

  func supplements(userId: String) async throws -> [Supplement] {
    let snapshot = items.filter { $0.user == userId }
      .map { Supplement(id: $0.id, name: $0.name, doseText: nil, timing: $0.timing, category: "other", taken: false) }
    if holding { await withCheckedContinuation { held.append($0) } }
    if let e = failList { throw e }
    return snapshot
  }

  func takenIds(userId: String, start: String, end: String) async throws -> Set<String> {
    ranges.append((start, end))
    if let e = failIntakes { throw e }
    return Set(intakes.filter { $0.user == userId && $0.at >= start && $0.at < end }.map(\.id))
  }

  func insert(_ row: JSONValue) async throws {
    writes += 1
    if let e = failWrite { throw e }
    guard let user = row["user_id"]?.stringValue, let name = row["name"]?.stringValue else { return }
    items.append(Item(id: "s\(items.count + 1)", user: user, name: name, timing: row["timing"]?.stringValue ?? ""))
  }

  func intakeCount(userId: String, supplementId: String, start: String, end: String) async throws -> Int {
    if let e = failWrite { throw e }
    return intakes.filter { $0.user == userId && $0.id == supplementId && $0.at >= start && $0.at < end }.count
  }

  func deleteIntakes(userId: String, supplementId: String, start: String, end: String) async throws {
    writes += 1
    if let e = failWrite { throw e }
    intakes.removeAll { $0.user == userId && $0.id == supplementId && $0.at >= start && $0.at < end }
  }

  /// Mục không còn (đã xoá ở máy khác) → khoá ngoại hỏng → `false`.
  func insertIntake(_ row: JSONValue) async throws -> Bool {
    writes += 1
    if let e = failWrite { throw e }
    guard let user = row["user_id"]?.stringValue, let id = row["supplement_id"]?.stringValue else { return false }
    guard items.contains(where: { $0.id == id }) else { return false }
    intakes.append((user, id, row["date_time"]?.stringValue ?? "2026-10-08T07:00:00.000Z"))
    return true
  }

  func update(id: String, userId: String, _ patch: JSONValue) async throws -> Int {
    writes += 1
    if let e = failWrite { throw e }
    guard let i = items.firstIndex(where: { $0.id == id && $0.user == userId }) else { return 0 }
    items[i].name = patch["name"]?.stringValue ?? items[i].name
    items[i].timing = patch["timing"]?.stringValue ?? items[i].timing
    return 1
  }

  func delete(id: String, userId: String) async throws -> Int {
    writes += 1
    if let e = failWrite { throw e }
    if let n = deleteCountOverride { return n }
    let before = items.count
    items.removeAll { $0.id == id && $0.user == userId }
    return before - items.count
  }
}

private actor SupplementCacheFake: SupplementCache {
  var saved: [String: SupplementSnapshot] = [:]
  func load(userId: String) async throws -> SupplementSnapshot? { saved[userId] }
  func save(userId: String, _ snapshot: SupplementSnapshot) async throws { saved[userId] = snapshot }
}

private struct SupplementHarness {
  let server = SupplementServer()
  let cache = SupplementCacheFake()
  /// 14:00 giờ Việt Nam ngày 08/10.
  let clock = ManualClock(EpochMillis(iso8601: "2026-10-08T07:00:00Z")!)
  let tz = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

  @MainActor func book(_ user: String = "u1") -> SupplementBook {
    SupplementBook(userId: user, source: server, cache: cache, clock: clock, timeZone: tz)
  }
}

@MainActor
struct SupplementBookTests {
  /// Danh sách theo thứ tự server, dấu "đã uống" chỉ của HÔM NAY địa phương.
  @Test func readsTodaysChecklist() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    await h.server.put(.init(id: "b", user: "u1", name: "Omega 3", timing: "with meals"))
    await h.server.put(.init(id: "x", user: "u2", name: "Of someone else", timing: "morning"))
    await h.server.take(user: "u1", id: "a", at: "2026-10-08T01:00:00.000Z")  // 08:00 hôm nay
    await h.server.take(user: "u1", id: "b", at: "2026-10-07T16:00:00.000Z")  // 23:00 hôm qua
    let book = h.book()
    await book.load()
    #expect(book.items.map(\.id) == ["a", "b"])
    #expect(book.items.map(\.taken) == [true, false])
    #expect(book.takenCount == 1)
    let range = await h.server.ranges.last
    #expect(range?.0 == "2026-10-07T17:00:00.000Z" && range?.1 == "2026-10-08T17:00:00.000Z")
  }

  /// Lượt đọc intake hỏng: lỗi — KHÔNG hiện mọi mục là "chưa uống".
  @Test func intakeFailureIsAnErrorNotUntaken() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    await h.server.setFailIntakes(URLError(.badServerResponse))
    let book = h.book()
    await book.load()
    #expect(book.phase == .failed(.unavailable))
    #expect(book.items.isEmpty)
  }

  @Test func offlineFirstReadSaysOffline() async {
    let h = SupplementHarness()
    await h.server.setFailList(URLError(.notConnectedToInternet))
    let book = h.book()
    await book.load()
    #expect(book.phase == .failed(.offline))
  }

  /// Đọc được mà không có gì: rỗng, không phải lỗi.
  @Test func emptyIsReadyAndEmpty() async {
    let h = SupplementHarness()
    let book = h.book()
    await book.load()
    #expect(book.phase == .ready([]))
  }

  /// Mở lại lúc mất mạng: bản lưu hiện; lỗi giữ ở `staleFailure`, số không mất.
  @Test func offlineReopenShowsSavedCopy() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    await h.server.take(user: "u1", id: "a", at: "2026-10-08T01:00:00.000Z")
    await h.book().load()
    await h.server.setFailList(URLError(.notConnectedToInternet))
    let reopened = h.book()
    await reopened.load()
    #expect(reopened.items.map(\.id) == ["a"] && reopened.takenCount == 1)
    #expect(reopened.staleFailure == .offline)
  }

  /// Bản lưu của hôm qua: giữ danh sách, bỏ dấu "đã uống".
  @Test func yesterdaysCopyDropsTicks() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    await h.server.take(user: "u1", id: "a", at: "2026-10-08T01:00:00.000Z")
    await h.book().load()
    h.clock.advance(24 * 3_600_000)
    await h.server.setFailList(URLError(.notConnectedToInternet))
    let tomorrow = h.book()
    await tomorrow.load()
    #expect(tomorrow.items.map(\.id) == ["a"] && tomorrow.takenCount == 0)
  }

  /// App mở qua nửa đêm mà mất mạng: dấu của hôm qua không nằm lại sang hôm nay.
  @Test func midnightOfflineDropsYesterdaysTicks() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    await h.server.take(user: "u1", id: "a", at: "2026-10-08T01:00:00.000Z")
    let book = h.book()
    await book.load()
    #expect(book.takenCount == 1)
    h.clock.advance(24 * 3_600_000)
    await h.server.setFailList(URLError(.notConnectedToInternet))
    await book.refresh()
    #expect(book.items.map(\.name) == ["Creatine"])
    #expect(book.takenCount == 0)
    #expect(book.staleFailure != nil)
  }

  /// Bản lưu của người khác không bao giờ hiện.
  @Test func cacheIsPerUser() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    await h.book("u1").load()
    await h.server.setFailList(URLError(.notConnectedToInternet))
    let other = h.book("u2")
    await other.load()
    #expect(other.phase == .failed(.offline))
  }

  // MARK: - Thêm / xoá

  @Test func addIsOnlineOnlyAndNeedsAName() async {
    let h = SupplementHarness()
    let book = h.book()
    await book.load()
    #expect(await book.add(name: "  ", dose: "5g", timing: "morning", online: true) == .emptyName)
    #expect(await book.add(name: "Creatine", dose: "5g", timing: "morning", online: false) == .onlineOnly)
    #expect(await h.server.writes == 0)
    #expect(await book.add(name: "Creatine", dose: "5g", timing: "morning", online: true) == .added)
    #expect(book.items.map(\.name) == ["Creatine"])
  }

  /// Mất mạng giữa chừng: "chỉ online"; lỗi khác: lỗi chung. Danh sách không đổi.
  @Test func addFailureIsReported() async {
    let h = SupplementHarness()
    let book = h.book()
    await book.load()
    await h.server.setFailWrite(URLError(.timedOut))
    #expect(await book.add(name: "Creatine", dose: "", timing: "morning", online: true) == .onlineOnly)
    await h.server.setFailWrite(URLError(.badServerResponse))
    #expect(await book.add(name: "Creatine", dose: "", timing: "morning", online: true) == .failed)
    #expect(book.items.isEmpty && !book.adding)
  }

  /// Sửa giữ nguyên mục và dấu đã uống; mất mạng không gửi; mục đã xoá ở máy khác thì báo.
  @Test func editKeepsTheItemAndItsIntake() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatin", timing: "morning"))
    await h.server.take(user: "u1", id: "a", at: "2026-10-08T01:00:00.000Z")
    let book = h.book()
    await book.load()
    #expect(await book.edit(id: "a", name: " ", dose: "", timing: "morning", online: true) == .emptyName)
    #expect(await book.edit(id: "a", name: "Creatine", dose: "", timing: "morning", online: false) == .onlineOnly)
    #expect(await h.server.writes == 0)
    #expect(await book.edit(id: "A", name: " Creatine ", dose: "5 g", timing: "before bed", online: true) == .added)
    #expect(book.items.map(\.name) == ["Creatine"] && book.items.map(\.taken) == [true])
    #expect(book.items.first?.timing == "before bed" && !book.adding)
    await h.server.setFailWrite(URLError(.badServerResponse))
    #expect(await book.edit(id: "a", name: "X", dose: "", timing: "morning", online: true) == .failed)
    await h.server.setFailWrite(nil)
    #expect(await book.edit(id: "zz", name: "X", dose: "", timing: "morning", online: true) == .gone)
  }

  /// Hàng sửa chỉ có ba cột: không đụng chủ, loại hay ghi chú.
  @Test func editWritesOnlyThreeColumns() {
    #expect(Supplements.patch(name: " Zinc ", dose: " 10 mg ", timing: "morning") == .object([
      "name": .string("Zinc"), "dose_text": .string("10 mg"), "timing": .string("morning"),
    ]))
    #expect(Supplements.patch(name: "  ", dose: "1", timing: "morning") == nil)
  }

  @Test func deleteIsOnlineOnlyAndConfirmed() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    let book = h.book()
    await book.load()
    #expect(await book.delete(id: "a", online: false) == .onlineOnly)
    #expect(book.items.count == 1)
    await h.server.setDeleteCount(0)
    #expect(await book.delete(id: "a", online: true) == .nothingWritten)
    #expect(book.items.count == 1)
    await h.server.setDeleteCount(nil)
    #expect(await book.delete(id: "a", online: true) == .deleted)
    #expect(book.items.isEmpty && !book.deleting)
  }

  // MARK: - Kết quả cũ

  /// Đóng sổ (đăng xuất / đổi tài khoản) lúc đang đọc: lượt về muộn không đổi màn.
  @Test func lateResultAfterCloseIsDropped() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    let book = h.book()
    await h.server.hold()
    async let loading: Void = book.load()
    while await h.server.parked == 0 { await Task.yield() }
    book.close()
    await h.server.release()
    await loading
    #expect(book.phase == .loading)
    #expect(await book.add(name: "X", dose: "", timing: "morning", online: true) == .failed)
  }
}

/// "Đã uống" qua lớp Trạng thái #161 (`useToggleSupplement`).
@MainActor
struct SupplementTakenTests {
  private func writer(online: Bool = true) -> StateWriter {
    StateWriter(environment: .init(online: { online }, isOffline: { NetworkFailure.isOffline($0) }))
  }

  private func drain() async { for _ in 0..<40 { await Task.yield() } }

  /// Tick có mạng: MỘT dòng; tick lại khi server đã có dòng: không chèn thêm.
  @Test func tickInsertsOnceAndIsIdempotent() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    let book = h.book()
    await book.load()
    let w = writer()
    let item = book.items[0]
    #expect(book.setTaken(item, taken: true, writer: w) == .sending)
    #expect(book.shownTaken(item, writer: w))
    await drain()
    #expect(await h.server.intakes.count == 1)
    // Server đã có dòng, nhưng bản đang hiện vẫn cũ (chưa đọc lại): gửi "true"
    // lần nữa chỉ đếm, không chèn.
    book.setTaken(item, taken: true, writer: w)
    await drain()
    #expect(await h.server.intakes.count == 1)
  }

  /// Bỏ tick: xoá mọi dòng của ngày.
  @Test func untickDeletesTheDay() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    await h.server.take(user: "u1", id: "a", at: "2026-10-08T01:00:00.000Z")
    let book = h.book()
    await book.load()
    #expect(book.items[0].taken)
    let w = writer()
    book.setTaken(book.items[0], taken: false, writer: w)
    await drain()
    #expect(await h.server.intakes.isEmpty)
  }

  /// Mất mạng: tick → bỏ → tick là một ý; có mạng lại thì một dòng.
  @Test func offlineMergesToOneWrite() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    let book = h.book()
    await book.load()
    let net = FakeNetwork(online: false)
    let w = StateWriter(environment: .init(online: { net.online }, isOffline: { NetworkFailure.isOffline($0) }))
    let item = book.items[0]
    #expect(book.setTaken(item, taken: true, writer: w) == .queued)
    #expect(book.setTaken(item, taken: false, writer: w) == .unchanged)
    #expect(book.setTaken(item, taken: true, writer: w) == .queued)
    #expect(book.shownTakenCount(writer: w) == 1)
    net.online = true
    w.flush()
    await drain()
    #expect(await h.server.intakes.count == 1)
    #expect(await h.server.writes == 1)
  }

  /// Nhận lại sau khi mở app lại (AUD-29): ý của ngày đã qua thì dọn, ý của
  /// hôm nay thì gắn `send` và gửi — một dòng duy nhất cho hôm nay.
  @Test func reattachPrunesPastDaysAndAdoptsToday() async throws {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    let book = h.book()
    await book.load()
    let store = FakeStateIntentPersistence()
    try store.save([
      StateIntent(key: "supplement:taken:a:2026-10-07", desired: true, server: false),
      StateIntent(key: "supplement:taken:a:2026-10-08", desired: true, server: false),
    ])
    let w = writer()
    w.attachPersistence(store)
    book.reattach(writer: w)
    await drain()
    #expect(w.pendingKeys.isEmpty)
    #expect(store.snapshot.isEmpty)
    #expect(await h.server.intakes.count == 1)
  }

  /// Mục đã xoá ở máy khác: bỏ ý và báo.
  @Test func deletedElsewhereIsGone() async {
    let h = SupplementHarness()
    await h.server.put(.init(id: "a", user: "u1", name: "Creatine", timing: "morning"))
    let book = h.book()
    await book.load()
    _ = try? await h.server.delete(id: "a", userId: "u1")
    let w = writer()
    book.setTaken(book.items[0], taken: true, writer: w)
    await drain()
    #expect(w.notice == .gone)
    #expect(w.size == 0)
  }
}

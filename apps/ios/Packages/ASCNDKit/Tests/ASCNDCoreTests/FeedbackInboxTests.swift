import ASCNDCore
import Foundation
import Testing

/// Hộp thư góp ý admin (Lát 2, Kiệt duyệt mock 14/12/2026).
@MainActor
private struct FeedbackInboxTests {
  @Test func notAdminStopsAfterTheRoleQuestion() async {
    let remote = InboxRemote(role: "moderator")
    let book = FeedbackInboxBook(userId: "m", remote: remote)
    await book.load()
    await book.loadBadge()
    #expect(book.phase == .notStaff)
    #expect(await remote.listCalls.isEmpty)
  }

  @Test func badgeAsksForCountsOnly() async {
    let remote = InboxRemote(role: "admin", rows: Self.rows(3))
    let book = FeedbackInboxBook(userId: "a", remote: remote)
    await book.loadBadge()
    #expect(book.counts[.new] == 3)
    #expect(book.items.isEmpty)
    #expect(await remote.listCalls.map(\.limit) == [0])
  }

  @Test func loadsNewestFirstAndPagesByCursor() async {
    let remote = InboxRemote(role: "admin", rows: Self.rows(FeedbackInboxBook.pageSize + 3))
    let book = FeedbackInboxBook(userId: "a", remote: remote)
    await book.load()
    #expect(book.phase == .ready)
    #expect(book.visible.count == FeedbackInboxBook.pageSize)
    #expect(book.hasMore)
    await book.loadMore()
    #expect(book.visible.count == FeedbackInboxBook.pageSize + 3)
    #expect(!book.hasMore)
    let second = await remote.listCalls[1]
    #expect(second.beforeId == book.items[FeedbackInboxBook.pageSize - 1].id)
    #expect(second.beforeCreatedAt == book.items[FeedbackInboxBook.pageSize - 1].createdAt)
  }

  @Test func changingStatusMovesTheCountAndHidesTheRow() async {
    let remote = InboxRemote(role: "admin", rows: Self.rows(2))
    let book = FeedbackInboxBook(userId: "a", remote: remote)
    await book.load()
    let id = book.visible[0].id
    #expect(await book.setStatus(id: id, .inProgress) == .done)
    #expect(book.item(id: id)?.status == .inProgress)
    #expect(book.counts[.new] == 1 && book.counts[.inProgress] == 1)
    #expect(book.visible.map(\.id) == [book.items[1].id])
    // Cùng trạng thái: không gọi server.
    #expect(await book.setStatus(id: id, .inProgress) == .ignored)
    #expect(await remote.setCalls.count == 1)
  }

  @Test func noteIsTrimmedAndUnchangedNoteIsNotSent() async {
    let remote = InboxRemote(role: "admin", rows: Self.rows(1))
    let book = FeedbackInboxBook(userId: "a", remote: remote)
    await book.load()
    let id = book.items[0].id
    #expect(await book.setNote(id: id, "  ") == .ignored)
    #expect(await book.setNote(id: id, "  Lặp lại được  ") == .done)
    #expect(book.item(id: id)?.adminNote == "Lặp lại được")
    #expect(await book.setNote(id: id, "Lặp lại được") == .ignored)
    #expect(await remote.setCalls.map(\.note) == ["Lặp lại được"])
  }

  @Test func failedSaveKeepsTheRowAndReportsWhy() async {
    let remote = InboxRemote(role: "admin", rows: Self.rows(1), setError: .forbidden)
    let book = FeedbackInboxBook(userId: "a", remote: remote)
    await book.load()
    let id = book.items[0].id
    #expect(await book.setStatus(id: id, .done) == .failed(.forbidden))
    #expect(book.item(id: id)?.status == .new)
    #expect(book.counts[.new] == 1)
  }

  @Test func filterChangeReloadsWithTheNewFilter() async {
    let remote = InboxRemote(role: "admin", rows: Self.rows(2))
    let book = FeedbackInboxBook(userId: "a", remote: remote)
    await book.load()
    await book.select(status: .done, kind: .idea)
    #expect(book.visible.isEmpty)
    let last = await remote.listCalls.last
    #expect(last?.status == .done && last?.kind == .idea)
  }

  @Test func unknownKindStillDecodes() {
    let row: JSONValue = .object([
      "id": .string("f"), "user_id": .string("u"), "kind": .string("future"), "message": .string("Xin chào"),
      "status": .string("new"), "created_at": .string("2026-12-14T05:00:00Z"),
    ])
    let item = FeedbackItem(row: row)
    #expect(item?.kind == nil && item?.kindRaw == "future")
    #expect(FeedbackItem(row: .object(["id": .string("f")])) == nil)
  }

  static func rows(_ n: Int) -> [JSONValue] {
    (0..<n).map { i in
      .object([
        "id": .string(String(format: "f%03d", i)), "user_id": .string("u"), "kind": .string("problem"),
        "message": .string("Góp ý số \(i)"), "status": .string("new"),
        "created_at": .string(String(format: "2026-12-14T05:%02d:00Z", 59 - (i % 60))),
      ])
    }
  }
}

private actor InboxRemote: FeedbackAdminRemote {
  struct ListCall: Sendable {
    let status: FeedbackStatus
    let kind: Feedback.Kind?
    let beforeCreatedAt: String?
    let beforeId: String?
    let limit: Int
  }
  struct SetCall: Sendable {
    let id: String
    let status: FeedbackStatus
    let note: String?
  }

  let role: String
  var rows: [JSONValue]
  let setError: ModerationFailure?
  var listCalls: [ListCall] = []
  var setCalls: [SetCall] = []

  init(role: String, rows: [JSONValue] = [], setError: ModerationFailure? = nil) {
    self.role = role
    self.rows = rows
    self.setError = setError
  }

  func myRole() async throws -> String { role }

  func feedbackList(
    status: FeedbackStatus, kind: Feedback.Kind?, beforeCreatedAt: String?, beforeId: String?, limit: Int
  ) async throws -> JSONValue {
    listCalls.append(.init(status: status, kind: kind, beforeCreatedAt: beforeCreatedAt, beforeId: beforeId, limit: limit))
    let matching = rows.filter {
      $0["status"]?.stringValue == status.rawValue && (kind == nil || $0["kind"]?.stringValue == kind?.rawValue)
    }
    var start = 0
    if let beforeId, let i = matching.firstIndex(where: { $0["id"]?.stringValue == beforeId }) { start = i + 1 }
    let page = Array(matching.dropFirst(start).prefix(limit))
    var counts: [String: JSONValue] = [:]
    for s in FeedbackStatus.allCases {
      counts[s.rawValue] = .number(Double(rows.filter { $0["status"]?.stringValue == s.rawValue }.count))
    }
    return .object(["counts": .object(counts), "items": .array(page)])
  }

  func setFeedback(id: String, status: FeedbackStatus, note: String?) async throws -> JSONValue {
    setCalls.append(.init(id: id, status: status, note: note))
    if let setError { throw setError }
    guard let i = rows.firstIndex(where: { $0["id"]?.stringValue == id }), case .object(var o) = rows[i] else {
      throw ModerationFailure.gone
    }
    o["status"] = .string(status.rawValue)
    if let note { o["admin_note"] = note.isEmpty ? .null : .string(note) }
    rows[i] = .object(o)
    return rows[i]
  }

  func feedbackScreenshotURL(path: String) async throws -> URL { URL(string: "https://example.invalid/\(path)")! }
}

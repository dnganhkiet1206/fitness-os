import ASCNDCore
import Foundation
import Testing

/// Vận hành cho admin (Kiệt 14/12/2026): bảng tình trạng, tra cứu tài khoản, hoàn lượt AI.
@MainActor
private struct AdminOpsTests {
  @Test func nonAdminStopsAfterTheRoleQuestion() async {
    let remote = OpsRemote(role: "moderator")
    let book = AdminOpsBook(userId: "m", remote: remote)
    await book.loadHealth()
    await book.loadAccount(id: "u")
    #expect(book.healthPhase == .notStaff)
    #expect(book.accountPhase == .notStaff)
    #expect(await remote.calls == [])
  }

  @Test func parsesHealth() async {
    let remote = OpsRemote(role: "admin")
    let book = AdminOpsBook(userId: "a", remote: remote)
    await book.loadHealth()
    #expect(book.healthPhase == .ready)
    let h = try? #require(book.health)
    #expect(h?.usersTotal == 4)
    #expect(h?.aiToday.map(\.kind) == ["scan-food"])
    #expect(h?.aiToday.first?.errors == 1)
    #expect(h?.needsAttention == true)
  }

  @Test func parsesAccountWithoutHealthData() async {
    let remote = OpsRemote(role: "admin")
    let book = AdminOpsBook(userId: "a", remote: remote)
    await book.loadAccount(id: "u")
    #expect(book.accountPhase == .ready)
    let a = try? #require(book.account)
    #expect(a?.email == "u@test")
    #expect(a?.tier == nil)
    #expect(a?.creditsRemaining == 4000)
    #expect(a?.operations.count == 2)
    #expect(a?.operations.first?.failed == true)
    #expect(a?.operations.first?.refundable == true)
    #expect(a?.operations.first?.autoReleased == false)
    #expect(a?.operations.last?.paid == true)
  }

  @Test func refundNeedsAReasonAndReloadsTheAccount() async {
    let remote = OpsRemote(role: "admin")
    let book = AdminOpsBook(userId: "a", remote: remote)
    await book.loadAccount(id: "u")
    let short = await book.refund(operation: "op1", reason: "  x ")
    #expect(short == .failure(.server(code: "22023")))
    #expect(!(await remote.calls.contains("refund")))
    let done = await book.refund(operation: "op1", reason: "  AI lỗi, hoàn lượt  ")
    #expect((try? done.get())?.callsRefunded == 1)
    #expect(await remote.refundReasons == ["AI lỗi, hoàn lượt"])
    #expect(book.account?.operations.first?.refunded == true)
    #expect(book.account?.operations.first?.refundable == false)
    #expect(!book.isRefunding("op1"))
  }

  @Test func switchesLoadWithHealthAndPausingNeedsAReason() async throws {
    let remote = OpsRemote(role: "admin")
    let book = AdminOpsBook(userId: "a", remote: remote)
    await book.loadHealth()
    #expect(book.switches.map(\.kind) == ["ai-meal-suggest", "scan-food"])
    let allOn = book.switches.allSatisfy(\.enabled)
    #expect(allOn)
    let noReason = await book.setSwitch(kind: "scan-food", enabled: false, reason: " ")
    guard case .failure = noReason else {
      Issue.record("tắt không lý do phải bị từ chối")
      return
    }
    #expect(await remote.switchCalls.isEmpty)
    _ = await book.setSwitch(kind: "scan-food", enabled: false, reason: " nhà cung cấp lỗi ")
    let off = book.switches.first { $0.kind == "scan-food" }
    #expect(off?.enabled == false)
    #expect(off?.reason == "nhà cung cấp lỗi")
    _ = await book.setSwitch(kind: "scan-food", enabled: true, reason: "bỏ qua")
    let on = book.switches.first { $0.kind == "scan-food" }
    #expect(on?.enabled == true)
    let calls = await remote.switchCalls
    #expect(calls.count == 2)
    #expect(calls.last?.reason == nil)
  }

  @Test func resetNeedsAReasonAndShowsTodaysCountAfterwards() async throws {
    let remote = OpsRemote(role: "admin")
    let book = AdminOpsBook(userId: "a", remote: remote)
    await book.loadAccount(id: "u")
    #expect(book.todayUsage(today: "2026-12-14").map(\.kind) == ["ai-coach", "scan-food"])
    let short = await book.resetUsage(kind: nil, reason: " x ")
    #expect(short == .failure(.server(code: "22023")))
    #expect(await remote.resets.isEmpty)
    let one = try await book.resetUsage(kind: "scan-food", reason: "  quét món lỗi  ").get()
    #expect(one.callsReset == 3)
    #expect(one.kinds.map(\.kind) == ["scan-food"])
    #expect(book.todayUsage(today: "2026-12-14").map(\.kind) == ["ai-coach"])
    let all = try await book.resetUsage(kind: nil, reason: "hỗ trợ khách").get()
    #expect(all.callsReset == 57)
    #expect(book.todayUsage(today: "2026-12-14").isEmpty)
    let again = try await book.resetUsage(kind: nil, reason: "bấm lại").get()
    #expect(again.nothingToReset)
    let resets = await remote.resets
    #expect(resets.map(\.kind) == ["scan-food", nil, nil])
    #expect(resets.first?.user == "u")
    #expect(resets.first?.reason == "quét món lỗi")
    #expect(!book.resetting)
  }

  @Test func resetWithoutAnAccountSendsNothing() async {
    let remote = OpsRemote(role: "admin")
    let book = AdminOpsBook(userId: "a", remote: remote)
    let r = await book.resetUsage(kind: nil, reason: "lý do đủ dài")
    #expect(r == .failure(.server(code: "22023")))
    #expect(await remote.resets.isEmpty)
  }

  @Test func refundFailureIsReported() async {
    let remote = OpsRemote(role: "admin", refundError: .forbidden)
    let book = AdminOpsBook(userId: "a", remote: remote)
    let r = await book.refund(operation: "op1", reason: "lý do đủ dài")
    #expect(r == .failure(.forbidden))
  }
}

private actor OpsRemote: AdminOpsRemote {
  let role: String
  let refundError: ModerationFailure?
  var calls: [String] = []
  var refundReasons: [String] = []
  var refunded: Set<String> = []
  var switchCalls: [(kind: String, enabled: Bool, reason: String?)] = []
  var paused: [String: String] = [:]
  var resets: [(user: String, kind: String?, reason: String)] = []
  /// Lượt hôm nay (2026-12-14) theo tính năng.
  var today: [String: Int] = ["scan-food": 3, "ai-coach": 57]

  init(role: String, refundError: ModerationFailure? = nil) {
    self.role = role
    self.refundError = refundError
  }

  func myRole() async throws -> String { role }

  func userAI(id: String) async throws -> JSONValue {
    calls.append("account")
    return .object([
      "user_id": .string(id), "email": .string("u@test"), "plan": .null,
      "credits": .object(["remaining": .number(4000), "reserved": .number(0), "ledger": .bool(true)]),
      "usage": .array(
        today.keys.sorted().map { k in
          .object(["day": .string("2026-12-14"), "kind": .string(k), "calls": .number(Double(today[k] ?? 0))])
        } + [.object(["day": .string("2026-12-13"), "kind": .string("ai-coach"), "calls": .number(9)])]),
      "operations": .array([
        .object([
          "id": .string("op1"), "kind": .string("scan-food"), "gate": .string("ok"), "status": .string("uncertain"),
          "error_code": .string("provider_error"), "charged_tokens": .null,
          "created_at": .string("2026-12-14T05:00:00Z"), "refunded": .bool(refunded.contains("op1")),
        ]),
        .object([
          "id": .string("op2"), "kind": .string("ai-coach"), "gate": .string("overage"), "status": .string("settled"),
          "charged_tokens": .number(1000), "created_at": .string("2026-12-14T04:00:00Z"), "refunded": .bool(false),
        ]),
      ]),
    ])
  }

  func refundAICall(operation: String, reason: String) async throws -> JSONValue {
    calls.append("refund")
    if let refundError { throw refundError }
    refundReasons.append(reason)
    refunded.insert(operation)
    return .object([
      "status": .string("refunded"), "calls_refunded": .number(1), "tokens_refunded": .number(0),
      "tokens_skipped": .bool(false),
    ])
  }

  func resetAIUsage(user: String, kind: String?, reason: String) async throws -> JSONValue {
    resets.append((user, kind, reason))
    let hit = today.filter { (kind == nil || $0.key == kind) && $0.value > 0 }.sorted { $0.key < $1.key }
    for (k, _) in hit { today[k] = 0 }
    let total = hit.reduce(0) { $0 + $1.value }
    return .object([
      "status": .string(total == 0 ? "nothing_to_reset" : "reset"), "day": .string("2026-12-14"),
      "calls_reset": .number(Double(total)),
      "kinds": .array(hit.map { .object(["kind": .string($0.key), "calls_before": .number(Double($0.value))]) }),
    ])
  }

  func aiSwitches() async throws -> JSONValue {
    .array(
      ["ai-meal-suggest", "scan-food"].map { k in
        .object([
          "kind": .string(k), "enabled": .bool(paused[k] == nil),
          "reason": paused[k].map(JSONValue.string) ?? .null,
        ])
      })
  }

  func setAISwitch(kind: String, enabled: Bool, reason: String?) async throws -> JSONValue {
    switchCalls.append((kind, enabled, reason))
    paused[kind] = enabled ? nil : reason
    return try await aiSwitches()
  }

  func opsHealth() async throws -> JSONValue {
    calls.append("health")
    return .object([
      "users": .object(["total": .number(4), "new_7d": .number(1), "ai_active_7d": .number(2)]),
      "ai_today": .array([
        .object([
          "kind": .string("scan-food"), "calls": .number(2), "settled": .number(1), "released": .number(1),
          "uncertain": .number(0), "errors": .number(1),
        ])
      ]),
      "uncertain_open": .number(0), "stuck_reserved": .number(0), "ledger_mismatch": .number(1),
      "feedback_new": .number(2), "refunds_7d": .number(3),
    ])
  }
}

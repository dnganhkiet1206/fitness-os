public import Foundation
public import Observation

/// One AI operation of an account, as the admin support screen shows it (`admin_user_ai`).
///
/// Một lần gọi AI của một tài khoản (màn tra cứu của admin). `status` là trạng thái giữ chỗ trên
/// server: `reserved` (đang chạy), `settled` (đã xong), `released` (hỏng, đã trả chỗ), `uncertain`
/// (không rõ nhà cung cấp đã tính tiền chưa).
public struct AdminAIOperation: Sendable, Hashable, Identifiable {
  public let id: String
  public let kind: String
  public let paid: Bool
  public let status: String
  public let errorCode: String?
  public let chargedTokens: Int
  public let createdAt: String
  public let refunded: Bool

  public init?(row: JSONValue) {
    guard let id = row["id"]?.stringValue, let kind = row["kind"]?.stringValue,
      let status = row["status"]?.stringValue, let createdAt = row["created_at"]?.stringValue
    else { return nil }
    self.id = id
    self.kind = kind
    paid = row["gate"]?.stringValue == "overage"
    self.status = status
    errorCode = row["error_code"]?.stringValue
    chargedTokens = CommunityHiddenReason.count(row["charged_tokens"])
    self.createdAt = createdAt
    refunded = row["refunded"]?.boolValue ?? false
  }

  /// Lần gọi hỏng hoặc không rõ kết quả — đáng xem trước khi hoàn.
  public var failed: Bool { status == "released" || status == "uncertain" || errorCode != nil }
  /// Lần gọi hỏng mà server đã tự trả lại lượt (và token đang giữ) — không hoàn tay lần nữa.
  public var autoReleased: Bool { status == "released" }
  /// Hoàn được: đã xong hoặc không rõ kết quả, và chưa hoàn lần nào. Đang chạy thì chưa; hỏng
  /// (`released`) thì server đã tự trả lại.
  public var refundable: Bool { (status == "settled" || status == "uncertain") && !refunded }
}

/// One day of AI use for one feature.
///
/// Số lần gọi AI của một tính năng trong một ngày (UTC).
public struct AdminAIUsageDay: Sendable, Hashable {
  public let day: String
  public let kind: String
  public let calls: Int
}

/// The support view of one account: plan, AI credits, recent AI use. Never health data.
///
/// Tra cứu một tài khoản để hỗ trợ: gói, lượt AI, các lần gọi AI gần đây — không có dữ liệu sức
/// khoẻ (Kiệt 14/12/2026).
public struct AdminAIAccount: Sendable, Hashable {
  public let userId: String
  public let email: String?
  public let createdAt: String?
  public let lastSignInAt: String?
  /// `nil` = chưa có gói (miễn phí).
  public let tier: String?
  public let tierExpiresAt: String?
  public let creditsRemaining: Int
  public let creditsReserved: Int
  /// Số dư đã được sổ lượt giải thích (có ít nhất một dòng sổ).
  public let ledgerTracked: Bool
  public let usage: [AdminAIUsageDay]
  public let operations: [AdminAIOperation]

  public init?(row: JSONValue) {
    guard let userId = row["user_id"]?.stringValue else { return nil }
    self.userId = userId
    email = row["email"]?.stringValue
    createdAt = row["created_at"]?.stringValue
    lastSignInAt = row["last_sign_in_at"]?.stringValue
    tier = row["plan"]?["tier"]?.stringValue
    tierExpiresAt = row["plan"]?["expires_at"]?.stringValue
    creditsRemaining = CommunityHiddenReason.count(row["credits"]?["remaining"])
    creditsReserved = CommunityHiddenReason.count(row["credits"]?["reserved"])
    ledgerTracked = row["credits"]?["ledger"]?.boolValue ?? false
    var usage: [AdminAIUsageDay] = []
    if case .array(let a)? = row["usage"] {
      for u in a {
        guard let day = u["day"]?.stringValue, let kind = u["kind"]?.stringValue else { continue }
        usage.append(AdminAIUsageDay(day: day, kind: kind, calls: CommunityHiddenReason.count(u["calls"])))
      }
    }
    self.usage = usage
    if case .array(let a)? = row["operations"] {
      operations = a.compactMap(AdminAIOperation.init(row:))
    } else {
      operations = []
    }
  }
}

/// What a refund did.
///
/// Kết quả hoàn một lượt: `tokensSkipped` = lượt trả phí nhưng tài khoản chưa có sổ lượt, nên
/// chỉ hoàn lượt gọi, chưa hoàn token.
public struct AdminRefundResult: Sendable, Hashable {
  public let alreadyRefunded: Bool
  public let callsRefunded: Int
  public let tokensRefunded: Int
  public let tokensSkipped: Bool

  public init(row: JSONValue) {
    alreadyRefunded = row["status"]?.stringValue == "already_refunded"
    callsRefunded = CommunityHiddenReason.count(row["calls_refunded"])
    tokensRefunded = CommunityHiddenReason.count(row["tokens_refunded"])
    tokensSkipped = row["tokens_skipped"]?.boolValue ?? false
  }
}

/// What resetting today's AI allowance did (`admin_reset_ai_usage`).
///
/// Only the free call count of today (server UTC day) is reset; paid tokens are never touched.
/// `nothingToReset` means the account had no call left to give back for that scope.
///
/// Kết quả reset lượt AI hôm nay: số lần gọi đã trả lại và từng tính năng (số cũ).
public struct AdminUsageResetResult: Sendable, Hashable {
  public let nothingToReset: Bool
  public let day: String?
  public let callsReset: Int
  public let kinds: [AdminAIUsageDay]

  public init(row: JSONValue) {
    nothingToReset = row["status"]?.stringValue == "nothing_to_reset"
    day = row["day"]?.stringValue
    callsReset = CommunityHiddenReason.count(row["calls_reset"])
    var kinds: [AdminAIUsageDay] = []
    if case .array(let a)? = row["kinds"] {
      for k in a {
        guard let kind = k["kind"]?.stringValue else { continue }
        kinds.append(AdminAIUsageDay(day: day ?? "", kind: kind, calls: CommunityHiddenReason.count(k["calls_before"])))
      }
    }
    self.kinds = kinds
  }
}

/// Today's AI use of one feature on the health board.
///
/// Một tính năng AI hôm nay (UTC) trên bảng tình trạng.
public struct AdminAIFeatureToday: Sendable, Hashable, Identifiable {
  public let kind: String
  public let calls: Int
  public let settled: Int
  public let released: Int
  public let uncertain: Int
  public let errors: Int
  public var id: String { kind }
}

/// Read-only counters for running the app (`admin_ops_health`).
///
/// Bảng tình trạng hệ thống (chỉ đọc).
public struct AdminOpsHealth: Sendable, Hashable {
  public let generatedAt: String?
  public let usersTotal: Int
  public let usersNew7d: Int
  public let aiActive7d: Int
  public let aiToday: [AdminAIFeatureToday]
  public let uncertainOpen: Int
  public let stuckReserved: Int
  public let ledgerMismatch: Int
  public let feedbackNew: Int
  public let refunds7d: Int

  public init(row: JSONValue) {
    let n = CommunityHiddenReason.count
    generatedAt = row["generated_at"]?.stringValue
    usersTotal = n(row["users"]?["total"])
    usersNew7d = n(row["users"]?["new_7d"])
    aiActive7d = n(row["users"]?["ai_active_7d"])
    var today: [AdminAIFeatureToday] = []
    if case .array(let a)? = row["ai_today"] {
      for f in a {
        guard let kind = f["kind"]?.stringValue else { continue }
        today.append(
          AdminAIFeatureToday(
            kind: kind, calls: n(f["calls"]), settled: n(f["settled"]), released: n(f["released"]),
            uncertain: n(f["uncertain"]), errors: n(f["errors"])))
      }
    }
    aiToday = today
    uncertainOpen = n(row["uncertain_open"])
    stuckReserved = n(row["stuck_reserved"])
    ledgerMismatch = n(row["ledger_mismatch"])
    feedbackNew = n(row["feedback_new"])
    refunds7d = n(row["refunds_7d"])
  }

  /// Có điều cần xem ngay: lần gọi không rõ kết quả, giữ chỗ bị kẹt, hay sổ lượt lệch.
  public var needsAttention: Bool { uncertainOpen > 0 || stuckReserved > 0 || ledgerMismatch > 0 }
}

/// One AI feature switch (`admin_ai_switches`).
///
/// Công tắc một tính năng AI: `enabled == false` = admin đã tắt tạm (kèm lý do).
public struct AdminAISwitch: Sendable, Hashable, Identifiable {
  public let kind: String
  public let enabled: Bool
  public let reason: String?
  public var id: String { kind }

  public init?(row: JSONValue) {
    guard let kind = row["kind"]?.stringValue else { return nil }
    self.kind = kind
    enabled = row["enabled"]?.boolValue ?? true
    reason = row["reason"]?.stringValue
  }

  static func list(_ v: JSONValue) -> [AdminAISwitch] {
    guard case .array(let a) = v else { return [] }
    return a.compactMap(AdminAISwitch.init(row:))
  }
}

/// Server side of the admin operations screens. Throws `ModerationFailure`, already mapped.
///
/// RPC `admin_user_ai` / `admin_refund_ai_call` / `admin_ops_health` (migration
/// `20261214130000_xsuite_admin_ops.sql`), `admin_reset_ai_usage`
/// (`20261216090000_xsuite_admin_ai_usage_reset.sql`); quyền kiểm ở database.
public protocol AdminOpsRemote: Sendable {
  func myRole() async throws -> String
  func userAI(id: String) async throws -> JSONValue
  func refundAICall(operation: String, reason: String) async throws -> JSONValue
  /// `admin_reset_ai_usage`: `kind == nil` resets every feature of today.
  func resetAIUsage(user: String, kind: String?, reason: String) async throws -> JSONValue
  func opsHealth() async throws -> JSONValue
  /// `admin_ai_switches`: đủ 8 loại.
  func aiSwitches() async throws -> JSONValue
  /// `admin_set_ai_switch`: trả lại cả danh sách sau khi đổi.
  func setAISwitch(kind: String, enabled: Bool, reason: String?) async throws -> JSONValue
}

/// Admin operations of ONE signed-in admin: health board, account lookup, AI call refunds.
///
/// Vận hành cho admin (Kiệt 14/12/2026). Như `FeedbackInboxBook`: client chỉ hỏi `my_app_role()`
/// để biết nên vẽ gì; người không phải admin dừng ở `.notStaff` và không gọi RPC admin nào.
@MainActor @Observable
public final class AdminOpsBook {
  public typealias Phase = ModerationBook.Phase

  /// Lý do hoàn: 3–200 ký tự (như server).
  public static let reasonRange = 3...200

  public let userId: String
  public private(set) var role: AppRole?
  public private(set) var healthPhase: Phase = .loading
  public private(set) var health: AdminOpsHealth?
  public private(set) var accountPhase: Phase = .loading
  public private(set) var account: AdminAIAccount?
  public private(set) var failure: ModerationFailure?
  /// Lần gọi đang được hoàn (chặn bấm đúp).
  public private(set) var refunding: Set<String> = []
  /// Đang reset lượt hôm nay (chặn bấm đúp).
  public private(set) var resetting = false
  /// Công tắc tính năng AI (tải cùng bảng tình trạng).
  public private(set) var switches: [AdminAISwitch] = []
  /// Công tắc đang đổi (chặn bấm đúp).
  public private(set) var switching: Set<String> = []

  @ObservationIgnored private let remote: any AdminOpsRemote
  @ObservationIgnored private var closed = false
  @ObservationIgnored private var accountGeneration = 0

  public init(userId: String, remote: any AdminOpsRemote) {
    self.userId = userId
    self.remote = remote
  }

  public func close() { closed = true }

  public func loadHealth() async {
    do {
      guard try await checkRole() == .admin else {
        if !closed { healthPhase = .notStaff }
        return
      }
      let r = try await remote.opsHealth()
      let sw = try await remote.aiSwitches()
      guard !closed else { return }
      health = AdminOpsHealth(row: r)
      switches = AdminAISwitch.list(sw)
      failure = nil
      healthPhase = .ready
    } catch {
      guard !closed else { return }
      failure = ModerationBook.map(error)
      if healthPhase != .ready { healthPhase = .failed }
    }
  }

  public func loadAccount(id: String) async {
    accountGeneration += 1
    let gen = accountGeneration
    if account?.userId != id {
      account = nil
      accountPhase = .loading
    }
    do {
      guard try await checkRole() == .admin else {
        if !closed, gen == accountGeneration { accountPhase = .notStaff }
        return
      }
      let r = try await remote.userAI(id: id)
      guard !closed, gen == accountGeneration else { return }
      account = AdminAIAccount(row: r)
      failure = nil
      accountPhase = account == nil ? .failed : .ready
    } catch {
      guard !closed, gen == accountGeneration else { return }
      failure = ModerationBook.map(error)
      if accountPhase != .ready { accountPhase = .failed }
    }
  }

  public func isRefunding(_ operation: String) -> Bool { refunding.contains(operation) }

  /// Hoàn một lượt; xong thì đọc lại tài khoản để cờ "đã hoàn" và số dư hiện đúng.
  public func refund(operation: String, reason: String) async -> Result<AdminRefundResult, ModerationFailure> {
    let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
    guard Self.reasonRange.contains(trimmed.count) else { return .failure(.server(code: "22023")) }
    guard !refunding.contains(operation), !closed else { return .failure(.server(code: "22023")) }
    refunding.insert(operation)
    defer { refunding.remove(operation) }
    do {
      let r = AdminRefundResult(row: try await remote.refundAICall(operation: operation, reason: trimmed))
      if let id = account?.userId { await loadAccount(id: id) }
      return .success(r)
    } catch {
      return .failure(ModerationBook.map(error))
    }
  }

  /// Today's AI calls of the loaded account (server UTC day), per feature, busiest first.
  ///
  /// Lượt hôm nay của tài khoản đang xem: ngày mới nhất mà server trả về trùng `today`.
  public func todayUsage(today: String) -> [AdminAIUsageDay] {
    (account?.usage ?? []).filter { $0.day == today && $0.calls > 0 }
      .sorted { $0.calls != $1.calls ? $0.calls > $1.calls : $0.kind < $1.kind }
  }

  /// Reset today's free AI calls of the loaded account (one feature, or every feature when
  /// `kind` is nil), then reload it so the usage list shows the new count.
  ///
  /// Reset lượt hôm nay của tài khoản đang xem. Lý do 3–200 ký tự như server.
  public func resetUsage(kind: String?, reason: String) async -> Result<AdminUsageResetResult, ModerationFailure> {
    let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
    guard Self.reasonRange.contains(trimmed.count) else { return .failure(.server(code: "22023")) }
    guard let user = account?.userId, !resetting, !closed else { return .failure(.server(code: "22023")) }
    resetting = true
    defer { resetting = false }
    do {
      let r = AdminUsageResetResult(row: try await remote.resetAIUsage(user: user, kind: kind, reason: trimmed))
      await loadAccount(id: user)
      return .success(r)
    } catch {
      return .failure(ModerationBook.map(error))
    }
  }

  public func isSwitching(_ kind: String) -> Bool { switching.contains(kind) }

  /// Bật / tắt một tính năng AI. Tắt cần lý do 3–200 ký tự (như server); bật thì không.
  public func setSwitch(kind: String, enabled: Bool, reason: String?) async -> Result<Void, ModerationFailure> {
    let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines)
    if !enabled, !Self.reasonRange.contains(trimmed?.count ?? 0) { return .failure(.server(code: "22023")) }
    guard !switching.contains(kind), !closed else { return .failure(.server(code: "22023")) }
    switching.insert(kind)
    defer { switching.remove(kind) }
    do {
      let r = try await remote.setAISwitch(kind: kind, enabled: enabled, reason: enabled ? nil : trimmed)
      guard !closed else { return .success(()) }
      switches = AdminAISwitch.list(r)
      return .success(())
    } catch {
      return .failure(ModerationBook.map(error))
    }
  }

  private func checkRole() async throws -> AppRole {
    let role = AppRole.from(try await remote.myRole())
    self.role = role
    return role
  }
}

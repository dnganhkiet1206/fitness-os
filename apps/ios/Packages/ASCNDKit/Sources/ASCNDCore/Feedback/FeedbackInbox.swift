public import Foundation
public import Observation

/// Status of one feedback report, as the admin sets it.
///
/// Trạng thái một góp ý (`app_feedback.status`), do admin đổi.
public enum FeedbackStatus: String, CaseIterable, Sendable, Hashable {
  case new
  case inProgress = "in_progress"
  case done
  case wontfix
}

/// One feedback report as the admin inbox shows it (`admin_feedback_list` / `admin_feedback_set`).
///
/// Một góp ý trong hộp thư admin. `kind` lạ (server thêm sau) vẫn hiện, với `kind == nil`.
public struct FeedbackItem: Sendable, Hashable, Identifiable {
  public let id: String
  public let userId: String
  public let kind: Feedback.Kind?
  public let kindRaw: String
  public let message: String
  public let screen: String?
  public let metric: String?
  public let shownValue: String?
  public let expectedValue: String?
  public let screenshotPath: String?
  public let appVersion: String?
  public let os: String?
  public let device: String?
  public let locale: String?
  public let status: FeedbackStatus
  public let adminNote: String?
  /// ISO 8601 như server trả; cũng là con trỏ trang.
  public let createdAt: String
  public let updatedAt: String

  public init?(row: JSONValue) {
    guard let id = row["id"]?.stringValue, let userId = row["user_id"]?.stringValue,
      let status = row["status"]?.stringValue.flatMap(FeedbackStatus.init(rawValue:)),
      let createdAt = row["created_at"]?.stringValue
    else { return nil }
    self.id = id
    self.userId = userId
    kindRaw = row["kind"]?.stringValue ?? ""
    kind = Feedback.Kind(rawValue: kindRaw)
    message = row["message"]?.stringValue ?? ""
    screen = row["screen"]?.stringValue
    metric = row["metric"]?.stringValue
    shownValue = row["shown_value"]?.stringValue
    expectedValue = row["expected_value"]?.stringValue
    screenshotPath = row["screenshot_path"]?.stringValue
    appVersion = row["app_version"]?.stringValue
    os = row["os"]?.stringValue
    device = row["device"]?.stringValue
    locale = row["locale"]?.stringValue
    self.status = status
    adminNote = row["admin_note"]?.stringValue
    self.createdAt = createdAt
    updatedAt = row["updated_at"]?.stringValue ?? createdAt
  }
}

/// Number of reports in each status.
///
/// Số góp ý mỗi trạng thái (đếm trên MỌI loại, không theo bộ lọc loại).
public struct FeedbackCounts: Sendable, Hashable {
  public private(set) var values: [FeedbackStatus: Int]

  public init(values: [FeedbackStatus: Int] = [:]) { self.values = values }

  init(row: JSONValue?) {
    var v: [FeedbackStatus: Int] = [:]
    for s in FeedbackStatus.allCases { v[s] = CommunityHiddenReason.count(row?[s.rawValue]) }
    values = v
  }

  public subscript(_ status: FeedbackStatus) -> Int { values[status] ?? 0 }

  mutating func move(from: FeedbackStatus, to: FeedbackStatus) {
    guard from != to else { return }
    values[from] = max(0, self[from] - 1)
    values[to] = self[to] + 1
  }
}

/// Server side of the admin feedback inbox. Throws `ModerationFailure`, already mapped.
///
/// Hộp thư góp ý trên server: RPC `admin_feedback_*` (migration
/// `20261214090000_xsuite_feedback_admin.sql`), quyền kiểm ở database.
public protocol FeedbackAdminRemote: Sendable {
  /// `my_app_role()`.
  func myRole() async throws -> String
  /// `admin_feedback_list`: `{counts, items}`. `limit` 0 = chỉ số đếm.
  func feedbackList(
    status: FeedbackStatus, kind: Feedback.Kind?, beforeCreatedAt: String?, beforeId: String?, limit: Int
  ) async throws -> JSONValue
  /// `admin_feedback_set`: dòng sau khi đổi. `note` nil = giữ ghi chú, "" = xoá.
  func setFeedback(id: String, status: FeedbackStatus, note: String?) async throws -> JSONValue
  /// Link ký tạm (10 phút) tới ảnh trong bucket riêng tư `feedback`.
  func feedbackScreenshotURL(path: String) async throws -> URL
}

/// The admin feedback inbox of ONE account (admins only).
///
/// Hộp thư góp ý (Lát 2, Kiệt duyệt mock 14/12/2026). Như `AdminBook`: client chỉ hỏi
/// `my_app_role()` để biết nên vẽ gì; người không phải admin dừng ở `.notStaff` và không gọi RPC
/// admin nào. Đổi trạng thái chỉ ở màn chi tiết; dòng trả về thay dòng cũ, số đếm dời theo.
@MainActor @Observable
public final class FeedbackInboxBook {
  public typealias Phase = ModerationBook.Phase
  public typealias DecisionResult = ModerationBook.DecisionResult

  public static let pageSize = 50

  public let userId: String
  /// `nil` = chưa hỏi.
  public private(set) var role: AppRole?
  public private(set) var phase: Phase = .loading
  public private(set) var failure: ModerationFailure?
  public private(set) var counts = FeedbackCounts()
  /// Các dòng đã tải của bộ lọc hiện tại. Dòng vừa đổi sang trạng thái khác vẫn nằm đây (màn chi
  /// tiết đang mở cần nó) nhưng `visible` bỏ nó đi.
  public private(set) var items: [FeedbackItem] = []
  public private(set) var status: FeedbackStatus = .new
  public private(set) var kind: Feedback.Kind?
  public private(set) var hasMore = false
  public private(set) var loadingMore = false
  /// Góp ý đang có lệnh đổi chưa xong (chặn bấm đúp).
  public private(set) var saving: Set<String> = []

  @ObservationIgnored private let remote: any FeedbackAdminRemote
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var closed = false

  public init(userId: String, remote: any FeedbackAdminRemote) {
    self.userId = userId
    self.remote = remote
  }

  public func close() { closed = true }

  /// Dòng hiện trong danh sách: đúng trạng thái và loại đang lọc.
  public var visible: [FeedbackItem] {
    items.filter { $0.status == status && (kind == nil || $0.kind == kind) }
  }

  public func item(id: String) -> FeedbackItem? { items.first { $0.id == id } }
  public func isSaving(_ id: String) -> Bool { saving.contains(id) }

  /// Chỉ vai trò + số đếm — hàng "Feedback inbox" ở Cài đặt (huy hiệu "7 new"). Người không phải
  /// admin: chỉ một lời gọi `my_app_role`.
  public func loadBadge() async {
    do {
      let role = try await checkRole()
      guard role == .admin, !closed else { return }
      let r = try await remote.feedbackList(status: .new, kind: nil, beforeCreatedAt: nil, beforeId: nil, limit: 0)
      guard !closed else { return }
      counts = FeedbackCounts(row: r["counts"])
    } catch {
      // Huy hiệu là phụ: lỗi thì giữ số cũ, không hiện lỗi ở Cài đặt.
    }
  }

  /// Trang đầu của bộ lọc hiện tại. Luôn hỏi lại vai trò trước.
  public func load() async {
    generation += 1
    let gen = generation
    do {
      let role = try await checkRole()
      guard !closed, gen == generation else { return }
      guard role == .admin else {
        phase = .notStaff
        return
      }
      let r = try await remote.feedbackList(
        status: status, kind: kind, beforeCreatedAt: nil, beforeId: nil, limit: Self.pageSize)
      guard !closed, gen == generation else { return }
      apply(r, append: false)
      failure = nil
      phase = .ready
    } catch {
      guard !closed, gen == generation else { return }
      failure = ModerationBook.map(error)
      if phase != .ready { phase = .failed }
    }
  }

  /// Đổi bộ lọc: xoá danh sách cũ rồi đọc lại (đọc hỏng thì hiện lỗi, không hiện dòng của bộ lọc cũ).
  public func select(status: FeedbackStatus, kind: Feedback.Kind?) async {
    guard status != self.status || kind != self.kind else { return }
    self.status = status
    self.kind = kind
    items = []
    hasMore = false
    phase = .loading
    await load()
  }

  /// Trang sau, bắt đầu dưới dòng cuối đã tải của bộ lọc.
  public func loadMore() async {
    guard phase == .ready, hasMore, !loadingMore, !closed,
      let last = items.last(where: { $0.status == status && (kind == nil || $0.kind == kind) })
    else { return }
    let gen = generation
    loadingMore = true
    defer { loadingMore = false }
    do {
      let r = try await remote.feedbackList(
        status: status, kind: kind, beforeCreatedAt: last.createdAt, beforeId: last.id, limit: Self.pageSize)
      guard !closed, gen == generation else { return }
      apply(r, append: true)
    } catch {
      guard !closed, gen == generation else { return }
      failure = ModerationBook.map(error)
    }
  }

  /// Đổi trạng thái (lưu ngay khi chạm). Cùng trạng thái thì không gọi server.
  public func setStatus(id: String, _ status: FeedbackStatus) async -> DecisionResult {
    guard let current = item(id: id), current.status != status else { return .ignored }
    return await save(id: id, status: status, note: nil)
  }

  /// Lưu ghi chú (khi rời màn chi tiết). Không đổi thì không gọi server.
  public func setNote(id: String, _ note: String) async -> DecisionResult {
    guard let current = item(id: id) else { return .ignored }
    let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed != (current.adminNote ?? "") else { return .ignored }
    return await save(id: id, status: current.status, note: String(trimmed.prefix(Feedback.maxLength)))
  }

  /// Link ký tạm tới ảnh; `nil` khi không có ảnh hay không tạo được link.
  public func screenshotURL(for item: FeedbackItem) async -> URL? {
    guard let path = item.screenshotPath else { return nil }
    return try? await remote.feedbackScreenshotURL(path: path)
  }

  // MARK: - Nội bộ

  private func save(id: String, status: FeedbackStatus, note: String?) async -> DecisionResult {
    guard !saving.contains(id), !closed else { return .ignored }
    saving.insert(id)
    defer { saving.remove(id) }
    do {
      let row = try await remote.setFeedback(id: id, status: status, note: note)
      guard !closed else { return .done }
      if let updated = FeedbackItem(row: row), let i = items.firstIndex(where: { $0.id == id }) {
        counts.move(from: items[i].status, to: updated.status)
        items[i] = updated
      }
      return .done
    } catch {
      return .failed(ModerationBook.map(error))
    }
  }

  private func apply(_ r: JSONValue, append: Bool) {
    counts = FeedbackCounts(row: r["counts"])
    var rows: [FeedbackItem] = []
    if case .array(let a)? = r["items"] { rows = a.compactMap(FeedbackItem.init(row:)) }
    if append {
      let known = Set(items.map(\.id))
      items += rows.filter { !known.contains($0.id) }
    } else {
      items = rows
    }
    hasMore = rows.count == Self.pageSize
  }

  private func checkRole() async throws -> AppRole {
    let role = AppRole.from(try await remote.myRole())
    self.role = role
    return role
  }
}

public import Foundation

/// In-app feedback: one report (problem, idea, or a number that looks wrong) sent through the offline queue.
///
/// A report becomes ONE `app_feedback` row (migration `20261213090000_app_feedback.sql`). The row id
/// is chosen when Send is tapped, so a replay after a lost response never creates a second row. A
/// screenshot is uploaded first, only when online; offline, the report goes without it.
///
/// Góp ý trong app (Kiệt duyệt 13/12/2026, mock `feedback-system.html`): một ô chữ, gửi được khi
/// mất mạng. Ảnh chụp chỉ đi khi có mạng; mất mạng thì gửi chữ, không chờ ảnh.
public enum Feedback {
  /// `kind` của outbox → bảng `app_feedback`.
  public static let outboxKind = "app_feedback"
  /// Bucket RIÊNG TƯ của ảnh chụp; thư mục đầu là id người dùng.
  public static let bucket = "feedback"
  /// Trần của bucket (2 MiB) — ảnh nén lớn hơn thì gửi không kèm ảnh.
  public static let maxScreenshotBytes = 2 * 1024 * 1024
  /// `CHECK (char_length(btrim(message)) BETWEEN 5 AND 2000)`.
  public static let minLength = 5
  public static let maxLength = 2000

  public enum Kind: String, CaseIterable, Sendable, Hashable {
    case problem, idea, metric
  }

  /// Con số người dùng nói là sai (Lát 2: "Số này sai?" trên thẻ chỉ số).
  public struct Metric: Sendable, Hashable {
    public let name: String
    public let shown: String
    public let expected: String?

    public init(name: String, shown: String, expected: String? = nil) {
      self.name = name
      self.shown = shown
      self.expected = expected
    }
  }

  /// Thông tin máy đi kèm, không có gì định danh người dùng.
  public struct Device: Sendable, Hashable {
    public let appVersion: String
    public let os: String
    public let model: String
    public let locale: String

    public init(appVersion: String, os: String, model: String, locale: String) {
      self.appVersion = appVersion
      self.os = os
      self.model = model
      self.locale = locale
    }
  }

  /// Chữ sẽ gửi: bỏ khoảng trắng hai đầu, cắt ở `maxLength` ký tự.
  public static func message(_ raw: String) -> String {
    String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
  }

  /// Nút Gửi bấm được: tin đủ `minLength` ký tự sau khi bỏ khoảng trắng.
  public static func canSend(_ raw: String) -> Bool { message(raw).count >= minLength }

  /// `<user_id>/<id>.jpg` — đúng thư mục mà policy storage và CHECK của bảng đòi.
  public static func screenshotPath(userId: String, id: String) -> String {
    "\(userId.lowercased())/\(id.lowercased()).jpg"
  }

  /// Cắt một trường phụ về trần cột của nó; chuỗi rỗng thành `null`.
  static func field(_ s: String?, _ limit: Int) -> JSONValue {
    guard let s, case let t = s.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return .null }
    return .string(String(t.prefix(limit)))
  }

  /// Hàng outbox của một lần gửi. `message` phải đã qua `canSend`.
  public static func entry(
    id: String, userId: String, kind: Kind, message raw: String, screen: String?, metric: Metric? = nil,
    screenshotPath: String?, device: Device, createdAt: EpochMillis
  ) -> OutboxEntry {
    let id = id.lowercased()
    let row: [String: JSONValue] = [
      "id": .string(id),
      "user_id": .string(userId),
      "kind": .string(kind.rawValue),
      "message": .string(message(raw)),
      "screen": field(screen, 80),
      "metric": field(metric?.name, 80),
      "shown_value": field(metric?.shown, 80),
      "expected_value": field(metric?.expected, 80),
      "screenshot_path": field(screenshotPath, 200),
      "app_version": field(device.appVersion, 40),
      "os": field(device.os, 40),
      "device": field(device.model, 60),
      "locale": field(device.locale, 20),
    ]
    return OutboxEntry(id: id, userId: userId, kind: outboxKind, payload: .object(row), createdAt: createdAt)
  }
}

/// Uploads a feedback screenshot to the private `feedback` bucket.
///
/// Tải ảnh chụp lên bucket `feedback`. Chỉ gọi khi có mạng.
public protocol FeedbackScreenshotUploader: Sendable {
  func upload(path: String, jpeg: Data) async throws
}

/// Sends one feedback report: optional screenshot upload, then a durable outbox row.
///
/// Gửi một góp ý. Ảnh hỏng hay quá lớn không chặn lần gửi: báo cáo vẫn đi, không kèm ảnh. Chỉ
/// khi không ghi được vào hàng đợi trên máy mới là hỏng.
@MainActor
public final class FeedbackSender {
  public enum Outcome: Sendable, Hashable {
    /// Đã vào hàng đợi; `screenshot` = ảnh đã lên server.
    case queued(screenshot: Bool)
    /// Tin quá ngắn.
    case tooShort
    /// Lần gửi trước còn đang chạy (chạm hai lần lúc ảnh đang tải).
    case busy
    /// Không ghi được vào hàng đợi trên máy.
    case failed
  }

  private let userId: String
  private let store: any PlanWriteStore
  private let uploader: (any FeedbackScreenshotUploader)?
  private let clock: any WallClock
  private let makeId: @Sendable () -> String
  private let onEnqueued: @MainActor (OutboxEntry) -> Void
  private var sending = false

  public init(
    userId: String, store: any PlanWriteStore, uploader: (any FeedbackScreenshotUploader)?,
    clock: any WallClock = SystemWallClock(),
    makeId: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() },
    onEnqueued: @escaping @MainActor (OutboxEntry) -> Void = { _ in }
  ) {
    self.userId = userId
    self.store = store
    self.uploader = uploader
    self.clock = clock
    self.makeId = makeId
    self.onEnqueued = onEnqueued
  }

  /// - Parameters:
  ///   - screenshot: JPEG đã nén; `nil` = không kèm ảnh.
  ///   - online: có mạng lúc bấm Gửi. Không có thì không thử tải ảnh.
  public func send(
    kind: Feedback.Kind, message: String, screen: String?, metric: Feedback.Metric? = nil,
    screenshot: Data?, online: Bool, device: Feedback.Device
  ) async -> Outcome {
    guard Feedback.canSend(message) else { return .tooShort }
    // Chạm hai lần trong lúc ảnh đang tải: lần sau không thành báo cáo thứ hai.
    guard !sending else { return .busy }
    sending = true
    defer { sending = false }
    let id = makeId()
    var path: String?
    if online, let jpeg = screenshot, !jpeg.isEmpty, jpeg.count <= Feedback.maxScreenshotBytes, let uploader {
      let p = Feedback.screenshotPath(userId: userId, id: id)
      if (try? await uploader.upload(path: p, jpeg: jpeg)) != nil { path = p }
    }
    let entry = Feedback.entry(
      id: id, userId: userId, kind: kind, message: message, screen: screen, metric: metric,
      screenshotPath: path, device: device, createdAt: clock.nowMillis())
    do {
      try await store.enqueue([entry])
    } catch {
      return .failed
    }
    onEnqueued(entry)
    return .queued(screenshot: path != nil)
  }
}

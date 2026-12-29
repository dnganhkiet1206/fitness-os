public import Foundation

/// The user's permission to send personal data to the AI provider (Google Gemini). App Store Review 5.1.2(i): say where
/// the data goes and get explicit permission before the first send. One answer per account and device; a new device or
/// another account asks again. Nothing here is synced: the permission is only about what this app sends.
///
/// Quyền gửi dữ liệu cho AI của Google (Kiệt 27/12/2026, bản gọn: hỏi một lần). Chưa đồng ý thì không lời gọi AI nào rời
/// máy: `ConsentingEdgeCaller` chặn ở đường gọi chung, không dựa vào từng màn nhớ hỏi.
public enum AIConsent {
  /// Bump it when the app starts sending a new kind of data or uses another provider: everyone is asked again.
  ///
  /// Tăng số này khi gửi thêm loại dữ liệu hoặc đổi nhà cung cấp AI: ai cũng được hỏi lại.
  public static let version = 1

  /// Whether a function passes the user's data on to the AI provider. Written without `default`, so a new function
  /// cannot be added without deciding this.
  ///
  /// Hàm nào chuyển dữ liệu người dùng cho AI. Không có `default`: thêm hàm mới là phải trả lời câu này.
  public static func isRequired(for fn: EdgeFunction.Name) -> Bool {
    switch fn {
    case .mealSuggest, .scanFood, .weeklyReview, .smartNudges, .coach, .coachMemory, .logParse, .bodyCheck: true
    case .verifyPurchase, .storeWebhook, .deleteAccount, .adminArt, .foodLookup: false
    }
  }
}

/// Where the permission of one account is kept on this device.
///
/// Chỗ giữ câu trả lời của một tài khoản trên máy này.
public struct AIConsentStore: Sendable {
  private let store: any KeyValueStore
  private let key: String

  public init(store: any KeyValueStore, userId: String) {
    self.store = store
    key = "ascnd-ai-consent.\(userId)"
  }

  /// Only an answer to the current wording counts.
  public var isGranted: Bool { store.string(forKey: key) == String(AIConsent.version) }
  public func grant() { store.set(String(AIConsent.version), forKey: key) }
  public func revoke() { store.remove(key) }
}

/// An `EdgeCaller` that lets an AI function through only while the user allows it. It is asked at every call, so turning
/// the permission off takes effect at once.
///
/// Đường gọi hàm có chốt quyền: hỏi lại ở mỗi lần gọi, nên tắt trong Cài đặt là ngừng gửi ngay.
public struct ConsentingEdgeCaller: EdgeCaller {
  private let base: any EdgeCaller
  private let isAllowed: @Sendable () async -> Bool

  public init(base: any EdgeCaller, isAllowed: @escaping @Sendable () async -> Bool) {
    self.base = base
    self.isAllowed = isAllowed
  }

  public func call(
    _ fn: EdgeFunction.Name, body: [String: JSONValue], operationID: UUID
  ) async throws(EdgeFunction.Failure) -> JSONValue? {
    if AIConsent.isRequired(for: fn) {
      guard await isAllowed() else { throw .consentNeeded }
    }
    return try await base.call(fn, body: body, operationID: operationID)
  }
}

/// The same check for the coach's streamed answers.
///
/// Cùng chốt ấy cho luồng trả lời của Coach (trò chuyện đang ẩn, code vẫn giữ).
public struct ConsentingCoachStream: CoachStream {
  private let base: any CoachStream
  private let isAllowed: @Sendable () async -> Bool

  public init(base: any CoachStream, isAllowed: @escaping @Sendable () async -> Bool) {
    self.base = base
    self.isAllowed = isAllowed
  }

  public func stream(
    messages: [Coach.Message], lang: String, date: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
    waterUnit: Water.Unit, operationID: UUID
  ) -> AsyncThrowingStream<String, any Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        guard await isAllowed() else {
          continuation.finish(throwing: EdgeFunction.Failure.consentNeeded)
          return
        }
        do {
          for try await piece in base.stream(
            messages: messages, lang: lang, date: date, tzOffset: tzOffset, checks: checks, waterUnit: waterUnit,
            operationID: operationID)
          { continuation.yield(piece) }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}

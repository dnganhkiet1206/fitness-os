public import Foundation

/// Calling Supabase Edge Functions: no call without a session; failures mapped to one shared table of
/// messages.
///
/// Gọi edge function của Supabase (#527) — `lib/edge.ts` + `lib/edge-failure.ts`
/// + `EDGE_FUNCTIONS` của `lib/backend.ts` @ fac9ac2.
///
/// Như RN: chưa có phiên thì không gọi (`unauthorised`); lỗi phân theo thứ
/// người đọc làm được gì với nó — 404 chưa triển khai, 401/403 đăng nhập lại,
/// 429 (hết lượt của mình hay nhà cung cấp từ chối) quay lại sau, 5xx dịch vụ
/// AI lỗi, mất mạng, còn lại không rõ. Core chỉ biết giao thức; lớp Supabase ở
/// `ASCNDBackend` (`SupabaseEdgeCaller`).
public enum EdgeFunction {
  /// Mọi edge function app gọi (`EDGE_FUNCTIONS`) — cũng là danh sách triển khai.
  public enum Name: String, Sendable, Hashable, CaseIterable {
    case mealSuggest = "ai-meal-suggest"
    case scanFood = "scan-food"
    case weeklyReview = "ai-weekly-review"
    case smartNudges = "ai-smart-nudges"
    case coach = "ai-coach"
    case coachMemory = "ai-coach-memory"
    /// "Ghi hôm nay": câu kể → các mục (19/10).
    case logParse = "ai-log-parse"
    /// Đo cơ thể bằng AI trong Ảnh tiến trình (04/11): ước tính tỉ lệ mỡ của một ảnh.
    case bodyCheck = "body-check"
    case verifyPurchase = "verify-purchase"
    case storeWebhook = "store-webhook"
    case deleteAccount = "delete-account"
    case adminArt = "admin-art"
    /// USDA FoodData Central lookup (barcode fallback, R2). Backend-only key.
    case foodLookup = "food-lookup"
  }

  /// `EdgeFailure`.
  public enum Failure: String, Error, Sendable, Hashable, CaseIterable {
    case notDeployed = "not-deployed"
    case providerError = "provider-error"
    /// Nhà cung cấp AI thật sự quá tải / không phục vụ (`ai_unavailable`, 503, 402) —
    /// khác lỗi thường của hàm (AI trả sai định dạng, lỗi máy chủ): chỉ ca này mới
    /// được báo "quá tải" (24/10, Kiệt: không báo tuỳ tiện gây hiểu nhầm).
    case overloaded
    case unauthorised
    case rateLimited = "rate-limited"
    /// Hết lượt AI của chính người dùng trong ngày (`quotaExceeded` của máy chủ, 429
    /// kèm câu "hết lượt") — khác máy chủ quá tải: chờ ít phút không giúp gì.
    case quotaExceeded = "quota-exceeded"
    case offline
    /// Hết giờ chờ (KOA-T09): server chưa gửi byte đầu trong ngân sách, hoặc luồng đang
    /// trả lời thì im quá lâu — khác mất mạng (không bảo người dùng "kiểm tra internet").
    case timedOut = "timed-out"
    /// Luồng trả lời kết thúc mà không có `[DONE]`, hoặc không có chữ nào (KOA-T06): câu
    /// trả lời bị cắt giữa chừng — khác lỗi máy chủ, thử lại thường được.
    case incomplete
    /// Server permanently refused this request for this account (machine
    /// `code` in the body, e.g. a purchase owned by another account).
    /// Retrying unchanged can never succeed — distinct from `unauthorised`,
    /// where signing in again may help.
    case rejected
    /// An admin paused this AI feature (`feature_paused`, 503): not overloaded and not the
    /// user's quota — the feature is off for a while.
    /// Admin đã tắt tạm tính năng AI này (14/12/2026): không phải quá tải, không phải hết lượt.
    case paused
    /// The user has not agreed to send data to the AI provider (`AIConsent`): nothing was sent.
    /// Chưa đồng ý gửi dữ liệu cho AI: không có gì rời máy.
    case consentNeeded = "consent-needed"
    case unknown

    /// AI quá tải / hết lượt ở máy chủ (24/10, Kiệt: "AI quá tải mà app không hề báo
    /// gì") — mọi tính năng AI phải nói ra, không im lặng.
    public var isBusy: Bool { self == .overloaded || self == .rateLimited || self == .quotaExceeded }
  }

  /// `classify`: theo mã HTTP nếu có, không thì theo câu lỗi mạng.
  public static func classify(status: Int?, message: String) -> Failure {
    // Machine-readable permanent refusal wins over the HTTP status table:
    // ownership conflicts arrive as 403/409 but are not a session problem.
    if message.contains("\"code\":\"ownership_conflict\"")
      || message.contains("\"code\": \"ownership_conflict\"")
      || message.contains("\"code\":\"invalid_transaction\"")
      || message.contains("\"code\": \"invalid_transaction\"")
      || message.contains("\"code\":\"sandbox_over_production\"")
      || message.contains("\"code\": \"sandbox_over_production\"")
    {
      return .rejected
    }
    // An identical retry while the first call of the same operation is still
    // running (server result recovery, 2026-12-12): nothing failed and nothing
    // is overloaded — the answer is just not ready yet, so say "taking long,
    // try again" rather than "AI overloaded" (Kiệt 24/10).
    // Gửi trùng lúc lượt đầu còn chạy: không phải quá tải, chỉ là chưa xong.
    if status == 409, message.contains("operation_in_progress") { return .timedOut }
    // Paused by an admin: a 503 that must not read as "AI overloaded" (Kiệt 24/10).
    if message.contains("feature_paused") { return .paused }
    if status == 404 { return .notDeployed }
    if status == 401 || status == 403 { return .unauthorised }
    if status == 429 {
      let m = message.lowercased()
      return m.contains("hết lượt") || m.contains("quota") ? .quotaExceeded : .rateLimited
    }
    // Nhà cung cấp AI hết hạn mức ("Credits exhausted") / quá tải.
    if status == 402 || status == 503 || status == 529 { return .overloaded }
    if let status, status >= 500 {
      return message.contains("ai_unavailable") ? .overloaded : .providerError
    }
    // `/failed to (send|fetch)|network|fetch failed/i`
    let m = message.lowercased()
    if m.contains("failed to send") || m.contains("failed to fetch") || m.contains("network") || m.contains("fetch failed") {
      return .offline
    }
    return .unknown
  }
}

/// One Edge Function call: JSON in, JSON out; `nil` when the function returns nothing.
/// `operationID` identifies the caller's logical operation, not one transport
/// attempt: retries of that operation reuse it so the server can refuse a
/// second dispatch; a new user action mints a new ID.
///
/// Một lần gọi edge function: thân JSON vào, JSON ra. `nil` khi hàm trả rỗng.
public protocol EdgeCaller: Sendable {
  func call(_ fn: EdgeFunction.Name, body: [String: JSONValue], operationID: UUID) async throws(EdgeFunction.Failure) -> JSONValue?
}

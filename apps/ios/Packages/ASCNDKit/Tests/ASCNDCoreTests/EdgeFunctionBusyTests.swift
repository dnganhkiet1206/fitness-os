import Testing
@testable import ASCNDCore

/// AI quá tải phải được nói ra (Kiệt 24/10): 429 / 5xx / 402 đều là "bận".
struct EdgeFunctionBusyTests {
  @Test func overloadAndQuotaAreBusy() {
    #expect(EdgeFunction.classify(status: 429, message: "") == .rateLimited)
    #expect(EdgeFunction.classify(status: 429, message: #"{"error":"Rate limited"}"#) == .rateLimited)
    #expect(
      EdgeFunction.classify(status: 429, message: #"{"error":"Đã dùng hết lượt AI hôm nay. Vui lòng thử lại vào ngày mai."}"#)
        == .quotaExceeded)
    #expect(EdgeFunction.Failure.quotaExceeded.isBusy)
    #expect(EdgeFunction.classify(status: 503, message: "") == .overloaded)
    #expect(EdgeFunction.classify(status: 502, message: #"{"error":"ai_unavailable"}"#) == .overloaded)
    #expect(EdgeFunction.classify(status: 402, message: "Credits exhausted") == .overloaded)
    // Lỗi thường của hàm KHÔNG phải quá tải — không được báo "quá tải".
    #expect(EdgeFunction.classify(status: 502, message: #"{"error":"ai_incomplete"}"#) == .providerError)
    #expect(EdgeFunction.classify(status: 500, message: #"{"error":"ai_failed"}"#) == .providerError)
    #expect(!EdgeFunction.Failure.providerError.isBusy)
    #expect(EdgeFunction.Failure.rateLimited.isBusy && EdgeFunction.Failure.overloaded.isBusy)
    #expect(!EdgeFunction.Failure.offline.isBusy && !EdgeFunction.Failure.notDeployed.isBusy)
  }

  /// Result recovery (2026-12-12): a duplicate whose first call is still running is "taking long",
  /// never "overloaded"; any other 409 stays unknown.
  @Test func operationInProgressIsTimedOutNotBusy() {
    let inProgress = EdgeFunction.classify(status: 409, message: #"{"error":"operation_in_progress"}"#)
    #expect(inProgress == .timedOut)
    #expect(!inProgress.isBusy)
    #expect(EdgeFunction.classify(status: 409, message: #"{"error":"duplicate_operation"}"#) == .unknown)
    #expect(EdgeFunction.classify(status: 200, message: "operation_in_progress") == .unknown)
  }

  /// AI feature switches (2026-12-14): a paused feature is a 503 that must read as "paused",
  /// never "overloaded", and a retry must not keep the operation ID.
  @Test func featurePausedIsPausedNotOverloaded() {
    let paused = EdgeFunction.classify(
      status: 503, message: #"{"error":"Tính năng AI này đang tạm dừng.","code":"feature_paused"}"#)
    #expect(paused == .paused)
    #expect(!paused.isBusy)
    #expect(!paused.mayHaveCompleted)
    #expect(EdgeFunction.classify(status: 503, message: #"{"error":"ai_unavailable"}"#) == .overloaded)
  }
}

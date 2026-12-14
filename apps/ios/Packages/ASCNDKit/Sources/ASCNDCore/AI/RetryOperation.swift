public import Foundation

/// Which operation ID a one-shot AI request should carry, so a retry of the same request can get the
/// server's kept answer back instead of being charged again.
///
/// The server keeps the final answer of a one-shot AI call for 24 hours under its operation ID
/// (`ai_operation_results`, 2026-12-12). Reusing the ID only helps when the first call may have
/// finished without the app seeing it: the request timed out, the connection dropped, or the
/// answer was cut off. When the server clearly answered with an error, the same ID would only ever
/// get `409 duplicate_operation` back, so the next try must start a new operation.
///
/// Thử lại cùng một yêu cầu AI một-lượt: giữ mã thao tác khi chưa biết lượt đầu có xong không (hết
/// giờ, mất mạng, bị cắt) để server trả lại kết quả đã lưu; server đã báo lỗi rõ thì bỏ mã — giữ lại
/// chỉ nhận 409 mãi.
public struct RetryOperation<Request: Equatable & Sendable>: Sendable {
  private var pending: (request: Request, id: UUID)?

  public init() {}

  /// The ID to send for `request`: the pending one when this is a retry of the identical request,
  /// otherwise a new one.
  public mutating func begin(_ request: Request, makeID: () -> UUID = { UUID() }) -> UUID {
    if let pending, pending.request == request { return pending.id }
    let id = makeID()
    pending = (request, id)
    return id
  }

  /// The call returned an answer: the next request is a new operation.
  public mutating func succeeded() { pending = nil }

  /// The call failed: keep the ID only if the server may have finished it anyway.
  public mutating func failed(_ failure: EdgeFunction.Failure) {
    if !failure.mayHaveCompleted { pending = nil }
  }
}

extension EdgeFunction.Failure {
  /// The server may have completed the operation although the app saw no answer, so a retry under
  /// the same operation ID can return the kept result (or "still running").
  ///
  /// Server có thể đã làm xong dù app không nhận được câu trả lời.
  public var mayHaveCompleted: Bool { self == .timedOut || self == .offline || self == .incomplete }
}

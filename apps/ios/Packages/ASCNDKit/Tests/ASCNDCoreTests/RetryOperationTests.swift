import Foundation
import Testing
@testable import ASCNDCore

/// Thử lại cùng mã thao tác chỉ khi lượt đầu có thể đã xong (lưu kết quả AI, 12/12).
struct RetryOperationTests {
  private let a = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!
  private let b = UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!

  @Test func identicalRetryAfterTimeoutKeepsTheID() {
    var op = RetryOperation<String>()
    #expect(op.begin("req", makeID: { a }) == a)
    op.failed(.timedOut)
    #expect(op.begin("req", makeID: { b }) == a)
    op.failed(.offline)
    #expect(op.begin("req", makeID: { b }) == a)
    op.failed(.incomplete)
    #expect(op.begin("req", makeID: { b }) == a)
  }

  @Test func clearServerErrorStartsANewOperation() {
    for failure in [EdgeFunction.Failure.providerError, .overloaded, .rateLimited, .quotaExceeded, .unauthorised, .notDeployed, .rejected, .unknown] {
      var op = RetryOperation<String>()
      _ = op.begin("req", makeID: { a })
      op.failed(failure)
      #expect(op.begin("req", makeID: { b }) == b, "\(failure) phải mint mã mới — giữ mã cũ chỉ nhận 409 mãi")
    }
  }

  @Test func successOrADifferentRequestStartsANewOperation() {
    var op = RetryOperation<String>()
    _ = op.begin("req", makeID: { a })
    op.succeeded()
    #expect(op.begin("req", makeID: { b }) == b)

    var other = RetryOperation<String>()
    _ = other.begin("req", makeID: { a })
    other.failed(.timedOut)
    #expect(other.begin("another", makeID: { b }) == b)
  }

  @Test func onlyUnknownOutcomesMayHaveCompleted() {
    let kept = EdgeFunction.Failure.allCases.filter(\.mayHaveCompleted)
    #expect(Set(kept) == [.timedOut, .offline, .incomplete])
  }
}

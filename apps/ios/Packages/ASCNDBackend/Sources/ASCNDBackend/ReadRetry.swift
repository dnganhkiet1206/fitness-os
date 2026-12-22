import Foundation
public import Supabase

/// Decides whether a failed read is worth retrying.
///
/// supabase-swift retries every GET three times (1 + 2 + 4 s apart), whatever the error. With no network that is
/// seven seconds of spinner for an answer the phone already knows; on a stalled connection each attempt waits for
/// the full request timeout, so one screen could spin for about 107 seconds. This keeps the retries for short
/// glitches and drops them in those two cases.
///
/// Có nên thử lại một lượt đọc hỏng không (22/12). Thư viện thử lại mọi GET ba lần: mất mạng thì quay vòng 7 giây cho
/// điều máy đã biết, mạng treo thì ~107 giây. Ở đây: biết là mất mạng thì không thử lại (`table`); vừa hết giờ thì
/// các lượt thử lại bị trả lỗi ngay (`RetryShortCircuit`); mạng chớp nhoáng vẫn thử lại như cũ.
public final class ReadRetry: @unchecked Sendable {
  public static let shared = ReadRetry()
  /// Sau một lần hết giờ, chừng này giây không thử lại nữa (lượt gọi MỚI vẫn đi bình thường).
  public static let stallWindow: TimeInterval = 60

  private let lock = NSLock()
  private var online = true
  private var stalledAt: Date?

  public init() {}

  /// "Có mạng" của app (`AppServices.applyNetwork`), cùng một định nghĩa với dải báo và vòng đồng bộ.
  public func setOnline(_ value: Bool) {
    lock.withLock {
      online = value
      if value { stalledAt = nil }
    }
  }

  public func noteTimeout(now: Date = Date()) { lock.withLock { stalledAt = now } }
  public func noteSuccess() { lock.withLock { stalledAt = nil } }

  /// Lỗi trả ngay cho một lượt thử lại; `nil` = cứ thử.
  public func refusal(now: Date = Date()) -> URLError.Code? {
    lock.withLock {
      if !online { return .notConnectedToInternet }
      if let stalledAt, now.timeIntervalSince(stalledAt) < Self.stallWindow { return .timedOut }
      return nil
    }
  }

  public var allowed: Bool { refusal() == nil }
}

extension SupabaseClient {
  /// `from(_:)` with the app's retry policy. Every table read and write goes through here.
  ///
  /// Dùng thay `from(_:)` cho mọi bảng: mất mạng thì hỏng ngay để màn hiện "Thử lại", không quay vòng 7 giây.
  func table(_ name: String) -> PostgrestQueryBuilder {
    from(name).retry(enabled: ReadRetry.shared.allowed)
  }
}

/// Fails the library's own retries at once while the network is known to be down or stalled.
///
/// Chỉ nhận lượt THỬ LẠI (thư viện gắn `X-Retry-Count`) và chỉ khi `ReadRetry` từ chối; mọi yêu cầu khác đi thẳng.
/// Giữ đúng mã lỗi (hết giờ / mất mạng) để màn đọc ra đúng câu báo.
final class RetryShortCircuit: URLProtocol, @unchecked Sendable {
  static let header = "X-Retry-Count"

  override class func canInit(with request: URLRequest) -> Bool {
    request.value(forHTTPHeaderField: header) != nil && ReadRetry.shared.refusal() != nil
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    client?.urlProtocol(self, didFailWithError: URLError(ReadRetry.shared.refusal() ?? .timedOut))
  }

  override func stopLoading() {}
}

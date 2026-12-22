import ASCNDBackend
import Foundation
import Testing

/// Kết nối chết → "Offline" giả (audit 28/10): lỗi nào thì bỏ kết nối.
struct StallRecoveryTests {
  @Test func resetsOnBrokenConnectionErrorsOnly() {
    #expect(StallRecovery.shouldReset(URLError(.timedOut)))
    #expect(StallRecovery.shouldReset(URLError(.networkConnectionLost)))
    #expect(StallRecovery.shouldReset(NSError(domain: NSURLErrorDomain, code: URLError.Code.timedOut.rawValue)))
    // Huỷ (người dùng rời màn), không mạng, lỗi server: không phải kết nối hỏng.
    #expect(!StallRecovery.shouldReset(URLError(.cancelled)))
    #expect(!StallRecovery.shouldReset(URLError(.notConnectedToInternet)))
    #expect(!StallRecovery.shouldReset(URLError(.badServerResponse)))
    #expect(!StallRecovery.shouldReset(nil))
    struct Other: Error {}
    #expect(!StallRecovery.shouldReset(Other()))
  }

  @Test func sessionTimesOutWellBeforeSixtySeconds() {
    let s = StallRecovery.makeSession()
    #expect(s.configuration.timeoutIntervalForRequest == StallRecovery.requestTimeout)
    #expect(StallRecovery.requestTimeout < 60)
    #expect(s.delegate is StallRecovery)
  }
}

/// Lượt đọc hỏng: khi nào thư viện được thử lại (22/12).
struct ReadRetryTests {
  @Test func noRetriesWithoutNetworkAndTheyComeBackWithIt() {
    let r = ReadRetry()
    #expect(r.allowed)
    r.setOnline(false)
    #expect(r.refusal() == .notConnectedToInternet)
    r.setOnline(true)
    #expect(r.allowed)
  }

  @Test func aTimeoutStopsRetriesForAWhile() {
    let r = ReadRetry()
    let t = Date(timeIntervalSince1970: 1_000)
    r.noteTimeout(now: t)
    #expect(r.refusal(now: t.addingTimeInterval(5)) == .timedOut)
    #expect(r.refusal(now: t.addingTimeInterval(ReadRetry.stallWindow + 1)) == nil)
    r.noteTimeout(now: t)
    r.noteSuccess()
    #expect(r.refusal(now: t.addingTimeInterval(5)) == nil, "có lượt thành công: kết nối đã sống lại")
  }

  @Test func sessionCarriesTheShortCircuitFirst() {
    let first = StallRecovery.makeSession().configuration.protocolClasses?.first
    #expect(first.map { String(describing: $0) } == "RetryShortCircuit")
  }

  /// Không bảng nào được đi đường tắt `client.from(…)`: sẽ mất luật thử lại.
  @Test func everyTableGoesThroughTheRetryPolicy() throws {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Sources/ASCNDBackend")
    let files = try #require(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
    for f in files where f.pathExtension == "swift" && f.lastPathComponent != "ReadRetry.swift" {
      let text = try String(contentsOf: f, encoding: .utf8)
      #expect(text.range(of: #"\bclient\s*\.from\("#, options: .regularExpression) == nil, "\(f.lastPathComponent)")
    }
  }
}

/// Lượt gọi thật qua `session.data(for:)` — đúng kiểu supabase-swift gọi. Dùng chung `ReadRetry.shared` nên chạy tuần tự.
@Suite(.serialized) struct StallRecoverySessionTests {
  /// Máy chủ giả: `…/stall` hết giờ, `…/ok` trả 200.
  private final class Stub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "stub.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
      guard let url = request.url, let client else { return }
      if url.path == "/stall" {
        client.urlProtocol(self, didFailWithError: URLError(.timedOut))
      } else {
        client.urlProtocol(
          self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
          cacheStoragePolicy: .notAllowed)
        client.urlProtocolDidFinishLoading(self)
      }
    }
    override func stopLoading() {}
  }

  private func request(_ path: String, retry: Bool = false) -> URLRequest {
    var r = URLRequest(url: URL(string: "https://stub.invalid/\(path)")!)
    if retry { r.setValue("1", forHTTPHeaderField: "X-Retry-Count") }
    return r
  }

  /// Delegate chạy ở hàng đợi riêng: đợi nó ghi nhận, tối đa 2 giây.
  private func waits(_ want: URLError.Code?) async -> Bool {
    for _ in 0..<200 {
      if ReadRetry.shared.refusal() == want { return true }
      try? await Task.sleep(for: .milliseconds(10))
    }
    return false
  }

  @Test func asyncCallsReachTheDelegate() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Stub.self]
    let session = StallRecovery.makeSession(configuration: config)
    ReadRetry.shared.setOnline(true)

    await #expect(throws: URLError.self) { _ = try await session.data(for: self.request("stall")) }
    #expect(await waits(.timedOut), "hết giờ qua lượt gọi async phải tới được StallRecovery")

    // Lượt THỬ LẠI bị chặn ngay dù máy chủ đã sống; lượt MỚI thì đi bình thường và mở lại đường thử.
    await #expect(throws: URLError.self) { _ = try await session.data(for: self.request("ok", retry: true)) }
    _ = try await session.data(for: request("ok"))
    #expect(await waits(nil))
    _ = try await session.data(for: request("ok", retry: true))
  }
}

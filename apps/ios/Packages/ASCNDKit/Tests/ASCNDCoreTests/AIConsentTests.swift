import Foundation
import Testing
@testable import ASCNDCore

/// Chưa đồng ý thì không lời gọi AI nào rời máy (App Store 5.1.2(i), 27/12/2026).
struct AIConsentTests {
  final class Defaults: KeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]
    func string(forKey key: String) -> String? { lock.withLock { values[key] } }
    func set(_ value: String, forKey key: String) { lock.withLock { values[key] = value } }
    func remove(_ key: String) { lock.withLock { values[key] = nil } }
  }

  actor Server: EdgeCaller {
    private(set) var called: [EdgeFunction.Name] = []
    func record(_ fn: EdgeFunction.Name) { called.append(fn) }
    nonisolated func call(
      _ fn: EdgeFunction.Name, body: [String: JSONValue], operationID: UUID
    ) async throws(EdgeFunction.Failure) -> JSONValue? {
      await record(fn)
      return nil
    }
  }

  private let ai: Set<EdgeFunction.Name> = [
    .mealSuggest, .scanFood, .weeklyReview, .smartNudges, .coach, .coachMemory, .logParse, .bodyCheck,
  ]

  @Test func nothingReachesTheAIWithoutConsent() async {
    let server = Server()
    let caller = ConsentingEdgeCaller(base: server) { false }
    for fn in EdgeFunction.Name.allCases {
      do throws(EdgeFunction.Failure) {
        _ = try await caller.call(fn, body: [:], operationID: UUID())
        #expect(!ai.contains(fn))
      } catch {
        #expect(ai.contains(fn) && error == .consentNeeded)
      }
    }
    // Tra mã vạch, mua gói, xoá tài khoản không phải AI: vẫn chạy.
    #expect(await Set(server.called) == Set(EdgeFunction.Name.allCases).subtracting(ai))
  }

  /// Đổi ý có hiệu lực ngay ở lời gọi kế tiếp, không cần dựng lại màn.
  @Test func consentIsReadAtEveryCall() async throws {
    let server = Server()
    let store = AIConsentStore(store: Defaults(), userId: "a")
    let caller = ConsentingEdgeCaller(base: server) { store.isGranted }
    await #expect(throws: EdgeFunction.Failure.consentNeeded) {
      try await caller.call(.scanFood, body: [:], operationID: UUID())
    }
    store.grant()
    _ = try await caller.call(.scanFood, body: [:], operationID: UUID())
    store.revoke()
    await #expect(throws: EdgeFunction.Failure.consentNeeded) {
      try await caller.call(.scanFood, body: [:], operationID: UUID())
    }
    #expect(await server.called == [.scanFood])
  }

  @Test func eachAccountAnswersForItselfAndOldWordingDoesNotCount() {
    let defaults = Defaults()
    let a = AIConsentStore(store: defaults, userId: "a")
    a.grant()
    #expect(a.isGranted)
    #expect(!AIConsentStore(store: defaults, userId: "b").isGranted)
    defaults.set("0", forKey: "ascnd-ai-consent.a")
    #expect(!a.isGranted)
  }

  @Test func missingConsentIsNotAnOverloadAndWasNeverSent() {
    #expect(!EdgeFunction.Failure.consentNeeded.isBusy)
    #expect(!EdgeFunction.Failure.consentNeeded.mayHaveCompleted)
  }
}

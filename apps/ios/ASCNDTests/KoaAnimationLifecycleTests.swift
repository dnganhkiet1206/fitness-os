import ASCNDCore
import Foundation
import Testing

@testable import ASCND

/// KOA-T48: chạm dồn ra một câu, chờ cảnh Koa có hạn và dừng khi bị huỷ.
@MainActor
@Suite struct KoaAnimationLifecycleTests {
  /// Hai cú chạm cách nhau ~0 ms (dưới 110 ms của nhịp chớp mắt): chỉ cú sau được nói.
  @Test func rapidTapsYieldOneSpeech() async throws {
    let d = KoaDirectorDriver()
    d.lineOf = { _ in "Koa says hi" }
    d.tapped(.belly)
    d.tapped(.nose)
    // Máy CI chậm: chờ tới khi câu đầu ra (tối đa 3 s), rồi thêm một nhịp để câu thứ hai — nếu có — kịp ra.
    try await Self.waitUntil { d.tapTalks >= 1 }
    try await Task.sleep(for: .milliseconds(300))
    #expect(d.tapTalks == 1)
    #expect(d.speech != nil)
  }

  /// Hai cú chạm cách nhau quá nhịp: hai câu (không gộp nhầm chạm thật).
  @Test func spacedTapsEachSpeak() async throws {
    let d = KoaDirectorDriver()
    d.lineOf = { _ in "Koa says hi" }
    d.tapped(.belly)
    try await Self.waitUntil { d.tapTalks >= 1 }
    // Câu đầu phải ra hẳn rồi mới chạm lần hai; nếu không, cú sau huỷ cú trước và test đếm sai (CI chậm).
    try #require(d.tapTalks == 1)
    d.tapped(.nose)
    try await Self.waitUntil { d.tapTalks >= 2 }
    #expect(d.tapTalks == 2)
  }

  /// Chờ điều kiện đúng, tối đa `timeout` (CI chậm, KOA-T48 #986; 3 s vẫn hụt trên #1134/#1137 nên 10 s).
  private static func waitUntil(timeout: Duration = .seconds(10), _ done: () -> Bool) async throws {
    let end = ContinuousClock.now + timeout
    while !done(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
  }

  @Test func waitIdleReturnsWhenTheSceneEnds() async {
    var left = 3
    let idle = await KoaReactionGate.waitIdle(lead: .zero, poll: .milliseconds(5), timeout: .seconds(5)) {
      left -= 1
      return left > 0
    }
    #expect(idle)
  }

  /// Cảnh kẹt `playing`: không giữ hộp xin quyền mãi.
  @Test func waitIdleTimesOut() async {
    let start = ContinuousClock.now
    let idle = await KoaReactionGate.waitIdle(lead: .zero, poll: .milliseconds(10), timeout: .milliseconds(100)) { true }
    #expect(!idle)
    // Chỉ cần thấy hộp không bị giữ tới mức 60 s; máy CI chậm từng mất 2,7 s cho hạn 100 ms (#1137).
    #expect(ContinuousClock.now - start < .seconds(10))
  }

  @Test func waitIdleStopsWhenCancelled() async {
    let task = Task { @MainActor in
      await KoaReactionGate.waitIdle(lead: .zero, poll: .milliseconds(10), timeout: .seconds(60)) { true }
    }
    try? await Task.sleep(for: .milliseconds(50))
    task.cancel()
    let idle = await task.value
    #expect(!idle)
  }
}

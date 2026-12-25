@testable import ASCNDCore
import Testing

/// Koa tập trong phòng (Kiệt 24/12): nhiều động tác, đúng logic của từng bài.
struct KoaLiftTests {
  private static let frames = (0..<Int(KoaLift.turn * 4 * 30)).map { KoaLift.frame(at: Double($0) / 30) }

  @Test func everyMoveGetsItsTurn() {
    #expect(Set(Self.frames.map(\.move)) == Set(KoaLift.Move.allCases))
    #expect(KoaLift.frame(at: KoaLift.turn * 4 + 1).move == .squat)
  }

  /// Không khung nào nhảy: tay, thân, đòn tạ và độ hiện đổi từ từ.
  @Test func nothingJumps() {
    for (a, b) in zip(Self.frames, Self.frames.dropFirst()) {
      #expect(abs(a.drop - b.drop) < 1.2 && abs(a.load - b.load) < 0.2)
      if a.gesture == b.gesture { #expect(abs(a.amount - b.amount) < 0.12) } else { #expect(a.amount < 0.12 && b.amount < 0.12) }
      if a.move == b.move, a.load > 0, b.load > 0 { #expect(abs(a.barDrop - b.barDrop) < 1.2) }
    }
  }

  /// Đang cầm thì đòn tạ đi cùng thân; kéo từ sàn thì hiện và mất lúc nằm trên sàn, không lơ lửng.
  @Test func theBarNeverFloats() {
    for f in Self.frames where f.move.usesBarbell && !f.resting && f.load > 0 {
      if f.amount == 1 { #expect(abs(f.drop - f.barDrop) < 0.001) }
      if f.move == .deadlift, f.load < 1 || f.amount < 1 { #expect(f.barDrop == KoaLift.dip) }
    }
  }

  @Test func restsBetweenSetsWithEmptyHands() {
    let resting = Self.frames.filter(\.resting)
    #expect(!resting.isEmpty)
    for f in resting { #expect(f.load == 0 && f.drop == 0 && [nil, .hips].contains(f.gesture)) }
  }

  /// Nét mặt theo động tác: mỗi nét giữ đủ lâu để không nhấp nháy, và gồng đúng lúc nâng.
  @Test func theFaceFollowsTheEffort() {
    var held = 0
    for (a, b) in zip(Self.frames, Self.frames.dropFirst()) {
      held += 1
      guard a.expression != b.expression else { continue }
      #expect(held >= 18, "nét \(a.expression) chỉ giữ \(held) khung")
      held = 0
    }
    for f in Self.frames where f.expression == .oof { #expect(!f.resting && f.load == 1) }
    for f in Self.frames where f.resting { #expect([.pant, .warm, .content].contains(f.expression)) }
    for f in Self.frames where f.breath != nil { #expect(f.expression == .puff) }
  }

  /// Bụi và tiếng bánh tạ chỉ có ở bài kéo từ sàn, đúng lúc bánh chạm bục.
  @Test func soundsAndDustMatchTheMovement() {
    for f in Self.frames where f.landed != nil { #expect(f.move == .deadlift) }
    var heard: [KoaLift.Sound: Int] = [:]
    var t = 0.0
    while t < KoaLift.turn * 4 {
      let step = KoaLift.sounds(from: t, to: t + 1.0 / 30)
      for s in step { heard[s, default: 0] += 1 }
      if step.contains(.plates) { #expect(KoaLift.frame(at: t + 1.0 / 30).barDrop > KoaLift.dip * 0.98) }
      t += 1.0 / 30
    }
    #expect(heard == [.grip: 4, .down: 4, .breath: 8, .bar: KoaLift.reps, .dumbbell: 2 * KoaLift.reps, .plates: KoaLift.reps])
    #expect(KoaLift.sounds(from: 5, to: 5).isEmpty)
  }
}

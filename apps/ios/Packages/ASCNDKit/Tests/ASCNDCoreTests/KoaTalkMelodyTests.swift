import Testing

@testable import ASCNDCore

/// Koa's voice melody: shape, register and ending follow the line (21/12/2026).
struct KoaTalkMelodyTests {
  struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return state
    }
  }

  @Test func endingFromPunctuation() {
    #expect(KoaTalk.ending(of: "Hôm nay tập gì?") == .question)
    #expect(KoaTalk.ending(of: "Kỷ lục mới!  ") == .exclaim)
    #expect(KoaTalk.ending(of: "Ngủ ngon nhé 🌙") == .statement)
    #expect(KoaTalk.ending(of: "Thật hả? 😮") == .question)
    #expect(KoaTalk.ending(of: "") == .statement)
    #expect(KoaTalk.Beat(topic: .greet, variant: 0, line: "Chào bạn!").ending == .exclaim)
  }

  @Test func registerFollowsFace() {
    #expect(KoaTalk.register(.shortSleep) == .low)
    #expect(KoaTalk.register(.record) == .bright)
    #expect(KoaTalk.register(.restDay) == .warm)
  }

  @Test func melodyRules() {
    var rng = Seeded(state: 7)
    for register in [KoaTalk.Register.low, .warm, .bright] {
      let scale = Set(KoaTalk.scale(register))
      for ending in [KoaTalk.Ending.statement, .question, .exclaim] {
        for count in 0...6 {
          for _ in 0..<40 {
            let m = KoaTalk.melody(count: count, ending: ending, register: register, using: &rng)
            #expect(m.count == count)
            for (a, b) in zip(m, m.dropFirst()) { #expect(a != b) }
            for s in m.dropLast() { #expect(scale.contains(s)) }
            guard let last = m.last else { continue }
            switch ending {
            case .question: #expect(last == .rise)
            case .exclaim where count > 1: #expect(last == KoaTalk.scale(register).last || last == KoaTalk.scale(register).dropLast().last)
            case .statement where count >= 3: #expect(register == .low ? scale.contains(last) && last.rawValue.contains("low") : last == .fall)
            default: #expect(scale.contains(last))
            }
          }
        }
      }
    }
  }

  @Test func everySyllableHasAFileName() {
    #expect(Set(KoaTalk.Syllable.allCases.map(\.rawValue)).count == KoaTalk.Syllable.allCases.count)
    #expect(KoaTalk.Syllable.allCases.allSatisfy { $0.rawValue.hasPrefix("koa-talk-") })
  }
}

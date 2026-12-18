@testable import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Hạ tầng thí nghiệm A/B (29/11): gán nhóm tất định, cân bằng, độc lập; nhãn luôn lọt bộ lọc đo lường.
struct ExperimentsTests {
  static let coin = Experiments.Experiment(name: "missed_bonus", variants: ["control", "bonus"], active: true)
  static let dice = Experiments.Experiment(name: "fresh_start", variants: ["control", "monday", "month"], active: true)
  static let off = Experiments.Experiment(name: "koa_trip", variants: ["control", "trip"], active: false)

  static func ids(_ n: Int, seed: UInt64) -> [String] {
    var r = SplitMix64(seed: seed)
    return (0..<n).map { _ in
      let hex = (0..<4).map { _ in String(format: "%08x", UInt32(truncatingIfNeeded: r.next())) }.joined()
      return Array(hex).chunkedUUID()
    }
  }

  @Test func noExperimentIsRunningByDefault() {
    // `missed_bonus` khai báo nhưng TẮT (29/11): không nhãn, không ai được thưởng.
    #expect(Experiments.all.allSatisfy { !$0.active })
    #expect(Experiments.all.map(\.name) == ["missed_bonus"])
    for id in Self.ids(500, seed: 9) {
      #expect(Experiments.label(userId: id) == nil)
      #expect(Experiments.comebackBonusFrom(userId: id) == nil)
    }
  }

  /// Kiệt 18/12: thưởng quay lại bật cho mọi người khi thí nghiệm không chạy; chạy A/B thì theo nhóm.
  @Test func comebackBonusIsOnForEveryoneUnlessTheExperimentRuns() {
    for id in Self.ids(200, seed: 11) {
      #expect(KoaGains.comebackBonusFrom(userId: id) == KoaGains.comebackBonusLaunch)
    }
    #expect(KoaGains.comebackBonusFrom(userId: nil) == KoaGains.comebackBonusLaunch)
    let start = LocalDate("2027-01-04")!
    let on = Experiments.Experiment(name: "missed_bonus", variants: ["control", "bonus"], active: true, startedOn: start)
    for id in Self.ids(200, seed: 12) {
      #expect(KoaGains.comebackBonusFrom(userId: id, experiment: on) == Experiments.comebackBonusFrom(userId: id, experiment: on))
    }
  }

  @Test func missedBonusOnlyForTheBonusGroupOnceStarted() {
    let start = LocalDate("2027-01-04")!
    let on = Experiments.Experiment(name: "missed_bonus", variants: ["control", "bonus"], active: true, startedOn: start)
    let noDate = Experiments.Experiment(name: "missed_bonus", variants: ["control", "bonus"], active: true)
    var bonus = 0
    for id in Self.ids(2000, seed: 10) {
      let from = Experiments.comebackBonusFrom(userId: id, experiment: on)
      #expect(from == nil || from == start)
      #expect((from != nil) == (Experiments.variant(on, userId: id) == "bonus"))
      #expect(Experiments.comebackBonusFrom(userId: id, experiment: noDate) == nil, "chưa có ngày bắt đầu thì không bật")
      if from != nil { bonus += 1 }
    }
    #expect(abs(Double(bonus) / 2000 - 0.5) < 0.05)
  }

  @Test func fnvMatchesTheReferenceVectors() {
    // Vector chuẩn FNV-1a 64: chuỗi rỗng và "a".
    #expect(Experiments.fnv1a64("") == 0xcbf2_9ce4_8422_2325)
    #expect(Experiments.fnv1a64("a") == 0xaf63_dc4c_8601_ec8c)
  }

  @Test func assignmentIsStableAndCaseInsensitive() {
    for id in Self.ids(200, seed: 1) {
      let v = Experiments.variant(Self.coin, userId: id)
      #expect(Experiments.variant(Self.coin, userId: id) == v)
      #expect(Experiments.variant(Self.coin, userId: id.uppercased()) == v)
    }
  }

  @Test func inactiveOrSignedOutIsAlwaysControl() {
    for id in Self.ids(200, seed: 2) { #expect(Experiments.variant(Self.off, userId: id) == "control") }
    #expect(Experiments.variant(Self.coin, userId: nil) == "control")
    #expect(Experiments.variant(Self.coin, userId: "") == "control")
    #expect(Experiments.label(userId: nil, in: [Self.coin]) == nil)
    #expect(Experiments.label(userId: "u", in: [Self.off]) == nil)
  }

  @Test func groupsAreBalancedAndIndependent() {
    let ids = Self.ids(20_000, seed: 3)
    var coin: [String: Int] = [:], dice: [String: Int] = [:], both: [String: Int] = [:]
    for id in ids {
      let a = Experiments.variant(Self.coin, userId: id), b = Experiments.variant(Self.dice, userId: id)
      coin[a, default: 0] += 1
      dice[b, default: 0] += 1
      both["\(a)/\(b)", default: 0] += 1
    }
    // Cân bằng: mỗi nhóm trong ±3 % của phần đều nhau.
    for (_, n) in coin { #expect(abs(Double(n) / 20_000 - 0.5) < 0.03, "\(coin)") }
    for (_, n) in dice { #expect(abs(Double(n) / 20_000 - 1.0 / 3) < 0.03, "\(dice)") }
    // Độc lập: mỗi ô của bảng chéo 2 × 3 gần 1/6.
    #expect(both.count == 6)
    for (_, n) in both { #expect(abs(Double(n) / 20_000 - 1.0 / 6) < 0.03, "\(both)") }
  }

  @Test func labelIsAValidTelemetryTokenWithoutTheAccountId() {
    for id in Self.ids(500, seed: 4) {
      let label = Experiments.label(userId: id, in: [Self.coin, Self.off, Self.dice])!
      #expect(label.hasPrefix("missed_bonus:") && label.contains("+fresh_start:") && !label.contains("koa_trip"))
      #expect(!label.contains(id) && label.count <= Experiments.maxLabelLength)
      #expect(TelemetryScrubber.scrubbedProperties(["exp": label]) == ["exp": label], "nhãn bị lọc: \(label)")
    }
  }

  @Test func longLabelsStopAtAnExperimentBoundary() {
    let many = (0..<10).map { Experiments.Experiment(name: "experiment_\($0)", variants: ["control", "treatment"], active: true) }
    let label = Experiments.label(userId: "8f14e45f-ceea-467a-9f2b-3c2a1d5e9b10", in: many)!
    #expect(label.count <= Experiments.maxLabelLength)
    #expect(label.split(separator: "+").allSatisfy { $0.hasPrefix("experiment_") && $0.contains(":") })
    #expect(TelemetryScrubber.isToken(label))
  }
}

extension Array where Element == Character {
  /// 32 ký tự hex → dạng UUID 8-4-4-4-12.
  fileprivate func chunkedUUID() -> String {
    let s = String(self)
    let i = { (o: Int) in s.index(s.startIndex, offsetBy: o) }
    return "\(s[i(0)..<i(8)])-\(s[i(8)..<i(12)])-\(s[i(12)..<i(16)])-\(s[i(16)..<i(20)])-\(s[i(20)..<i(32)])"
  }
}

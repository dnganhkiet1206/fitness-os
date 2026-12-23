@testable import ASCNDCore
import Foundation
import Testing

/// Sức mạnh phòng gym cạnh ảnh tiến trình (Kiệt 23/12).
struct GymStrengthTests {
  private static let today = LocalDate("2026-12-23")!

  private static func p(
    _ name: String, _ daysAgo: Int, _ e1rm: Double?, kind: ExerciseKind = .compound, body: Double? = 80
  ) -> ExercisePerformance {
    let date = today.adding(days: -daysAgo)
    return ExercisePerformance(
      exerciseKey: name.lowercased(), exerciseName: name, sessionId: "\(name)\(daysAgo)", at: EpochMillis(Int64(1000 - daysAgo)),
      date: date, kind: kind, setCount: 3, totalReps: 15, totalVolumeKg: 0, bestWeightKg: e1rm, bestReps: 5,
      bestE1rmKg: e1rm, bestDurationSec: nil, records: [], bodyweightKg: body)
  }

  @Test func onlyBarbellVersionsAreMainLifts() {
    #expect(GymStrength.main("Squat") == .squat)
    #expect(GymStrength.main("Barbell Back Squat") == .squat)
    #expect(GymStrength.main("Bench Press") == .bench)
    #expect(GymStrength.main("Conventional Deadlift") == .deadlift)
    #expect(GymStrength.main("Standing Military Press") == .press)
    for other in [
      "Goblet Squat", "Hack Squat", "Bulgarian Split Squat", "Dumbbell Bench Press", "Incline Bench Press", "Leg Press",
      "Romanian Deadlift", "Machine Shoulder Press", "Barbell Row", "Overhead Triceps Extension",
    ] { #expect(GymStrength.main(other) == nil, "\(other)") }
  }

  @Test func bestOfTheLastMonthAgainstTheFirstSession() throws {
    let l = try #require(GymStrength.lifts([Self.p("Squat", 80, 100), Self.p("Squat", 20, 120), Self.p("Squat", 3, 115)], on: Self.today).first)
    #expect(l.best == 120)
    #expect(l.first == 100)
    #expect(l.change == 20)
    #expect(l.perBodyweight == 1.5)
    #expect(GymStrength.change([l]) == 20)
  }

  /// Mới tập một tuần thì chưa nói tăng hay giảm; nghỉ hơn một tháng thì không còn là sức mạnh hiện tại.
  @Test func noChangeFromSessionsCloseTogetherAndNoStaleLifts() {
    let l = GymStrength.lifts([Self.p("Squat", 9, 100), Self.p("Squat", 2, 110), Self.p("Bench Press", 45, 90)], on: Self.today)
    #expect(l.map(\.name) == ["Squat"])
    #expect(l[0].change == nil)
    #expect(GymStrength.change(l) == nil)
  }

  @Test func mainLiftsLeadThenTheMostTrained() {
    let l = GymStrength.lifts(
      [
        Self.p("Barbell Row", 1, 80), Self.p("Barbell Row", 5, 80), Self.p("Barbell Row", 9, 80), Self.p("Leg Press", 2, 200),
        Self.p("Deadlift", 3, 150), Self.p("Squat", 4, 130), Self.p("Push-up", 1, 100, kind: .bodyweight), Self.p("Curl", 1, nil),
      ], on: Self.today)
    #expect(l.map(\.name) == ["Squat", "Deadlift", "Barbell Row", "Leg Press"])
    #expect(l[2].perBodyweight == nil)
    #expect(GymStrength.lifts([Self.p("Squat", 1, 100, body: nil)], on: Self.today)[0].perBodyweight == nil)
  }

  /// Bảng trong phòng Koa và câu khen: bài tiến bộ nhất, và chỉ khi tiến bộ thật.
  @Test func theRoomShowsTheLiftThatGrewMost() {
    let l = GymStrength.lifts(
      [Self.p("Squat", 60, 100), Self.p("Squat", 1, 103), Self.p("Bench Press", 60, 60), Self.p("Bench Press", 1, 72.4)], on: Self.today)
    #expect(GymStrength.grown(l)?.name == "Bench Press")
    #expect(GymStrength.grown([l[0]]) == nil)
    let board = RoomBoard.strength(l, unit: .kg)
    #expect(board?.word == "BENCH · KG" && board?.value == "~72")
    #expect(RoomBoard.strength(GymStrength.lifts([Self.p("Leg Press", 1, 200)], on: Self.today), unit: .kg) == nil)
  }

  /// Mỗi ảnh lấy đúng sức mạnh của lúc chụp, không lấy buổi tập sau đó.
  @Test func pairsUseTheStrengthOfEachPhoto() {
    let all = [
      Self.p("Squat", 80, 100), Self.p("Squat", 2, 125), Self.p("Bench Press", 2, 90), Self.p("Barbell Row", 85, 60),
      Self.p("Barbell Row", 3, 70),
    ]
    let pairs = GymStrength.pairs(all, before: Self.today.adding(days: -75), after: Self.today)
    #expect(pairs.map(\.name) == ["Squat", "Barbell Row", "Bench Press"])
    #expect(pairs[0].before == 100 && pairs[0].after == 125)
    #expect(pairs[2].before == nil && pairs[2].after == 90)
    #expect(GymStrength.pairs(all, before: Self.today.adding(days: -75), after: Self.today, limit: 1).count == 1)
  }
}

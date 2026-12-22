import Testing

@testable import ASCNDCore

@Suite struct ExerciseGuessTests {
  private func g(_ name: String) -> ExerciseGuess.Result { ExerciseGuess.guess(name) }

  @Test func inclineDumbbellPress() {
    #expect(g("Incline Dumbbell Press") == .init(group: .chest, kind: .compound, equipment: .dumbbell))
  }

  @Test func commonLifts() {
    #expect(g("Barbell Back Squat") == .init(group: .quads, kind: .compound, equipment: .barbell))
    #expect(g("Romanian Deadlift") == .init(group: .hamstrings, kind: .compound, equipment: .barbell))
    #expect(g("Overhead Press").group == .shoulders)
    #expect(g("Lat Pulldown") == .init(group: .back, kind: .compound, equipment: .cable))
    #expect(g("Seated Leg Press") == .init(group: .quads, kind: .compound, equipment: .machine))
    #expect(g("Leg Curl") == .init(group: .hamstrings, kind: .isolation, equipment: .machine))
    #expect(g("Hip Thrust").group == .glutes)
  }

  @Test func isolationAndBodyweight() {
    #expect(g("DB Lateral Raise") == .init(group: .shoulders, kind: .isolation, equipment: .dumbbell))
    #expect(g("Hammer Curl").group == .biceps)
    #expect(g("Hammer Curl").kind == .isolation)
    #expect(g("Triceps Pushdown") == .init(group: .triceps, kind: .isolation, equipment: .cable))
    #expect(g("Pull-up") == .init(group: .back, kind: .bodyweight, equipment: .bodyweight))
    #expect(g("Push-ups") .group == .chest)
    #expect(g("Plank") == .init(group: .abs, kind: .timed, equipment: .bodyweight))
  }

  @Test func calfWorkIsNotFiledElsewhere() {
    #expect(g("Standing Calf Raise") == .init(group: .calves, kind: .isolation, equipment: nil))
    #expect(g("Calf Press on Leg Press").group == .calves)
    #expect(g("Nhón bắp chân").group == .calves)
    for p in ExerciseCatalog.PickGroup.allCases where p != .fullBody {
      #expect(MuscleGroup.canonical(p.stored) != nil)
    }
  }

  @Test func cardioHasNoKind() {
    #expect(g("Treadmill Running") == .init(group: .cardio, kind: nil, equipment: nil))
  }

  @Test func vietnameseNamesKeepDiacritics() {
    #expect(g("Đẩy ngực tạ đơn") == .init(group: .chest, kind: nil, equipment: .dumbbell))
    #expect(g("Gánh đùi tạ đòn").equipment == .barbell)
    #expect(g("Gánh đùi tạ đòn").group == .quads)
    #expect(g("Hít xà") == .init(group: .back, kind: .bodyweight, equipment: .bodyweight))
  }

  @Test func wholeWordsOnly() {
    // "db" chỉ khi đứng riêng; "ab" không khớp "Abduction"? — abduction là bài mông.
    #expect(g("Hip Abduction Machine") == .init(group: .glutes, kind: .isolation, equipment: .machine))
    #expect(g("").isEmpty)
    #expect(g("Xyz").isEmpty)
  }
}

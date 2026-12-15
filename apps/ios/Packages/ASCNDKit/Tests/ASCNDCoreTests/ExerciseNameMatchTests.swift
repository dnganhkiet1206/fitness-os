@testable import ASCNDCore
import Testing

/// Nhận diện tên bài khi thêm (Kiệt 15/12): đúng ký tự tự nhận, sai ký tự hỏi.
struct ExerciseNameMatchTests {
  let pool: [ExerciseNameMatch.Candidate] = [
    .init(name: "Cable Lateral Raise", source: .workout("x:a")),
    .init(name: "Upright Row", exerciseId: "ex-row", source: .library),
    .init(name: "Back Squat", exerciseId: "ex-squat", source: .library),
    .init(name: "Bench Press", exerciseId: "ex-bench", source: .library),
    .init(name: "Bench Press", source: .workout("ex-bench")),
    .init(name: "Zottman Curl", source: .history),
  ]

  @Test func sameNameIgnoringCaseSpacingPunctuationAndPluralIsExact() {
    for typed in ["cable lateral raise", "  Cable  Lateral Raises ", "Cable-Lateral Raise"] {
      #expect(ExerciseNameMatch.resolve(typed, in: pool) == .exact(pool[0]), "\(typed)")
    }
    #expect(ExerciseNameMatch.resolve("upright rows", in: pool) == .exact(pool[1]))
  }

  @Test func workoutBeatsLibraryOnAnExactTie() {
    #expect(ExerciseNameMatch.resolve("bench press", in: pool) == .exact(pool[4]))
  }

  @Test func oneOrTwoLettersOffIsAskedNotTaken() {
    #expect(ExerciseNameMatch.resolve("Cable Lateral Rasie", in: pool) == .typo(pool[0]))
    #expect(ExerciseNameMatch.resolve("uprigt row", in: pool) == .typo(pool[1]))
    #expect(ExerciseNameMatch.resolve("Zotman Curl", in: pool) == .typo(pool[5]))
    // Hack Squat là bài khác nhưng chỉ cách một chữ: hỏi, không tự đổi.
    #expect(ExerciseNameMatch.resolve("Hack Squat", in: pool) == .typo(pool[2]))
  }

  @Test func farOrShortNamesAreNew() {
    #expect(ExerciseNameMatch.resolve("Face Pull", in: pool) == .none)
    #expect(ExerciseNameMatch.resolve("", in: pool) == .none)
    let short: [ExerciseNameMatch.Candidate] = [.init(name: "Dip", source: .library)]
    #expect(ExerciseNameMatch.resolve("Dop", in: short) == .none, "tên ngắn: không đoán")
    #expect(ExerciseNameMatch.allowedTypos("curl") == 0)
    #expect(ExerciseNameMatch.allowedTypos("leg curl") == 1)
    #expect(ExerciseNameMatch.allowedTypos("bench press") == 2)
  }

  @Test func telexKeyboardIsASuggestion() {
    let lib: [ExerciseNameMatch.Candidate] = [.init(name: "Curl", source: .library)]
    #expect(ExerciseNameMatch.resolve("củl", in: lib) == .typo(lib[0]))
  }

  @Test func oldDraftsWithoutNewFieldsStillDecode() throws {
    let e = try #require(AdHocExercise(json: .object(["id": .string("a"), "name": .string("Curl"), "sets": .number(2)])))
    #expect(e == AdHocExercise(id: "a", name: "Curl", sets: 2))
    let full = try #require(AdHocExercise(json: .object([
      "id": .string("b"), "name": .string("Bench"), "sets": .number(1), "exerciseId": .string("ex"),
      "targetRpe": .number(9), "rest": .number(120), "joins": .string("ex"),
    ])))
    #expect(full == AdHocExercise(id: "b", name: "Bench", sets: 1, exerciseId: "ex", targetRpe: 9, rest: 120, joins: "ex"))
  }
}

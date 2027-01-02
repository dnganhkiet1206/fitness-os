import Foundation
import Testing

@testable import ASCNDCore

struct BarLoadTests {
  @Test func platesPerSide() {
    #expect(BarLoad.perSide(60, unit: .kg) == [20])
    #expect(BarLoad.perSide(102.5, unit: .kg) == [20, 20, 1.25])
    #expect(BarLoad.perSide(20, unit: .kg) == [])
    #expect(BarLoad.perSide(135, unit: .lbs) == [45])
    #expect(BarLoad.perSide(15, unit: .kg) == nil)
    #expect(BarLoad.perSide(61, unit: .kg) == nil)
    #expect(BarLoad.perSide(.infinity, unit: .kg) == nil)
  }

  @Test func changesTouchTheFewestPlates() throws {
    let up = try #require(BarLoad.change(from: [20], to: 80, unit: .kg))
    #expect(up.keep == [20] && up.remove.isEmpty && up.add == [10])
    let down = try #require(BarLoad.change(from: [20, 10], to: 60, unit: .kg))
    #expect(down.remove == [10] && down.add.isEmpty)
    // 20 + 10 → 70 kg: tháo bánh 10, lắp bánh 5.
    let swap = try #require(BarLoad.change(from: [20, 10], to: 70, unit: .kg))
    #expect(swap.keep == [20] && swap.remove == [10] && swap.add == [5])
    #expect(try #require(BarLoad.change(from: [20], to: 60, unit: .kg)).isEmpty)
    // Hai người cách xa nhau: tháo từ ngoài vào.
    #expect(try #require(BarLoad.change(from: [20, 20, 5], to: 20, unit: .kg)).remove == [5, 20, 20])
  }

  @Test func everyChangeEndsOnTheAskedWeight() {
    for unit in WeightUnit.allCases {
      let step = (BarLoad.plates(unit).last ?? 1) * 2
      let totals = (0...60).map { BarLoad.bar(unit) + Double($0) * step }
      for a in totals {
        guard let now = BarLoad.perSide(a, unit: unit) else { Issue.record("\(a)"); continue }
        for b in totals {
          guard let c = BarLoad.change(from: now, to: b, unit: unit) else { Issue.record("\(a) → \(b)"); continue }
          #expect(abs(BarLoad.bar(unit) + 2 * c.after.reduce(0, +) - b) < 0.01)
          #expect(c.keep + c.remove.reversed() == now)
          #expect(c.after == c.after.sorted(by: >))
        }
      }
    }
  }
}

struct DuoWorkoutTests {
  private let rows = ["b1", "b2", "s1"].map {
    PlannedSet(
      key: $0, exerciseId: $0.hasPrefix("b") ? "bench" : "squat", exerciseName: $0, ordinal: 1, of: 2, weightKg: 60, reps: 8,
      plannedRest: 90)
  }
  private func done(_ keys: String...) -> DayProgress {
    var p = DayProgress()
    for k in keys { p.done[k] = true }
    return p
  }

  @Test func theTurnAlternates() {
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: done())
    #expect(duo.isOn("w") && !duo.isOn("khác"))
    #expect(duo.owed(rows, done()) == nil)
    #expect(duo.owed(rows, done("b1"))?.key == "b1")
    duo.finish("bench", .init(kg: 80, reps: "6"), memory: "bench")
    #expect(duo.owed(rows, done("b1")) == nil)
    #expect(duo.owed(rows, done("b1", "b2"))?.key == "b2")
    duo.skip("bench")
    #expect(duo.owed(rows, done("b1", "b2")) == nil)
    #expect(duo.owed(rows, done("b1", "b2", "s1"))?.key == "s1")
    #expect(duo.doneSets == 1)
  }

  @Test func anUndoneSetGivesTheTurnBack() {
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: done())
    duo.finish("bench", .init(kg: 80, reps: "6"), memory: "bench")
    // chủ máy bỏ tích b1 rồi tích lại: bạn tập đã làm lượt ấy, không nợ thêm
    #expect(duo.owed(rows, done()) == nil)
    #expect(duo.owed(rows, done("b1")) == nil)
    duo.undo()
    #expect(duo.owed(rows, done("b1"))?.key == "b1")
    duo.skip("bench")
    #expect(!duo.canUndo)
  }

  @Test func startingMidWorkoutOwesNothing() {
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: done("b1"))
    #expect(duo.owed(rows, done("b1")) == nil)
    #expect(duo.owed(rows, done("b1", "b2"))?.key == "b2")
    #expect(duo.doneSets == 0)
  }

  @Test func thePartnerWeightIsRemembered() throws {
    var duo = DuoWorkout()
    duo.name = "Minh"
    duo.start("w", rows: rows, progress: done())
    let mine = DuoWorkout.Load(kg: 60, reps: "8")
    #expect(duo.load(for: "bench", mine: mine) == mine)
    duo.finish("bench", .init(kg: 80, reps: "6"), memory: "bench")
    duo.stop()
    #expect(!duo.isOn("w") && duo.last("bench") == nil)
    let saved = try JSONDecoder().decode(DuoWorkout.self, from: JSONEncoder().encode(duo))
    #expect(saved == duo && saved.load(for: "bench", mine: mine).kg == 80)
  }

  @Test func aSkippedTurnLeavesMyPlatesOnTheBar() {
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: done())
    duo.finish("bench", .init(kg: 80, reps: "6"), memory: "bench")
    #expect(duo.last("bench")?.kg == 80)
    duo.skip("bench")
    #expect(duo.last("bench") == nil)
  }

  @Test func warmupAndAddedExercisesHaveTheirOwnMemory() {
    let row = rows[0]
    #expect(DuoWorkout.memoryKey(row, warmup: false) == "bench")
    #expect(DuoWorkout.memoryKey(row, warmup: true) != DuoWorkout.memoryKey(row, warmup: false))
    let named = PlannedSet(
      key: "x1-0", exerciseId: nil, exerciseName: "Zercher  Squat", ordinal: 1, of: 1, weightKg: 60, reps: 8, plannedRest: 90)
    #expect(DuoWorkout.memoryKey(named, warmup: false) == "n:zercher squat")
  }

  @Test func anotherPartnerDoesNotGetTheOldWeights() {
    let mine = DuoWorkout.Load(kg: 60, reps: "8")
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: done())
    duo.finish("bench", .init(kg: 80, reps: "6"), memory: "bench")
    duo.rename(" Minh ")
    #expect(duo.name == "Minh" && duo.load(for: "bench", mine: mine).kg == 80)
    duo.rename("Minh Anh")  // sửa tên giữa buổi
    #expect(duo.load(for: "bench", mine: mine).kg == 80)
    duo.start("w2", rows: rows, progress: done())
    duo.rename("Lan")
    #expect(duo.load(for: "bench", mine: mine) == mine)
    duo.rename("minh anh")
    #expect(duo.load(for: "bench", mine: mine).kg == 80)
  }

  @Test func savedStateFromTheFirstVersionStillOpens() throws {
    let old = #"{"name":"Minh","turns":[],"loads":{"bench":{"kg":80,"reps":"6"}}}"#
    #expect(try JSONDecoder().decode(DuoWorkout.self, from: Data(old.utf8)).name == "Minh")
  }

  @Test func sharedEquipmentTakesTurnsAndTheChoiceIsKept() throws {
    var duo = DuoWorkout()
    for shared: Equipment? in [.barbell, .ezBar, .machine, .cable, nil] { #expect(!duo.isTogether(rows[0], equipment: shared)) }
    for own in [Equipment.dumbbell, .bodyweight, .band, .kettlebell] { #expect(duo.isTogether(rows[0], equipment: own)) }
    duo.setTogether(true, rows[0])
    #expect(duo.isTogether(rows[1], equipment: .barbell))  // cùng bài
    #expect(!duo.isTogether(rows[2], equipment: .barbell))
    let saved = try JSONDecoder().decode(DuoWorkout.self, from: JSONEncoder().encode(duo))
    #expect(saved.isTogether(rows[0], equipment: .barbell))
  }

  @Test func bothFinishingAtOnceOwesNobody() {
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: done())
    duo.finish("bench", .init(kg: 20, reps: "10"), memory: "bench")
    #expect(duo.owed(rows, done("b1")) == nil && duo.doneSets == 1)
  }

  @Test func ownPlacesForTheWholeWorkout() {
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: done())
    duo.setAllTogether(true)
    #expect(duo.isTogether(rows[0], equipment: .barbell) && duo.isTogether(rows[2], equipment: .machine))
    duo.setTogether(false, rows[0])
    #expect(!duo.isTogether(rows[0], equipment: .barbell) && !duo.isTogether(rows[2], equipment: .machine))
    duo.setAllTogether(true)
    duo.start("w2", rows: rows, progress: done())
    #expect(!duo.isTogether(rows[2], equipment: .machine))
  }

  @Test func aSupersetRoundIsNotSplitBetweenTwoPeople() {
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: done())
    var p = done("b1")
    p.supersets = [["bench", "squat"]]
    #expect(duo.owed(rows, p) == nil)  // còn squat của cùng vòng
    p.done["s1"] = true
    #expect(duo.owed(rows, p)?.key == "b1")
    duo.finish("bench", .init(kg: 80, reps: "6"), memory: "bench")
    #expect(duo.owed(rows, p)?.key == "s1")
    duo.finish("squat", .init(kg: 90, reps: "6"), memory: "squat")
    #expect(duo.owed(rows, p) == nil)
  }
}

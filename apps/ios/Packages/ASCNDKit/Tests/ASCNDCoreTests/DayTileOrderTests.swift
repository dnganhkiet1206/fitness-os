import XCTest

@testable import ASCNDCore

/// Personal order of the "Your day" tiles (Kiệt 30/11/2026): wake time, workout time, real clock.
final class DayTileOrderTests: XCTestCase {
  private let allTodo: [DayCheckIn.Item: DayCheckIn.State] = [.sleep: .todo, .meal: .todo, .water: .todo, .workout: .todo]

  private func order(
    _ now: Double, wake: Double = 7, workout: Double? = 16,
    states: [DayCheckIn.Item: DayCheckIn.State]? = nil,
    waterMl: Double = 0, waterTarget: Double = 2000, kcal: Double = 0, kcalTarget: Double = 2000
  ) -> [DayCheckIn.Item] {
    DayTileOrder.order(.init(
      now: now, wake: wake, workout: workout, states: states ?? allTodo,
      waterMl: waterMl, waterTargetMl: waterTarget, kcal: kcal, kcalTarget: kcalTarget))
  }

  // Ví dụ 1 của Kiệt: giờ dậy → +30 phút: ngủ, ăn, nước, tập.
  func testJustWokeSleepFirst() {
    XCTAssertEqual(order(7.0), [.sleep, .meal, .water, .workout])
    XCTAssertEqual(order(7.4), [.sleep, .meal, .water, .workout])
    XCTAssertEqual(order(6.6, wake: 6.5), [.sleep, .meal, .water, .workout], "giờ dậy riêng của người dùng")
  }

  // Ví dụ 2: sau 30 phút đó: ăn, nước, ngủ, tập.
  func testAfterMorningMealFirst() {
    XCTAssertEqual(order(7.5), [.meal, .water, .sleep, .workout])
    XCTAssertEqual(order(11), [.meal, .water, .sleep, .workout])
  }

  // Ví dụ 3: tới giờ tập (16h) mà chưa ăn: ăn, nước trước, rồi mới tập.
  func testWorkoutTimeStillEatAndDrinkFirst() {
    XCTAssertEqual(order(16), [.meal, .water, .workout, .sleep])
    XCTAssertEqual(order(15.2), [.meal, .water, .workout, .sleep], "1 giờ trước giờ tập đã vào khung tập")
    XCTAssertEqual(order(14.5), [.meal, .water, .sleep, .workout], "sớm hơn: chưa vào khung tập")
  }

  func testWorkoutTimeAfterEatingAndDrinkingWorkoutFirst() {
    let s: [DayCheckIn.Item: DayCheckIn.State] = [.sleep: .done, .meal: .done, .water: .done, .workout: .todo]
    XCTAssertEqual(order(16, states: s, waterMl: 1600, kcal: 1300), [.workout, .meal, .water, .sleep])
  }

  func testUnknownWorkoutHourUsesDefault() {
    XCTAssertEqual(DayTileOrder.phase(.init(now: 17.5, workout: nil, states: allTodo)), .workout)
    XCTAssertEqual(DayTileOrder.phase(.init(now: 15, workout: nil, states: allTodo)), .day)
  }

  func testRestDayNoWorkoutWindowAndRestLast() {
    var s = allTodo
    s[.workout] = .rest
    XCTAssertEqual(order(16, states: s), [.meal, .water, .sleep, .workout])
    s[.meal] = .done
    XCTAssertEqual(order(16, states: s, kcal: 1500), [.water, .sleep, .meal, .workout], "ngày nghỉ luôn cuối, sau việc đã xong")
  }

  // Ví dụ 4: đã xong nhìn chung xuống sau.
  func testDoneSinks() {
    var s = allTodo
    s[.sleep] = .done
    XCTAssertEqual(order(7.2, states: s), [.meal, .water, .workout, .sleep])
  }

  // …nhưng nước thiếu nhiều so với mục tiêu thì chưa "xong".
  func testWaterBehindPaceStaysOpen() {
    var s = allTodo
    s[.water] = .done
    s[.meal] = .done
    // 15h (8 h sau khi dậy): nhịp ≈ 2000 × 8/14 ≈ 1143 ml. 250 ml là thiếu nhiều.
    XCTAssertEqual(order(15, states: s, waterMl: 250, kcal: 1300).first, .water)
    // 1000 ml ≥ 70 % nhịp → đã ổn, xuống sau.
    XCTAssertEqual(order(13, states: s, waterMl: 1000, kcal: 1300), [.sleep, .workout, .meal, .water])
    // Sáng sớm một ly là đủ nhịp.
    XCTAssertTrue(DayTileOrder.settled(.water, .init(now: 8, states: s, waterMl: 250, waterTargetMl: 2000)))
  }

  func testMealBehindPaceComesBack() {
    var s = allTodo
    s[.meal] = .done
    // Ăn sáng 400 kcal: 9h đủ nhịp (≥ 0,7 × 25 % × 2000 = 350), 13h thì tới bữa trưa.
    XCTAssertFalse(order(9, states: s, kcal: 400).first == .meal)
    XCTAssertEqual(order(13, states: s, kcal: 400).first, .meal)
    // Không có mục tiêu kcal: có ghi là xong.
    XCTAssertTrue(DayTileOrder.settled(.meal, .init(now: 13, states: s, kcal: 400, kcalTarget: 0)))
  }

  func testLateNightAfterBedtimeIsDayOrder() {
    // 2:00 sáng, dậy 7:00: không phải "vừa dậy", không phải khung tập; đã là giờ ngủ nên thẻ ngủ cuối.
    XCTAssertEqual(order(2), [.meal, .water, .workout, .sleep])
    XCTAssertEqual(DayTileOrder.waterPaceMl(.init(now: 2, states: allTodo, waterTargetMl: 2000)), 2000)
  }

  // Kiệt 03/12: giấc ngủ ưu tiên sau khi dậy, không ưu tiên ghi vào giờ đi ngủ.
  func testBedtimeNeverPutsSleepFirst() {
    let s: [DayCheckIn.Item: DayCheckIn.State] = [.sleep: .todo, .meal: .done, .water: .done, .workout: .done]
    // 22:00, mọi thứ khác đã xong: thẻ ngủ là việc duy nhất còn mở nhưng vẫn đứng cuối.
    XCTAssertEqual(order(22, states: s, waterMl: 2000, kcal: 2000), [.meal, .water, .workout, .sleep])
    XCTAssertEqual(order(23.5, states: s, waterMl: 2000, kcal: 2000).last, .sleep)
    // 20:00 chưa tới giờ ngủ (dậy 7:00, ngủ 23:00, trước 2 giờ): vẫn là việc chưa xong, lên đầu.
    XCTAssertEqual(order(20, states: s, waterMl: 2000, kcal: 2000).first, .sleep)
    // Sáng hôm sau vừa dậy: lên đầu lại.
    XCTAssertEqual(order(7.1, states: s, waterMl: 0, kcal: 0).first, .sleep)
    XCTAssertTrue(DayTileOrder.bedtime(.init(now: 21, states: allTodo)))
    XCTAssertFalse(DayTileOrder.bedtime(.init(now: 20.9, states: allTodo)))
    XCTAssertTrue(DayTileOrder.bedtime(.init(now: 6.9, states: allTodo)))
  }

  func testHourParsing() {
    XCTAssertEqual(DayTileOrder.hour("06:30:00"), 6.5)
    XCTAssertNil(DayTileOrder.hour(nil))
  }

  // MARK: - Giờ tập theo thứ trong tuần (học từ buổi đã ghi)

  private let utc = TimeZone(identifier: "UTC")!
  private func row(_ iso: String) -> JSONValue { .object(["date_time": .string(iso)]) }
  private func day(_ s: String) -> LocalDate { LocalDate(s)! }

  func testWorkoutHourPerWeekday() {
    // 2026-11-17 và 24 là thứ Ba (tập 6:30); 19 và 26 là thứ Năm (tập 18:00).
    let rows = [
      row("2026-11-17T06:30:00Z"), row("2026-11-24T06:30:00Z"),
      row("2026-11-19T18:00:00Z"), row("2026-11-26T18:00:00Z"),
    ]
    XCTAssertEqual(DayTileOrder.workoutHour(sessions: rows, on: day("2026-12-01"), in: utc)!, 6.5, accuracy: 0.01)
    XCTAssertEqual(DayTileOrder.workoutHour(sessions: rows, on: day("2026-12-03"), in: utc)!, 18, accuracy: 0.01)
    XCTAssertNil(DayTileOrder.workoutHour(sessions: rows, on: day("2026-12-02"), in: utc), "thứ Tư chưa có buổi")
  }

  func testWorkoutHourNeedsTwoSessionsAndConsistency() {
    XCTAssertNil(DayTileOrder.workoutHour(sessions: [row("2026-11-24T06:30:00Z")], on: day("2026-12-01"), in: utc))
    // 6:00 và 18:00 cùng thứ Ba: tản mát, không đoán.
    let scattered = [row("2026-11-17T06:00:00Z"), row("2026-11-24T18:00:00Z")]
    XCTAssertNil(DayTileOrder.workoutHour(sessions: scattered, on: day("2026-12-01"), in: utc))
    // Quanh nửa đêm: 23:30 và 0:30 → 0:00, không phải 12:00.
    let midnight = [row("2026-11-17T23:30:00Z"), row("2026-11-24T00:30:00Z")]
    let h = DayTileOrder.workoutHour(sessions: midnight, on: day("2026-12-01"), in: utc)!
    XCTAssertEqual(min(h, 24 - h), 0, accuracy: 0.01)
  }

  func testWorkoutHourUsesLocalTime() {
    let hcm = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    // 09:00Z = 16:00 giờ VN, thứ Ba.
    let rows = [row("2026-11-17T09:00:00Z"), row("2026-11-24T09:00:00Z")]
    XCTAssertEqual(DayTileOrder.workoutHour(sessions: rows, on: day("2026-12-01"), in: hcm)!, 16, accuracy: 0.01)
  }
}

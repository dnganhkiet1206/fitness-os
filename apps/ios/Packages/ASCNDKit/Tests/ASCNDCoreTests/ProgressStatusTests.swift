@testable import ASCNDCore
import Foundation
import Testing

/// Tiến bộ theo chữ trạng thái (#527, mock bản 10): ngưỡng của bảng, "chưa đủ dữ liệu"
/// khi dưới 3 ngày, thứ tự, câu đầu trang.
struct ProgressStatusTests {
  typealias P = ProgressStatus

  /// Kiệt 14/12: đầu tuần (có lịch, chưa tập, chưa tới buổi nào) là "Tuần mới", không phải "Tốt".
  @Test func trainingStartOfWeekIsNewWeek() {
    #expect(ProgressStatus.training(done: 0, dueBeforeToday: 0, planned: 4).isNewWeek)
    #expect(!ProgressStatus.training(done: 1, dueBeforeToday: 0, planned: 4).isNewWeek)
    #expect(!ProgressStatus.training(done: 0, dueBeforeToday: 1, planned: 4).isNewWeek)
    #expect(!ProgressStatus.training(done: 0, dueBeforeToday: 0, planned: nil).isNewWeek)
  }

  @Test func trainingCountsOnlyDaysBeforeToday() {
    // 2 buổi, lịch có 2 buổi trước hôm nay → Tốt (buổi hôm nay chưa tính là chậm).
    #expect(P.training(done: 2, dueBeforeToday: 2, planned: 6).level == .good)
    #expect(P.training(done: 1, dueBeforeToday: 2, planned: 6).level == .near)
    #expect(P.training(done: 1, dueBeforeToday: 3, planned: 6).level == .attention)
    #expect(P.training(done: 0, dueBeforeToday: 0, planned: nil).level == .insufficient)
    #expect(P.training(done: 3, dueBeforeToday: 0, planned: 0).level == .insufficient)
  }

  @Test func stepsAt80PercentOfGoal() {
    let ok: [Double?] = [nil, 8000, 8000, 8000, nil, nil, 8000]
    #expect(P.steps(ok, goal: 10_000).level == .good)
    let near: [Double?] = [7000, 7000, 7000, nil, nil, nil, nil]
    #expect(P.steps(near, goal: 10_000).level == .near)
    let low: [Double?] = [6000, 6000, 6000, nil, nil, nil, nil]
    #expect(P.steps(low, goal: 10_000).level == .attention)
    let two: [Double?] = [nil, nil, nil, nil, nil, 9000, 9000]
    let r = P.steps(two, goal: 10_000)
    #expect(r.level == .insufficient && r.have == 2 && r.need == 3)
  }

  @Test func sleepWithin30MinutesOfTarget() {
    #expect(P.sleep([450, 450, 450, nil, nil, nil, nil], targetHours: 8).level == .good)  // 7h30
    #expect(P.sleep([449, 449, 449, nil, nil, nil, nil], targetHours: 8).level == .near)  // thiếu 31 phút
    #expect(P.sleep([420, 420, 420, nil, nil, nil, nil], targetHours: 8).level == .near)  // đúng 1 giờ
    #expect(P.sleep([419, 419, 419, nil, nil, nil, nil], targetHours: 8).level == .attention)
    #expect(P.sleep([nil, nil, nil, nil, nil, nil, nil], targetHours: 8).level == .insufficient)
  }

  @Test func proteinAt80PercentOfTarget() {
    #expect(P.nutrition([112, 112, 112, nil, nil, nil, nil], target: 140).level == .good)
    // Tài khoản test 21/10: đạm TB 25 / 121 g.
    let r = P.nutrition([25, 25, 25, 25, 25, nil, nil], target: 121)
    #expect(r.level == .attention && r.have == 5 && r.average == 25)
  }

  @Test func recoveryNeedsThreeMeasuredDays() {
    #expect(P.recovery([92, nil, nil, nil, nil, nil, nil]).level == .insufficient)
    #expect(P.recovery([60, 60, 60, nil, nil, nil, nil]).level == .good)
    #expect(P.recovery([59, 59, 59, nil, nil, nil, nil]).level == .near)
    #expect(P.recovery([49, 49, 49, nil, nil, nil, nil]).level == .attention)
  }

  /// Lần cân cách nhau `every` ngày, bắt đầu 30/09/2026.
  static func weighs(_ kgs: [Double], every: Int = 7) -> [P.Weigh] {
    kgs.enumerated().map { P.Weigh(date: LocalDate("2026-09-30")!.adding(days: $0.offset * every), kg: $0.element) }
  }

  @Test func bodyFollowsTheGoalDirection() {
    #expect(P.body(Self.weighs([55.0, 55.4, 55.2]), goal: .maintain).level == .good)
    #expect(P.body(Self.weighs([55.0, 55.6, 56.2]), goal: .maintain).level == .attention)
    #expect(P.body(Self.weighs([60.0, 59.5, 59.0]), goal: .lose).level == .good)
    #expect(P.body(Self.weighs([60.0, 60.2, 60.5]), goal: .lose).bodyNote == .offTrack)
    #expect(P.body(Self.weighs([60.0, 60.3, 60.5]), goal: .gain).level == .good)
    #expect(P.body(Self.weighs([60.0, 60.1]), goal: .gain).level == .insufficient)
    #expect(P.weightGoal("cut") == .lose && P.weightGoal("bulk") == .gain && P.weightGoal(nil) == .maintain)
  }

  /// Kiệt 27/10: tăng / giảm nhanh hơn ~1 % cân nặng mỗi tuần là "Cần chú ý".
  /// Audit vòng 4: +15 kg trong 4 tuần, mục tiêu tăng, từng ra "Tốt".
  @Test func gainingFasterThanOnePercentAWeekNeedsAttention() {
    let r = P.body(Self.weighs([70, 74, 78, 81, 85]), goal: .gain)  // 28 ngày, +3,75 kg/tuần
    #expect(r.level == .attention && r.bodyNote == .gainingFast)
    #expect(abs((r.weeklyKg ?? 0) - 3.75) < 1e-9)
    // 70 kg, +0,6 kg/tuần (0,86 %/tuần) — trong ngưỡng.
    let ok = P.body(Self.weighs([70, 70.6, 71.2, 71.8, 72.4]), goal: .gain)
    #expect(ok.level == .good && ok.bodyNote == nil)
    // Vừa quá 1 %: 70 kg, +0,75 kg/tuần (1,07 %).
    #expect(P.body(Self.weighs([70, 70.75, 71.5]), goal: .gain).bodyNote == .gainingFast)
  }

  @Test func losingFasterThanOnePercentAWeekNeedsAttention() {
    let r = P.body(Self.weighs([80, 78, 76]), goal: .lose)  // −2 kg/tuần = −2,5 %/tuần
    #expect(r.level == .attention && r.bodyNote == .losingFast)
    #expect(r.weeklyKg == -2)
    // 80 kg, −0,5 kg/tuần (0,63 %) — trong ngưỡng.
    #expect(P.body(Self.weighs([80, 79.5, 79, 78.5]), goal: .lose).level == .good)
  }

  /// Giữ cân: vẫn dải ±1 kg trong 4 tuần như trước (tốc độ không xét riêng).
  @Test func maintainKeepsItsBand() {
    #expect(P.body(Self.weighs([70, 70.4, 70.8]), goal: .maintain).level == .good)
    let r = P.body(Self.weighs([70, 74, 78, 81, 85]), goal: .maintain)
    #expect(r.level == .attention && r.bodyNote == .offTrack)
    // Giảm nhanh khi mục tiêu tăng: đi ngược mục tiêu, không phải "giảm nhanh".
    #expect(P.body(Self.weighs([70, 68, 66]), goal: .gain).bodyNote == .offTrack)
  }

  /// Lần cân cách nhau dưới một tuần: chưa nói được tốc độ (nước, bữa muộn) — chỉ xét hướng.
  @Test func shortSpansDoNotJudgeSpeed() {
    let r = P.body(Self.weighs([70, 71, 72], every: 1), goal: .gain)
    #expect(r.weeklyKg == nil && r.level == .good)
    #expect(P.weeklyChangeKg(Self.weighs([70, 71], every: 7)) == 1)
  }

  @Test func orderPutsAttentionFirstAndFocusFollowsPriority() {
    let rs = [
      P.training(done: 1, dueBeforeToday: 3, planned: 6),
      P.steps([10_000, 10_000, 10_000, nil, nil, nil, nil], goal: 10_000),
      P.nutrition([25, 25, 25, nil, nil, nil, nil], target: 121),
      P.sleep([nil, nil, nil, nil, nil, nil, nil], targetHours: 8),
    ]
    #expect(P.ordered(rs).map(\.group) == [.training, .nutrition, .steps, .sleep])
    #expect(P.focus(rs) == [.training, .nutrition])
  }

  /// Kiệt 11/12: hụt ít là "Gần đạt" — xếp sau Cần chú ý, không vào câu "đáng chú ý nhất".
  @Test func nearSitsBetweenAttentionAndGood() {
    let rs = [
      P.steps([10_000, 10_000, 10_000, nil, nil, nil, nil], goal: 10_000),
      P.sleep([440, 440, 440, nil, nil, nil, nil], targetHours: 8),
      P.nutrition([25, 25, 25, nil, nil, nil, nil], target: 121),
    ]
    #expect(rs.map(\.level) == [.good, .near, .attention])
    #expect(P.ordered(rs).map(\.group) == [.nutrition, .sleep, .steps])
    #expect(P.focus(rs) == [.nutrition])
  }

  /// Kiệt 27/10: khung là 7 ngày TRƯỚC hôm nay (`AverageWindow`); hôm nay đi riêng.
  @Test func rowsToSevenDays() throws {
    let today = try #require(LocalDate("2026-10-21"))
    let days = P.window(today)
    #expect(days == AverageWindow.days(before: today))
    #expect(days.count == 7 && days.first == LocalDate("2026-10-14") && days.last == LocalDate("2026-10-20"))
    let rows: [JSONValue] = [
      .object(["date": .string("2026-10-21"), "steps": .number(2632), "readiness_score": .number(70),
               "readiness_explain": .string("load:70")]),
      .object(["date": .string("2026-10-20"), "steps": .number(0), "readiness_score": .number(88),
               "readiness_explain": .string("hrv:30|load:45|rhr:69|sleep:88")]),
      .object(["date": .string("2026-10-19"), "steps": .number(9100)]),
    ]
    #expect(!P.column(rows, "steps", days: days).contains(2632), "hôm nay không vào khung")
    #expect(P.column(rows, "steps", days: [today]) == [2632])
    #expect(P.column(rows, "steps", days: days)[6] == nil, "0 bước = chưa có số")
    #expect(P.column(rows, "steps", days: days)[5] == 9100)
    let ready = P.measuredReadiness(rows, days: days)
    #expect(ready[6] == 88)
    #expect(P.measuredReadiness(rows, days: [today]) == [nil], "chỉ tải tập → không tính là đo được phục hồi")
    #expect(P.recoveryMeasured("sleep:47|load:80") && !P.recoveryMeasured("load:80") && !P.recoveryMeasured(nil))
  }

  /// Số hôm nay chỉ để hiện: không đổi trung bình, không đổi chữ trạng thái.
  @Test func todayIsShownButNotAveraged() {
    let week: [Double?] = [8000, 8000, 8000, nil, nil, nil, nil]
    let morning = P.steps(week, goal: 10_000, today: 400)
    #expect(morning.today == 400 && morning.average == 8000 && morning.level == .good)
    #expect(P.sleep([480, 480, 480, nil, nil, nil, nil], targetHours: 8, today: 300).average == 480)
    #expect(P.nutrition([120, 120, 120, nil, nil, nil, nil], target: 140, today: 10).level == .good)
    #expect(P.recovery([70, 70, 70, nil, nil, nil, nil], today: 20).average == 70)
  }

  @Test @MainActor func trainingFromKoaWeek() throws {
    let mon = try #require(LocalDate("2026-10-19"))
    let t = WorkoutTemplate(id: "t", name: "A", exercises: [])
    let lib = TemplateSnapshot(
      routine: [0, 1, 2, 3].map { RoutineDay(dayOfWeek: $0, isRest: false, templateId: "t") }
        + [4, 5, 6].map { RoutineDay(dayOfWeek: $0, isRest: true, templateId: nil) },
      templates: [t], fetchedAt: EpochMillis(1))
    let wed = mon.adding(days: 2)
    let week = KoaWeek.state(today: wed, library: lib, trained: [mon, mon.adding(days: 1)])
    let r = P.training(week, today: wed)
    #expect(r.level == .good && r.have == 2 && r.of == 4, "T2, T3 đã tập; T4 (hôm nay) chưa tính là chậm")
    let late = KoaWeek.state(today: wed, library: lib, trained: [mon])
    #expect(P.training(late, today: wed).level == .near, "thiếu đúng một buổi")
    #expect(P.training(nil, today: wed).level == .insufficient)
  }

  /// Kiệt 17/12: Tập luyện ở "Kết quả" theo 7 ngày gần nhất, không về 0 mỗi Thứ Hai.
  @Test @MainActor func trainingOverLastSevenDays() throws {
    let mon = try #require(LocalDate("2026-10-19"))
    let t = WorkoutTemplate(id: "t", name: "A", exercises: [])
    let lib = TemplateSnapshot(
      routine: (0..<7).map { RoutineDay(dayOfWeek: $0, isRest: false, templateId: "t") },
      templates: [t], fetchedAt: EpochMillis(1))
    let nextMon = mon.adding(days: 7)
    let trained: Set<LocalDate> = Set((1...5).map { mon.adding(days: $0) })
    // Tuần lịch: Thứ Hai mới → 0 buổi. Khung 7 ngày: T3 → T2 nay, 5 buổi.
    #expect(KoaWeek.state(today: nextMon, library: lib, trained: trained)?.done == 0)
    let w = try #require(P.trainingWindow(today: nextMon, library: lib, trained: trained))
    #expect(w.weekStart == mon.adding(days: 1) && w.days.count == 7 && w.days.last?.date == nextMon)
    let r = P.training(w, today: nextMon)
    #expect(r.have == 5 && r.of == 7 && r.level == .near, "6 buổi đến hạn trước hôm nay, đã tập 5")
    // Buổi tập hôm nay tính ngay.
    let now = try #require(P.trainingWindow(today: nextMon, library: lib, trained: trained.union([nextMon])))
    #expect(now.done == 6)
    // Ngày chỉ đi bộ không tính là tập.
    let walk = try #require(P.trainingWindow(today: nextMon, library: lib, trained: trained, walkOnly: [mon.adding(days: 5)]))
    #expect(P.training(walk, today: nextMon).have == 4 && P.training(walk, today: nextMon).level == .attention)
    // Ngày tạm nghỉ chưa tập: ra khỏi đích và không đến hạn.
    let sun = mon.adding(days: 6)
    let paused = try #require(P.trainingWindow(today: nextMon, library: lib, trained: trained, paused: { $0 == sun }))
    let pr = P.training(paused, today: nextMon)
    #expect(pr.of == 6 && pr.level == .good)
    // Ngày ngoài khung (T2 tuần trước) không tính.
    #expect(P.trainingWindow(today: nextMon, library: lib, trained: [mon])?.done == 0)
    #expect(P.trainingWindow(today: nextMon, library: nil, trained: trained) == nil)
  }

  /// 22/12: người vừa lập lịch hôm nay không bị nói "thiếu buổi" của những ngày trước khi có lịch.
  @Test @MainActor func aPlanMadeTodayHasMissedNothing() throws {
    let utc = TimeZone(identifier: "UTC")!
    let fri = try #require(LocalDate("2026-10-23"))
    let made = try #require(EpochMillis(iso8601: "2026-10-23T09:00:00.000Z"))
    let lib = TemplateSnapshot(
      routine: [0, 2, 4].map { RoutineDay(dayOfWeek: $0, isRest: false, templateId: "t") },
      templates: [WorkoutTemplate(id: "t", name: "A", exercises: [], createdAt: made)], overridesSupported: true,
      fetchedAt: EpochMillis(1))
    let w = try #require(P.trainingWindow(today: fri, library: lib, trained: [], in: utc))
    let r = P.training(w, today: fri)
    #expect(r.have == 0 && r.of == 3 && r.level != .attention && r.level != .near)
    // tuần sau, đã qua các ngày ấy: buổi lỡ thật thì vẫn nói
    let later = fri.adding(days: 7)
    #expect(P.training(P.trainingWindow(today: later, library: lib, trained: [], in: utc), today: later).level == .attention)
    // và không mời "tập bù" buổi hôm qua chưa hề có trong lịch
    let sat = fri.adding(days: 1), thu = fri.adding(days: -1)
    #expect(Reflow.proposal(today: thu, snapshot: lib, trained: [], in: utc) == nil)
    #expect(Reflow.proposal(today: sat, snapshot: lib, trained: [], in: utc)?.templateId == "t")
  }
}

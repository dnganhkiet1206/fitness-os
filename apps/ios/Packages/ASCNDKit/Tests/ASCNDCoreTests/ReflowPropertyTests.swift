@testable import ASCNDCore
import ASCNDTestSupport
import Testing

/// Dời lịch thông minh (29/11, lõi thuần; giao diện chờ Kiệt duyệt mock bản 2). Đầu vào ngẫu nhiên, seed cố định:
///
/// - **R1 — chỉ khi đủ điều kiện:** có đề xuất ⇒ hôm qua có buổi trong lịch mà không tập, hôm nay trống thật
///   (không buổi, không nghỉ đã đặt, chưa tập), cùng tuần, không Tạm nghỉ, ghi được đổi lịch, chưa từ chối.
/// - **R2 — đủ điều kiện thì có:** mọi điều kiện trên đúng và chuỗi ngày tập ≤ 6 ⇒ có đề xuất (không im lặng).
/// - **R3 — áp đề xuất như dời tay:** sau khi áp, hôm nay có ĐÚNG buổi của hôm qua, hôm qua thành nghỉ, các
///   ngày khác giữ nguyên, và không có đoạn nào quá `maxActiveStreak` ngày tập liền quanh hôm nay.
@Suite struct ReflowPropertyTests {
  static let base = LocalDate("2026-11-30")!  // thứ Hai
  static let ids = ["push", "pull", "legs"]
  static let templates = ids.map { WorkoutTemplate(id: $0, name: $0, exercises: []) }

  static func pick(_ r: inout SplitMix64, _ n: Int) -> Int { Int(r.next(below: UInt64(n))) }
  static func chance(_ r: inout SplitMix64, _ p: Int) -> Bool { pick(&r, 100) < p }

  struct Case {
    var today: LocalDate
    var snapshot: TemplateSnapshot
    var trained: Set<LocalDate>
    var active: Set<LocalDate>
    var pause: KoaPause?
    var declined: Bool
  }

  static func make(_ r: inout SplitMix64) -> Case {
    let today = base.adding(days: pick(&r, 14))
    let routine = (0..<7).compactMap { d -> RoutineDay? in
      switch pick(&r, 10) {
      case 0..<5: RoutineDay(dayOfWeek: d, isRest: false, templateId: ids[pick(&r, ids.count)])
      case 5..<7: RoutineDay(dayOfWeek: d, isRest: true, templateId: nil)
      case 7: RoutineDay(dayOfWeek: d, isRest: false, templateId: "deleted")
      default: nil
      }
    }
    var overrides: [DayOverride] = []
    for k in -3...3 where chance(&r, 10) {
      let d = today.adding(days: k)
      overrides.append(chance(&r, 50) ? DayOverride(date: d, templateId: nil, isRest: true) : DayOverride(date: d, templateId: ids[pick(&r, 3)], isRest: false))
    }
    let past = (1...10).map { today.adding(days: -$0) }
    var trained = Set(past.filter { _ in chance(&r, 55) })
    if chance(&r, 15) { trained.insert(today) }
    let active = Set(trained.filter { _ in chance(&r, 85) })
    let pause: KoaPause? = chance(&r, 12) ? KoaPause(from: today.adding(days: -pick(&r, 4)), days: 1 + pick(&r, 4)) : nil
    return Case(
      today: today,
      snapshot: TemplateSnapshot(routine: routine, templates: templates, overrides: overrides, overridesSupported: chance(&r, 85), fetchedAt: EpochMillis(1)),
      trained: trained, active: active, pause: pause, declined: chance(&r, 10))
  }

  /// Đoạn ngày tập liền dài nhất quanh `today`, đếm thẳng (không dùng `Reflow.run`).
  static func longestRun(around today: LocalDate, active: Set<LocalDate>, snapshot: TemplateSnapshot) -> Int {
    func on(_ d: LocalDate) -> Bool { d < today ? active.contains(d) : snapshot.plan(for: d, today: today).template != nil }
    var lo = today, hi = today
    while on(lo.adding(days: -1)), today.daysSinceEpoch - lo.daysSinceEpoch < 30 { lo = lo.adding(days: -1) }
    while on(hi.adding(days: 1)), hi.daysSinceEpoch - today.daysSinceEpoch < 7 { hi = hi.adding(days: 1) }
    return hi.daysSinceEpoch - lo.daysSinceEpoch + 1
  }

  @Test(arguments: Array(UInt64(1)...80))
  func proposesExactlyWhenTheApprovedRulesHold(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    var proposed = 0
    for step in 0..<400 {
      let c = Self.make(&r)
      let out = Reflow.proposal(
        today: c.today, snapshot: c.snapshot, trained: c.trained, pause: c.pause, declinedToday: c.declined)
      let at = "seed \(seed) bước \(step): \(c.today) → \(String(describing: out))"
      let y = c.today.adding(days: -1)
      let planY = c.snapshot.plan(for: y, today: c.today)
      let planT = c.snapshot.plan(for: c.today, today: c.today)
      let eligible =
        c.snapshot.overridesSupported && !c.declined && y.weekStart == c.today.weekStart
        && c.pause?.contains(y) != true && c.pause?.contains(c.today) != true
        && !c.trained.contains(y) && planY.template != nil
        && planT.template == nil && planT.status == .unplanned && !c.trained.contains(c.today)

      guard let p = out else {
        // R2
        if eligible {
          var moved = c.snapshot.overrides.filter { $0.date != y && $0.date != c.today }
          moved += [DayOverride(date: y, templateId: nil, isRest: true, movedTo: c.today),
                    DayOverride(date: c.today, templateId: planY.template!.id, isRest: false, movedFrom: y)]
          let after = TemplateSnapshot(routine: c.snapshot.routine, templates: c.snapshot.templates, overrides: moved, overridesSupported: true, fetchedAt: EpochMillis(1))
          #expect(Self.longestRun(around: c.today, active: c.active, snapshot: after) > KoaGains.maxActiveStreak, "R2 im lặng: \(at)")
        }
        continue
      }
      proposed += 1
      // R1
      #expect(eligible, "R1: \(at)")
      #expect(p.from == y && p.to == c.today && p.templateId == planY.template?.id, "R1 buổi: \(at)")
      // R3 — áp như `PlanEditor.postpone`
      var overrides = c.snapshot.overrides.filter { $0.date != p.from && $0.date != p.to }
      overrides += [DayOverride(date: p.from, templateId: nil, isRest: true, movedTo: p.to),
                    DayOverride(date: p.to, templateId: p.templateId, isRest: false, movedFrom: p.from)]
      let after = TemplateSnapshot(routine: c.snapshot.routine, templates: c.snapshot.templates, overrides: overrides, overridesSupported: true, fetchedAt: EpochMillis(1))
      #expect(after.plan(for: p.to, today: c.today).template?.id == p.templateId, "R3 hôm nay: \(at)")
      #expect(after.isRest(p.from), "R3 hôm qua: \(at)")
      for k in 1...6 {
        let d = c.today.adding(days: k)
        #expect(after.plan(for: d, today: c.today).template == c.snapshot.plan(for: d, today: c.today).template, "R3 ngày khác: \(at)")
      }
      #expect(Self.longestRun(around: c.today, active: c.active, snapshot: after) <= KoaGains.maxActiveStreak, "R3 chuỗi: \(at)")
    }
    #expect(proposed > 0, "seed \(seed): sinh đầu vào không chạm tới đề xuất nào")
  }

  @Test func examplesFromTheMock() {
    // Lịch T2 / T4 / T6; hôm nay T5 (3/12), hôm qua T4 lỡ.
    let routine = [
      RoutineDay(dayOfWeek: 0, isRest: false, templateId: "push"), RoutineDay(dayOfWeek: 2, isRest: false, templateId: "legs"),
      RoutineDay(dayOfWeek: 4, isRest: false, templateId: "pull"),
    ]
    let snap = TemplateSnapshot(routine: routine, templates: Self.templates, overridesSupported: true, fetchedAt: EpochMillis(1))
    let thu = LocalDate("2026-12-03")!, mon = LocalDate("2026-11-30")!
    // ① hôm nay trống, hôm qua lỡ → buổi bù
    #expect(Reflow.proposal(today: thu, snapshot: snap, trained: [mon]) == .init(from: thu.adding(days: -1), to: thu, templateId: "legs"))
    // đã chọn "Giữ lịch như cũ", hay server chưa có bảng đổi lịch → không hỏi
    #expect(Reflow.proposal(today: thu, snapshot: snap, trained: [mon], declinedToday: true) == nil)
    let old = TemplateSnapshot(routine: routine, templates: Self.templates, overridesSupported: false, fetchedAt: EpochMillis(1))
    #expect(Reflow.proposal(today: thu, snapshot: old, trained: [mon]) == nil)
    // ② hôm nay đã có buổi (T6 có Pull; hôm qua T5 trống) → không đề xuất
    #expect(Reflow.proposal(today: thu.adding(days: 1), snapshot: snap, trained: [mon]) == nil)
    // hôm qua đã tập → không có gì để bù
    #expect(Reflow.proposal(today: thu, snapshot: snap, trained: [mon, thu.adding(days: -1)]) == nil)
    // thứ Hai không kéo buổi của tuần trước
    let sunPlan = TemplateSnapshot(
      routine: [RoutineDay(dayOfWeek: 6, isRest: false, templateId: "push")], templates: Self.templates, overridesSupported: true,
      fetchedAt: EpochMillis(1))
    #expect(Reflow.proposal(today: LocalDate("2026-12-07")!, snapshot: sunPlan, trained: []) == nil)
    // ③ thành 7 ngày tập liền → không đề xuất. Lịch ngày nào cũng tập; T7 5/12 trống (đổi lịch), hôm qua T6 lỡ.
    let daily = (0..<7).map { RoutineDay(dayOfWeek: $0, isRest: false, templateId: "push") }
    let sat = LocalDate("2026-12-05")!
    func busy(restOn d: LocalDate) -> TemplateSnapshot {
      TemplateSnapshot(
        routine: daily, templates: Self.templates,
        overrides: [DayOverride(date: sat, templateId: nil, isRest: false), DayOverride(date: d, templateId: nil, isRest: true)],
        overridesSupported: true, fetchedAt: EpochMillis(1))
    }
    // nghỉ T7 tuần sau: T7…T6 = 7 ngày liền → không
    #expect(Reflow.proposal(today: sat, snapshot: busy(restOn: sat.adding(days: 7)), trained: []) == nil)
    // nghỉ T6 tuần sau: T7…T5 = 6 ngày → được
    #expect(Reflow.proposal(today: sat, snapshot: busy(restOn: sat.adding(days: 6)), trained: []) != nil)
  }
}

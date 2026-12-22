/// Dựng đầu vào của Daily Plan từ những gì app đã có (#527 GĐ1) — thuần, để
/// Today, widget và lời nhắc đọc CÙNG một kết quả từ cùng một chỗ dựng.
extension DailyPlan {
  /// Số ngày nhìn tới để tìm buổi kế tiếp.
  public static let lookAhead = 7

  public static func session(_ t: WorkoutTemplate) -> Session {
    Session(
      templateId: t.id, name: t.name,
      minutes: TemplateDraft.estimatedMinutes(t.exercises.map { ($0.sets, $0.reps, $0.restSeconds) }))
  }

  /// - Parameters:
  ///   - library: kế hoạch đã áp đổi lịch và lệnh chưa gửi; `nil` = chưa đọc xong.
  ///   - active: mẫu của buổi đang tập dở (đã tick, chưa chốt).
  ///   - doneToday: mẫu của các buổi đã ghi hôm nay (`nil` = buổi tự do).
  ///   - daysOff: `KoaGains.State.missedDays`; `nil` = chưa đọc (coi 0, không đoán quay lại).
  ///   - lastSession: ngày có buổi gần nhất (`KoaGains.State.lastSession`); `nil` = chưa từng tập hay chưa
  ///     đọc — không bao giờ coi là "lỡ" (người mới chưa có nhịp nào để giữ).
  ///   - reflow: buổi bù đề xuất (`Reflow.proposal`); chỉ nhận khi đề xuất cho đúng hôm nay và mẫu còn.
  public static func input(
    date: LocalDate, library: TemplateSnapshot?, active: WorkoutTemplate?, doneToday: [String?], daysOff: Int?,
    recovery: Recovery?, proteinLeftG: Int?, pause: KoaPause? = nil, lastSession: LocalDate? = nil,
    reflow: Reflow.Proposal? = nil, ill: Bool = false, sleptShort: Bool = false
  ) -> Input {
    guard let library else {
      return Input(date: date, loaded: false, hasSchedule: false, today: .empty)
    }
    let plan = library.plan(for: date, today: date)
    let paused = pause?.contains(date) == true
    // tạm nghỉ: hôm nay là ngày nghỉ, không gợi buổi tập
    let today: Day =
      if paused { .rest } else if let t = plan.template { .planned([session(t)]) } else if plan.status == .rest { .rest } else { .empty }
    // Đừng lỡ hai lần (29/11): hôm qua có buổi trong lịch, không Tạm nghỉ, và buổi gần nhất trước hôm qua.
    let yesterday = date.adding(days: -1)
    let missedYesterday =
      !paused && pause?.contains(yesterday) != true && library.plan(for: yesterday, today: date).template != nil
      && lastSession.map { $0 < yesterday } == true
    let ahead = (1...lookAhead).map { date.adding(days: $0) }
    let next = ahead.lazy.compactMap { d in library.plan(for: d, today: date).template.map { Upcoming(date: d, session: session($0)) } }
      .first
    return Input(
      date: date, loaded: true, inProgress: active.map(session),
      hasSchedule: !KoaGains.Week(library).planned.isEmpty || next != nil || plan.template != nil,
      today: today, doneToday: doneToday, daysOff: paused ? 0 : daysOff ?? 0, recovery: recovery, proteinLeftG: proteinLeftG,
      next: next, canReschedule: library.overridesSupported,
      postponeTo: library.overridesSupported ? Reschedule.target(from: date, in: library) : nil,
      pausedUntil: paused ? pause?.returnDay : nil, missedYesterday: missedYesterday,
      pauseEndedToday: pause?.returnDay == date,
      // ốm thì không nhận buổi bù (D3) — `decide` cũng chặn, đây là chặn sớm cho rõ
      makeUp: ill ? nil : reflow.flatMap { p in
        guard p.to == date, let t = library.templates.first(where: { $0.id == p.templateId }) else { return nil }
        return MakeUp(from: p.from, session: session(t))
      }, ill: ill, sleptShort: sleptShort)
  }
}

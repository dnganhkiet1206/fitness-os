import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thẻ việc chính của Today (#527 GĐ1, mock `daily-plan-today.html`): MỘT hành
/// động, lý do bằng số thật, tối đa hai phương án. Chỉ vẽ `DailyPlan.Result` —
/// không quyết định gì ở đây.
struct TodayPlanHero: View {
  let result: DailyPlan.Result
  /// Buổi hôm nay đang là bản nhẹ (đã chọn "Tập nhẹ hơn").
  var lighterOn = false
  /// Hệ số tạ của buổi nhẹ (tuần nhẹ sau kỳ nghỉ dài, KOA-T04); 1 = chỉ bớt hiệp.
  var lighterLoad = 1.0
  /// Buổi hôm nay là buổi ngắn (quay lại sau ≥ 4 tuần nghỉ).
  var shortOn = false
  /// Số phút của buổi đã dựng sẵn (đúng các hiệp sẽ tập: tuần nhẹ / buổi ngắn đã bớt), theo mẫu.
  /// Có thì thay số phút ước từ mẫu gốc — 24/11 audit: Hôm nay ghi ~15 phút, Tập luyện ~8 phút cùng buổi.
  var builtMinutes: (templateId: String, minutes: Int)?
  /// Ngày tập gần nhất (Gains) — dòng "Lần cuối" của thẻ quay lại.
  var lastSession: LocalDate?
  /// Đang ghi một phương án (dời / nghỉ) — khoá nút để không bấm hai lần.
  var busy = false
  var failed = false
  /// Dòng mời vuốt sang thẻ nằm sau (`TodayOverloadStack`); `up` = có bài nên tăng.
  var overloadHint: (text: String, up: Bool)?
  let onPrimary: () -> Void
  let onAlternative: (DailyPlan.Alternative) -> Void
  /// Mở sheet tạm nghỉ; `nil` = không có lối (đang tạm nghỉ, hay chưa có lịch).
  var onPause: (() -> Void)?
  /// Bằng chứng của quyết định (M5, `PlanEvidence.explain`); `nil` = luật không dùng số liệu → không có "Vì sao?".
  var evidence: PlanEvidence.Explanation?
  /// Giờ ngủ của người này và ngày dời được tới: nút thứ hai đổi theo lời Koa (`DailyPlan.promoted`).
  var sleep = KoaMood.SleepWindow.standard
  var postponeTo: LocalDate?
  /// Đêm qua ngủ ít: buổi quay lại cũng có nút bản nhẹ (2.1).
  var sleptShort = false
  @State private var showsWhy = false
  /// Dòng đầu thẻ lớn theo Dynamic Type (#795 đợt 2b); cỡ mặc định như cũ.
  @ScaledMetric(relativeTo: .caption2) private var eyebrowSize: CGFloat = 11
  /// Vùng chạm tối thiểu của Apple (44 điểm). Bộ kiểm accessibility 03/11 báo "Hit area is too
  /// small" cho "Make it a rest day" (36) và "Take a few days off…" (32).
  ///
  /// Khung 44 thôi CHƯA đủ (04/11, bộ kiểm vẫn báo sau #821): nút kiểu `.plain` chỉ nhận chạm ở
  /// chỗ có nét vẽ — chữ — phần trống của khung trong suốt với cú chạm. Phải kèm
  /// `.contentShape(Rectangle())` thì cả dải 44 điểm mới bấm được, như thanh dải ở
  /// `TodayOverloadStack`.
  private static let minTap: CGFloat = 44

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text(verbatim: eyebrow)
        .font(.system(size: eyebrowSize, weight: .semibold))
        .tracking(1.2)
        .textCase(.uppercase)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      if let title {
        Text(verbatim: title)
          .font(DS.TextStyle.title)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .accessibilityAddTraits(.isHeader)
      }
      if let why {
        Text(verbatim: why)
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let evidence {
        Button { showsWhy = true } label: {
          Label(String(localized: "dp.why.button"), systemImage: "info.circle")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .frame(minHeight: Self.minTap, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(DS.Color.primary.swiftUI)
        .accessibilityIdentifier("today.plan.why")
        .sheet(isPresented: $showsWhy) { PlanEvidenceSheet(evidence: evidence) }
      }
      if case .comeback = result.action, let lastSession {
        Text(verbatim: String(localized: "dp.comeback.last \(Self.weekday(lastSession)) \(Self.day(lastSession))"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      if let tip = comebackTip {
        Text(verbatim: tip)
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.metricOrangeGraphic.swiftUI)
          .padding(.horizontal, 10)
          .padding(.vertical, 8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(DS.Color.metricOrangeGraphic.swiftUI.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
          .fixedSize(horizontal: false, vertical: true)
      }
      if shortOn, result.action.session != nil {
        Label(String(localized: "dp.short.on"), systemImage: "arrow.down.circle")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.foreground.swiftUI)
      } else if lighterOn, result.action.session != nil {
        // 24/11: thẻ tuần hứa "giảm khoảng 10 % tạ", dòng này phải nói cùng điều (trước chỉ nói bớt hiệp).
        Label(
          lighterLoad < 1
            ? String(localized: "dp.lighter.load \(Int((1 - lighterLoad) * 100 + 0.5))")
            : String(localized: "dp.lighter.on"), systemImage: "arrow.down.circle")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.foreground.swiftUI)
      }
      if let overloadHint {
        Label(overloadHint.text, systemImage: overloadHint.up ? "arrow.up.right" : "chevron.left.2")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(overloadHint.up ? DS.Color.readinessGreen.swiftUI : DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      // Mỗi phút xem lại: giờ cuối trước giờ ngủ thì "Dời sang mai" lên cạnh nút bắt đầu (2.2, 22/12).
      TimelineView(.periodic(from: .now, by: 60)) { context in actions(lead: lead(at: context.date)) }
      if failed {
        Text("dp.failed")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
    }
    .padding(DS.Spacing.card)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
    .redacted(reason: result.action == .loading ? .placeholder : [])
    .accessibilityElement(children: .contain)
  }

  /// Nút chính, nút đi cùng lời Koa (nhiều nhất một), rồi các lựa chọn khác.
  private func actions(lead: DailyPlan.Alternative?) -> some View {
    let others = shownAlternatives.filter { $0 != lead }
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      if let primary {
        DSButton(primary, style: .primary, action: onPrimary)
          .accessibilityIdentifier("today.plan.primary")
          .disabled(busy)
          .padding(.top, DS.Spacing.xs)
      }
      if let lead {
        DSButton(Self.short(lead), style: .secondary) { onAlternative(lead) }
          .accessibilityIdentifier("today.plan.second")
          .disabled(busy)
      }
      // Phương án + tạm nghỉ chung một nhóm, không giãn cách (24/11 audit: hai vùng chạm 44 pt cộng khoảng
      // cách của thẻ để lại ~50 pt trống giữa "Đổi thành ngày nghỉ" và "Tạm nghỉ vài ngày…").
      // 17/12 (Kiệt, gọn màn): từ hai lựa chọn trở lên thì gộp vào MỘT nút "Lựa chọn khác" (menu) —
      // thẻ chỉ còn một hành động chính; một lựa chọn thì vẫn hiện thẳng.
      if others.count + (onPause == nil ? 0 : 1) > 1 {
        Menu {
          ForEach(others, id: \.self) { alt in
            Button(Self.label(alt)) { onAlternative(alt) }
          }
          if let onPause {
            Button(action: onPause) { Text("pause.entry") }
              .accessibilityIdentifier("today.pause.open")
          }
        } label: {
          HStack(spacing: 4) {
            Text("dp.more")
            Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
          }
          .font(DS.TextStyle.footnote.weight(.semibold))
          .frame(maxWidth: .infinity, minHeight: Self.minTap)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(DS.Color.primary.swiftUI)
        .disabled(busy)
        .accessibilityIdentifier("today.plan.more")
      } else {
        VStack(spacing: 0) {
          ForEach(others, id: \.self) { alt in
            Button { onAlternative(alt) } label: {
              Text(verbatim: Self.label(alt))
                .font(DS.TextStyle.footnote.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: Self.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(DS.Color.primary.swiftUI)
            .disabled(busy)
          }
          if let onPause {
            Button(action: onPause) {
              Text("pause.entry")
                .font(DS.TextStyle.footnote)
                .frame(maxWidth: .infinity, minHeight: Self.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityIdentifier("today.pause.open")
          }
        }
      }
    }
  }

  /// The one alternative that goes with what Koa is saying (`DailyPlan.promoted`): a short night → the lighter version,
  /// bedtime near → tomorrow. Koa khuyên nhẹ thì có nút nhẹ; sắp ngủ thì có nút dời.
  private func lead(at date: Date) -> DailyPlan.Alternative? {
    let c = Calendar.current.dateComponents([.hour, .minute], from: date)
    var ending = sleep.dayIsEnding(hour: c.hour ?? 12, minute: c.minute ?? 0)
    #if DEBUG
      if KoaToday.forced?.reason == .windDown { ending = true }
    #endif
    return DailyPlan.promoted(
      result, dayEnding: ending, postponeTo: postponeTo, lighterOn: lighterOn || shortOn, sleptShort: sleptShort)
  }

  private static func short(_ a: DailyPlan.Alternative) -> String {
    a == .lighter ? String(localized: "dp.alt.lighter.short") : label(a)
  }

  /// "Tập nhẹ hơn" đã chọn thì không mời chọn lại.
  private var shownAlternatives: [DailyPlan.Alternative] {
    result.alternatives.filter { !(lighterOn && $0 == .lighter) }
  }

  /// Bước gợi ý khi quay lại (`DailyPlan.comebackStep`).
  private var comebackStep: DailyPlan.ComebackStep? {
    guard case .comeback = result.action, let days = result.reason.returningDays else { return nil }
    return DailyPlan.comebackStep(daysOff: days)
  }

  /// Câu gợi ý theo số ngày nghỉ — ẩn khi người dùng đã chọn một bản.
  private var comebackTip: String? {
    guard !lighterOn, !shortOn, let step = comebackStep else { return nil }
    return switch step {
    case .asBefore: String(localized: "dp.comeback.tip.asBefore")
    case .lighter: String(localized: "dp.comeback.tip.lighter")
    case .short: String(localized: "dp.comeback.tip.short")
    }
  }

  // MARK: - Chữ

  private var eyebrow: String {
    switch result.action {
    case .loading: String(localized: "today.loading")
    case .resume: String(localized: "dp.eyebrow.resume")
    case .setUpWeek: String(localized: "dp.eyebrow.start")
    case .start: String(localized: "dp.eyebrow.today")
    case .comeback: String(localized: "dp.eyebrow.welcome")
    case .postWorkoutMeal, .progress: String(localized: "dp.eyebrow.done")
    case .recovery:
      switch result.reason {
      case .paused: String(localized: "dp.eyebrow.paused")
      case .ill: String(localized: "dp.eyebrow.ill")
      default: String(localized: "dp.eyebrow.rest")
      }
    case .nextSession, .logFree: String(localized: "dp.eyebrow.next")
    }
  }

  /// Cũng là chữ của dải khi thẻ khác nằm trên (`TodayOverloadStack`).
  var title: String? {
    switch result.action {
    case .loading: nil
    case .resume(let s), .start(let s), .comeback(let s), .nextSession(_, let s):
      String(localized: "dp.title.session \(s.name) \(builtMinutes?.templateId == s.templateId ? builtMinutes!.minutes : s.minutes)")
    case .setUpWeek: String(localized: "dp.title.setUpWeek")
    case .postWorkoutMeal: String(localized: "dp.title.meal")
    case .progress: String(localized: "dp.title.progress")
    case .recovery: String(localized: "dp.title.recovery")
    case .logFree: String(localized: "dp.title.logFree")
    }
  }

  /// 17/12 (Kiệt, gọn màn): "Theo lịch tuần." không thêm gì — buổi trên thẻ đã là buổi theo lịch —
  /// nên thẻ bỏ; widget / lời nhắc vẫn dùng `reason(_:)` như cũ.
  private var why: String? {
    if case .planned = result.reason { return nil }
    return Self.reason(result.reason)
  }

  /// Cũng là nút trên dải ấy.
  var primary: String? {
    switch result.action {
    case .loading: nil
    case .resume: String(localized: "dp.cta.resume")
    case .start:
      if case .lowRecovery = result.reason { String(localized: "dp.cta.planned") } else { String(localized: "today.start") }
    case .comeback:
      switch lighterOn || shortOn ? .asBefore : comebackStep ?? .asBefore {
      case .asBefore: String(localized: "today.start")
      case .lighter: String(localized: "dp.cta.lighter")
      case .short: String(localized: "dp.cta.short")
      }
    case .setUpWeek: String(localized: "dp.title.setUpWeek")
    case .postWorkoutMeal: String(localized: "dp.cta.meal")
    case .progress: String(localized: "dp.cta.progress")
    // Ngày ốm không có nhiệm vụ "hồi phục" (6.000 bước), chỉ có bữa ăn, nước và giấc ngủ.
    case .recovery where result.reason == .ill: String(localized: "dp.cta.recovery.ill")
    case .recovery: String(localized: "dp.cta.recovery")
    case .nextSession: String(localized: "dp.cta.viewPlan")
    case .logFree: String(localized: "dp.cta.logFree")
    }
  }

  /// Lý do cho người đọc — dùng chung với widget / lời nhắc.
  static func reason(_ r: DailyPlan.Reason) -> String? {
    switch r {
    case .none: return nil
    case .planned: return String(localized: "dp.why.planned")
    case .anotherSession: return String(localized: "dp.why.another")
    case .lowRecovery(let signals):
      let list = signals.map(signal).joined(separator: ", ")
      return String(localized: "dp.why.low \(list)")
    case .returning(let days): return String(localized: "dp.why.returning \(days)")
    case .missedOnce: return String(localized: "dp.why.missedOnce")
    case .freshStart(.pauseEnded, _): return String(localized: "dp.why.fresh.pause")
    case .freshStart(.monthStart, _): return String(localized: "dp.why.fresh.month")
    case .freshStart(.weekStart, _): return String(localized: "dp.why.fresh.week")
    case .proteinLeft(let g): return String(localized: "dp.why.protein \(g)")
    case .trainedToday: return String(localized: "dp.why.trained")
    case .restDay: return String(localized: "dp.why.rest")
    case .ill: return String(localized: "dp.why.ill")
    case .paused(let back): return String(localized: "dp.why.paused \(weekday(back)) \(day(back))")
    case .noSchedule: return String(localized: "dp.why.noSchedule")
    case .nextOn(let date): return String(localized: "dp.why.next \(weekday(date)) \(day(date))")
    case .makeUp(let from): return String(localized: "dp.why.makeUp \(weekday(from))")
    }
  }

  static func signal(_ s: DailyPlan.Signal) -> String {
    switch s {
    case .shortSleep(let m, let t): String(localized: "dp.signal.sleep \(duration(m)) \(duration(t))")
    case .lowHRV(let p): String(localized: "dp.signal.hrv \(p)")
    case .highRestingHR(let b): String(localized: "dp.signal.rhr \(b)")
    case .highSoreness(let score): String(localized: "dp.signal.soreness \(score)")
    }
  }

  static func label(_ a: DailyPlan.Alternative) -> String {
    switch a {
    case .lighter: String(localized: "dp.alt.lighter")
    case .postpone(let to):
      to == today().adding(days: 1)
        ? String(localized: "dp.alt.tomorrow") : String(localized: "dp.alt.postpone \(weekday(to))")
    case .makeRest: String(localized: "dp.alt.rest")
    case .logFree: String(localized: "dp.alt.logFree")
    case .viewSession: String(localized: "dp.alt.viewSession")
    case .viewPlan: String(localized: "dp.alt.viewPlan")
    case .fullSession: String(localized: "dp.alt.fullSession")
    case .keepPlan: String(localized: "dp.alt.keepPlan")
    }
  }

  /// "5 giờ 10" — giờ + phút theo ngôn ngữ của app.
  static func duration(_ minutes: Int) -> String {
    Duration.seconds(minutes * 60).formatted(
      .units(allowed: [.hours, .minutes], width: .abbreviated).locale(.app))
  }

  static func weekday(_ d: LocalDate) -> String {
    [
      String(localized: "onboarding.day.mon"), String(localized: "onboarding.day.tue"),
      String(localized: "onboarding.day.wed"), String(localized: "onboarding.day.thu"),
      String(localized: "onboarding.day.fri"), String(localized: "onboarding.day.sat"),
      String(localized: "onboarding.day.sun"),
    ][WorkoutPlanning.routineIndex(d)]
  }

  /// Tên thứ một chữ ("M", "W"; tiếng Việt vẫn "T2"), cho cột hẹp ở chữ cỡ trợ năng.
  static func narrowWeekday(_ d: LocalDate) -> String {
    [
      String(localized: "weekday.narrow.mon"), String(localized: "weekday.narrow.tue"),
      String(localized: "weekday.narrow.wed"), String(localized: "weekday.narrow.thu"),
      String(localized: "weekday.narrow.fri"), String(localized: "weekday.narrow.sat"),
      String(localized: "weekday.narrow.sun"),
    ][WorkoutPlanning.routineIndex(d)]
  }

  static func day(_ d: LocalDate) -> String {
    // Nửa đêm UTC của ngày ấy, định dạng theo UTC — không lệch ngày theo múi giờ máy.
    let utc = Date(timeIntervalSince1970: TimeInterval(d.daysSinceEpoch) * 86_400)
    var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
    style.timeZone = TimeZone(identifier: "UTC")!
    return utc.formatted(style)
  }

  static func today() -> LocalDate { LocalDate(SystemWallClock().nowMillis(), in: .current) }
}

/// "Tuần của Koa" (GĐ1): bảy ngày theo lịch đã áp — đã tập, có buổi, nghỉ, hôm nay.
/// Chỉ "đã tập" khi có buổi ghi thật (Kiệt 21/10), không dựa vào việc mở màn.
struct TodayWeekStrip: View {
  struct Day: Hashable {
    let date: LocalDate
    let trained: Bool
    let planned: Bool
    let rest: Bool
  }

  let days: [Day]
  let today: LocalDate
  /// Đích tuần (`KoaGains.Week.target`); `nil` = chưa có lịch.
  let target: Int?
  /// Dòng "Tuần của Koa · x/y" phía trên (thẻ ở phòng Koa đã có tiêu đề riêng).
  var showsHeader = true
  /// Cỡ chữ lớn theo Dynamic Type, ở cỡ mặc định đúng như cũ (11 / 10,5 pt). Kiểm accessibility
  /// 03/11 (#795 đợt 2b): "Dynamic Type font sizes are unsupported" cho "KOA'S WEEK" và tên thứ.
  @ScaledMetric(relativeTo: .caption2) private var headerSize: CGFloat = 11
  @ScaledMetric(relativeTo: .caption2) private var daySize: CGFloat = 10.5
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if showsHeader {
        // Chữ lớn: tiêu đề và số buổi không vừa một hàng thì xếp dọc, không cắt chữ.
        ViewThatFits(in: .horizontal) {
          HStack {
            Text("dp.week")
            Spacer()
            count
          }
          VStack(alignment: .leading, spacing: 2) {
            Text("dp.week")
            count
          }
        }
        .font(.system(size: headerSize, weight: .semibold))
        .tracking(0.6)
        .textCase(.uppercase)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      HStack(spacing: 4) {
        ForEach(days, id: \.self) { d in
          VStack(spacing: 4) {
            // Bảy cột chia đều bề ngang: chữ lớn thì thu nhỏ vừa ô thay vì cắt "We…". Chữ cỡ trợ
            // năng thì tên thứ một chữ: ở thẻ Tiến bộ (cột ~43 pt) "Mon" / "Wed" thu 60% vẫn không
            // vừa, bộ kiểm a11y báo "Text clipped" (04/11). VoiceOver vẫn đọc tên đủ.
            Text(verbatim: typeSize.isAccessibilitySize ? TodayPlanHero.narrowWeekday(d.date) : TodayPlanHero.weekday(d.date))
              .font(.system(size: daySize, weight: .semibold))
              .lineLimit(1)
              .minimumScaleFactor(0.6)
              .foregroundStyle(DS.Color.foreground.swiftUI)
            dot(d)
          }
          .frame(maxWidth: .infinity, minHeight: 44)
          .background(DS.Color.secondary.swiftUI.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          .overlay {
            if d.date == today {
              RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.Color.primary.swiftUI, lineWidth: 1.5)
            }
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Text(verbatim: WorkoutsHomeView.longWeekday(d.date)))
          .accessibilityValue(Text(verbatim: state(d)))
        }
      }
    }
  }

  @ViewBuilder private var count: some View {
    if let target {
      Text(String(localized: "dp.week.count \(days.filter(\.trained).count) \(target)"))
    } else {
      Text("dp.week.none")
    }
  }

  private func dot(_ d: Day) -> some View { Self.marker(trained: d.trained, planned: d.planned) }

  /// Ký hiệu một ngày — dùng chung cho dải và cho chú thích ở thẻ Tuần của Koa.
  @ViewBuilder static func marker(trained: Bool, planned: Bool) -> some View {
    if trained {
      // Ngày đã tập: hồng của Tập luyện ở mọi nơi (23/12: chỗ xanh lá, chỗ vàng, chỗ hồng).
      Circle().fill(DS.Color.metricRose.swiftUI).frame(width: 8, height: 8)
    } else if planned {
      Circle().stroke(DS.Color.foreground.swiftUI, lineWidth: 1.5).frame(width: 8, height: 8)
    } else {
      Circle().stroke(DS.Color.mutedForeground.swiftUI.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
        .frame(width: 8, height: 8)
    }
  }

  /// VoiceOver: dải này là bảy NGÀY, nên không dùng chữ của riêng hôm nay (22/12: ngày nào cũng đọc "Hôm nay" /
  /// "Đã tập hôm nay").
  private func state(_ d: Day) -> String {
    let what =
      d.trained ? String(localized: "week.mark.done")
      : d.planned ? String(localized: d.date < today ? "wp.status.missed" : "week.mark.planned")
      : d.rest ? String(localized: "week.mark.rest") : String(localized: "today.status.unplanned")
    return d.date == today ? String(localized: "today.status.todo") + ", " + what : what
  }

}

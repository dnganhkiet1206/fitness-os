// Màn tóm tắt sau buổi tập — C sở hữu UI (#248, #279).
//
// SEAM cho A (#279): nhận `WorkoutSummary` THẬT do
// `WorkoutSessionController.finish()` trả về, KHÔNG tự tính lại từ
// `[PlannedSet] + DayProgress`.
//  - Số trên màn (volume, số set, số bài) = đúng `volume_load` gửi lên
//    server (Int, đã bỏ khởi động) — lấy từ `summary`, không gọi
//    `WorkoutMath` trong View (lệch làm tròn với `Math.round` baseline).
//  - Danh sách chi tiết lấy từ `sets` (A8 dựng từ bản ghi đã chốt).
//  - Fixture độc lập cho Preview (không cần controller thật).
#if canImport(SwiftUI)
import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Một set đã làm, để hiển thị — A8 (#272) dựng từ bản ghi đã chốt.
public struct SummarySet: Hashable, Sendable {
  public let exerciseName: String
  public let weightKg: Double?
  public let reps: Int
  public let durationSec: Int?
  public let warmup: Bool

  public init(
    exerciseName: String,
    weightKg: Double? = nil,
    reps: Int,
    durationSec: Int? = nil,
    warmup: Bool = false
  ) {
    self.exerciseName = exerciseName
    self.weightKg = weightKg
    self.reps = reps
    self.durationSec = durationSec
    self.warmup = warmup
  }
}

public struct WorkoutSummaryView: View {
  /// Tổng hợp thật từ `finish()` — số trên màn = số lên server.
  let summary: WorkoutSummary
  /// Chi tiết từng set đã làm (kể cả khởi động, hiện mờ).
  let sets: [SummarySet]
  /// Về Today — A8 nối navigation thật (#305).
  var onDone: (() -> Void)?
  /// Chấm gắng sức cả buổi (Kiệt duyệt mock 20/12): chỉ có khi buổi chưa có RPE người dùng tự ghi
  /// (`WorkoutSessionController.needsEffortRating`); `nil` = không hỏi. Trả `true` khi đã ghi.
  var rateEffort: ((Int) async -> Bool)? = nil
  /// Đơn vị tạ của tài khoản (#527 1.9-A) — số lưu vẫn là kg.
  @Environment(\.weightUnit) private var unit
  /// Gains của Koa (#527 đợt 1): lịch sử tập đã đọc ở Hôm nay.
  @Environment(AppServices.self) private var services: AppServices?
  /// Phân tích bài tập — buổi này có tăng tải so với lần trước không (#527 phần 4).
  @Environment(WorkoutFlow.self) private var flow: WorkoutFlow?
  @Environment(\.locale) private var locale
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Bài đang mở danh sách set (17/12: set nằm trong thẻ, chạm bài để xem).
  @State private var expanded: Set<String> = []
  /// Mức vừa chấm (đã ghi xong) / đang ghi.
  @State private var rated: Int?
  @State private var rating: Int?
  /// Cú chạm "bỏ qua" cảnh Koa đúng lúc cảnh hết từng rơi trúng nút của trang này: đợi trang trượt lên xong mới nhận chạm.
  @State private var takesTaps = false

  public init(
    summary: WorkoutSummary,
    sets: [SummarySet],
    onDone: (() -> Void)? = nil,
    rateEffort: ((Int) async -> Bool)? = nil
  ) {
    self.summary = summary
    self.sets = sets
    self.onDone = onDone
    self.rateEffort = rateEffort
  }

  /// Buổi đã gửi `gains_earned` trong lần mở app này.
  @MainActor private static var reported: Set<Int64> = []
  /// Chữ thật cho cảnh xong buổi: tên buổi, ba ô số của buổi (khối lượng theo đơn vị tài khoản), Gains vừa nhận.
  /// Không có thời lượng buổi trong `WorkoutSummary`, nên ô "thời gian" của mock thành số bài.
  static func reactionContent(
    _ summary: WorkoutSummary, story: KoaFinishStory = .usual, best: String? = nil, gains: GainsGain?, unit: WeightUnit,
    locale: Locale
  ) -> KoaReaction.Content
  {
    let lang = AppPreferences.Lang(rawValue: String(locale.identifier.prefix(2))) ?? .vi
    let g = gains.flatMap { g -> KoaReaction.Content.Gains? in
      guard !g.repeatSession, !g.overtrained, g.delta > 0 else { return nil }
      // mốc kế là bậc kế trong hạng (10/11), không còn là hạng kế cách nhiều tuần
      let tier = KoaGains.tier(g.after.points)
      let sub = String(localized: "koa.gains.toRank \(tier.remaining) \(KoaTierText.nextName(tier, lang: lang))")
      return .init(title: String(localized: "koa.reaction.gains \(g.delta)"), subtitle: sub)
    }
    let line = headline(story, best: best, gains: gains, lang: lang)
    return KoaReaction.Content(
      title: line.title, subtitle: line.subtitle ?? WorkoutHistoryView.fullName(summary.templateName),
      stats: [
        .init(value: Double(unit.volume(Double(summary.volumeKg))), unit: unit.label,
              label: String(localized: "koa.reaction.volume")),
        .init(value: Double(summary.completedSets), unit: "", label: String(localized: "koa.reaction.sets")),
        .init(value: Double(summary.exerciseCount), unit: "", label: String(localized: "koa.reaction.exercises")),
      ],
      gains: g)
  }

  /// Tiêu đề theo chuyện lớn nhất của buổi; dòng phụ `nil` thì cảnh ghi tên buổi.
  private static func headline(_ story: KoaFinishStory, best: String?, gains: GainsGain?, lang: AppPreferences.Lang)
    -> (title: String, subtitle: String?)
  {
    switch story {
    case .rankUp:
      let rank = gains.map { MascotRules.ranks[min($0.after.rank, MascotRules.ranks.count - 1)].name(lang) }
      return (String(localized: "koa.finish.rankUp"), rank)
    case .first: return (String(localized: "koa.finish.first"), nil)
    case .fullWeek: return (String(localized: "koa.finish.fullWeek"), String(localized: "koa.finish.fullWeek.sub"))
    case .record: return (String(localized: "koa.reaction.record"), best)
    case .tierUp: return (String(localized: "koa.finish.tierUp"), gains.map { KoaTierText.name(KoaGains.tier($0.after.points), lang: lang) })
    case .comeback: return (String(localized: "koa.finish.comeback"), best)
    case .usual: return (String(localized: "koa.reaction.done"), best)
    }
  }

  /// Chuyện của buổi, từ đúng các phép tính màn tổng kết dùng. Buổi ghi bù của ngày cũ chỉ có thể là kỷ lục.
  static func story(_ summary: WorkoutSummary, gains: GainsGain?, history: AppServices.GainsHistory?) -> KoaFinishStory {
    var f = KoaFinishStory.Facts()
    f.record = summary.prDetected
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    if let g = gains, !g.repeatSession, LocalDate(summary.dateTime, in: .current) == today {
      f.record = f.record || g.pr
      f.rankUp = g.after.rank > g.before.rank
      f.first = history?.days.contains { $0.date != today } == false
      f.fullWeek = g.fullWeek
      f.tierUp = g.tierUp != nil
      f.comeback = g.comeback
    }
    return .pick(f)
  }

  /// "Squat · 82,5 kg × 5 · +2,5 kg": bài tiến bộ rõ nhất so với lần trước; không có bài nào hơn thì `nil`.
  static func best(_ sets: [SummarySet], since: EpochMillis, insights: InsightBook?, unit: WeightUnit, locale: Locale)
    -> String?
  {
    guard let insights, insights.loaded else { return nil }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    let items = Dictionary(grouping: sets, by: \.exerciseName).compactMap { name, rows in
      ExerciseCompare.session(
        name: name,
        sets: rows.filter { !$0.warmup }.map { .init(kg: $0.weightKg ?? 0, reps: $0.reps, seconds: $0.durationSec) },
        date: today, previous: insights.history(for: name), since: since)
    }
    guard let top = ExerciseCompare.headline(items.sorted { $0.name < $1.name }) else { return nil }
    let text = ExerciseCompareText(unit: unit, locale: locale)
    return "\(top.name) · \(text.value(top.last, top.metric)) · \(text.chip(top.delta))"
  }

  /// Phần Gains của buổi hôm nay: lịch sử KHÔNG có hôm nay → có hôm nay (không
  /// đếm trùng dù Hôm nay đã đọc lại lịch sử gồm buổi này).
  struct GainsGain {
    let before: KoaGains.State
    let after: KoaGains.State
    let planned: Bool
    let pr: Bool
    let overload: Bool
    let fullWeek: Bool
    /// Buổi theo lịch đầu tiên sau đúng một buổi lỡ (+3, Kiệt 18/12).
    var comeback = false
    /// Ngày tập liền thứ mấy (gồm hôm nay); quá `maxActiveStreak` thì buổi không có Gains.
    let streak: Int
    /// Hôm nay đã có buổi trước: buổi này không có thưởng.
    var repeatSession = false
    /// Buổi này làm Koa lên một bậc trong cùng hạng: bậc mới và chặng dẫn tới nó (10/11).
    var tierUp: KoaJourney.Step?
    var overtrained: Bool { streak > KoaGains.maxActiveStreak }
    var delta: Int { after.points - before.points }
    var raw: Int {
      (planned ? KoaGains.plannedSession : KoaGains.offPlanSession) + (pr ? KoaGains.personalRecord : 0)
        + (overload ? KoaGains.overload : 0) + (fullWeek ? KoaGains.fullWeek : 0)
        + (comeback ? KoaGains.comebackAfterMiss : 0)
    }
  }

  private var gains: GainsGain? { Self.gains(summary, services: services, flow: flow) }

  static func gains(_ summary: WorkoutSummary, services: AppServices?, flow: WorkoutFlow?) -> GainsGain? {
    guard let h = services?.koaGainsHistory else { return nil }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    if KoaGains.hasEarlierSession(h.days, on: today, before: summary.dateTime) {
      let state = KoaGains.compute(h.days, week: h.week, today: today)
      return GainsGain(
        before: state, after: state, planned: false, pr: false, overload: false, fullWeek: false, streak: 0,
        repeatSession: true)
    }
    let past = h.days.filter { $0.date != today }
    let todayPR = summary.prDetected || h.days.contains { $0.date == today && $0.personalRecord }
    let todayOverload = h.days.contains { $0.date == today && $0.overload }
      || (flow?.insights).map { OverloadQuest.achieved(on: today, $0.performances) } ?? false
    let todayDay = KoaGains.Day(date: today, personalRecord: todayPR, overload: todayOverload)
    let before = KoaGains.compute(past, week: h.week, today: today)
    let after = KoaGains.compute(past + [todayDay], week: h.week, today: today)
    // từng phần đọc từ chính phép tính Gains: tính cả ngày đổi lịch và loại buổi
    let b = KoaGains.breakdown(past + [todayDay], week: h.week, on: today) ?? .init()
    var gain = GainsGain(
      before: before, after: after, planned: b.planned, pr: b.personalRecord, overload: b.overload,
      fullWeek: b.fullWeek, streak: b.streak)
    gain.comeback = b.comeback
    gain.tierUp = tierUp(past + [todayDay], week: h.week, today: today, before: before, after: after)
    return gain
  }

  /// Bậc mới của hôm nay khi buổi này vượt mốc bậc mà không lên hạng (lên hạng đã có khoảnh khắc lớn).
  static func tierUp(
    _ days: [KoaGains.Day], week: KoaGains.Week, today: LocalDate, before: KoaGains.State, after: KoaGains.State
  ) -> KoaJourney.Step? {
    let now = KoaGains.tier(after.points)
    guard now.rank == before.rank, now.step > KoaGains.tier(before.points).step else { return nil }
    return KoaJourney.steps(days, week: week, today: today).last { $0.step == now.step && $0.date == today }
  }

  /// "Buổi này nặng cỡ nào?" — một chạm 5…10, để tải tập và độ hồi phục tính được buổi này.
  /// Chấm xong thẻ còn một dòng xác nhận, chạm mức khác để đổi.
  private func effortCard(_ rate: @escaping (Int) async -> Bool) -> some View {
    // Màu của tập luyện (cùng màu ô Buổi tập ở Hôm nay) — chọn mức là việc của buổi tập.
    let accent = MascotRoomView.signalColor(.workout)
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      VStack(alignment: .leading, spacing: 2) {
        Text(String(localized: "summary.effort.title"))
          .font(DS.TextStyle.headline)
          .accessibilityAddTraits(.isHeader)
        Text(rated.map { String(localized: "summary.effort.saved \($0)") } ?? String(localized: "summary.effort.why"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      HStack(spacing: 6) {
        ForEach(5...10, id: \.self) { v in
          let on = (rating ?? rated) == v
          Button {
            guard rating == nil else { return }
            rating = v
            Task {
              if await rate(v) { rated = v }
              rating = nil
            }
          } label: {
            Text(verbatim: "\(v)").choiceChip(on: on, tint: accent, fills: true)
          }
          .buttonStyle(TodayPressStyle(scale: 0.95))
          .accessibilityLabel(Text(String(localized: "summary.effort.a11y \(v)")))
          .accessibilityAddTraits(on ? .isSelected : [])
          .accessibilityIdentifier("summary.effort.\(v)")
        }
      }
      .dsHaptic(.selection, trigger: rated)
      HStack {
        Text(String(localized: "summary.effort.low"))
        Spacer()
        Text(String(localized: "summary.effort.high"))
      }
      .font(DS.TextStyle.caption)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .padding(DS.Spacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .dsCard()
  }

  private func gainsCard(_ g: GainsGain) -> some View {
    KoaGainsCard(g: g)
      .onAppear {
        // một lần mỗi buổi: thẻ hiện lại khi cuộn hay quay về thì không đếm thêm
        guard Self.reported.insert(summary.dateTime.millis).inserted else { return }
        Telemetry.capture(
          .gainsEarned,
          [
            "delta": String(g.delta), "planned": String(g.planned), "pr": String(g.pr),
            "rank_up": String(g.after.rank > g.before.rank), "tier_up": String(g.tierUp != nil),
          ])
      }
  }

  private var exerciseGroups: [(name: String, rows: [SummarySet])] {
    var order: [String] = []
    var groups: [String: [SummarySet]] = [:]
    for s in sets {
      if groups[s.exerciseName] == nil { order.append(s.exerciseName) }
      groups[s.exerciseName, default: []].append(s)
    }
    return order.map { (name: $0, rows: groups[$0] ?? []) }
  }

  public var body: some View {
    ScrollView {
      VStack(spacing: DS.Spacing.md) {
        if let gains { gainsCard(gains) }
        if let rateEffort { effortCard(rateEffort) }
        // 17/12 (Kiệt, gọn màn): MỘT thẻ cho mọi bài — so với lần trước, chạm một bài thì mở các set
        // của bài ấy. ~~Thẻ "Kỷ lục cá nhân" riêng~~ thành dòng 🏆 trong thẻ; ~~dòng đồng hồ + dòng số
        // của buổi~~ thành một dòng phụ; ~~danh sách mọi set của mọi bài bên dưới~~ bỏ (trùng thẻ).
        if sets.isEmpty {
          // Empty: chưa có set nào (#305).
          DSEmptyState(
            systemImage: "list.bullet.clipboard",
            title: String(localized: "summary.empty.title"),
            message: String(localized: "summary.empty.message")
          )
        } else {
          exercisesCard(compare)
        }
        statsLine

        if !sets.isEmpty { shareButton }
      }
      .padding(DS.Spacing.md)
    }
    // Việc chính luôn thấy, không phải cuộn (23/12: trước nằm cuối trang, bị cắt ở đáy).
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if let onDone {
        DSButton(String(localized: "summary.backToToday"), style: .primary, action: onDone)
          .accessibilityIdentifier("summary.backToToday")
          .padding(.horizontal, DS.Spacing.md)
          .padding(.top, DS.Spacing.sm)
          .barBottomRoom()
          .ascndBottomBar()
      }
    }
    .allowsHitTesting(takesTaps)
    .onAppear {
      guard !takesTaps else { return }
      Task {
        try? await Task.sleep(for: .milliseconds(700))
        takesTaps = true
      }
    }
    .navigationTitle(Text(verbatim: WorkoutHistoryView.fullName(summary.templateName)))
    .navigationBarTitleDisplayMode(.inline)
    .ascndPage()
    .loadTask { await services?.ensureKoaGainsHistory() }

  }

  /// Buổi vừa xong là bản nhẹ có chủ đích của buổi trong lịch hôm nay (tuần nhẹ / "Tập nhẹ hơn"):
  /// tạ giảm là theo kế hoạch, chip ghi "Buổi nhẹ" thay vì màu lùi sức (Kiệt 24/11).
  /// Chỉ buổi CỦA HÔM NAY (Devin #1014): ghi bù buổi thứ Hai cùng tên mẫu từ Kế hoạch tuần dùng
  /// bảng thường, không được mượn lựa chọn nhẹ của hôm nay.
  private var lightSession: Bool {
    guard let today = flow?.today, today.lighterToday,
      LocalDate(summary.dateTime, in: .current) == today.today
    else { return false }
    return today.plan?.template?.name == summary.templateName
  }

  /// Mỗi bài của buổi so với các buổi trước (`ExerciseCompare.session`); `nil` khi phân tích
  /// bài tập chưa tải.
  private var compare: [ExerciseCompare.Item]? {
    guard let insights = flow?.insights, insights.loaded else { return nil }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    let items = exerciseGroups.compactMap { g in
      ExerciseCompare.session(
        name: g.name,
        sets: g.rows.filter { !$0.warmup }.map { .init(kg: $0.weightKg ?? 0, reps: $0.reps, seconds: $0.durationSec) },
        date: today, previous: insights.history(for: g.name), since: summary.dateTime)
    }
    return items.isEmpty ? nil : items
  }

  /// Mỗi bài một hàng: số lần này, so với lần trước (khi phân tích bài tập đã tải). Chạm một hàng
  /// thì mở các set của bài ấy (khởi động mờ). Kỷ lục cá nhân là một dòng 🏆 ở đầu thẻ.
  private func exercisesCard(_ items: [ExerciseCompare.Item]?) -> some View {
    let text = ExerciseCompareText(unit: unit, locale: locale)
    let byName = Dictionary((items ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      if let items {
        // Koa của trang đứng ở thẻ Gains phía trên (22/12: một màn một Koa).
        Text(verbatim: koaLine(items, text))
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      if summary.prDetected {
        Label {
          Text(String(localized: "summary.pr")).font(DS.TextStyle.headline)
        } icon: {
          Image(systemName: "trophy.fill").foregroundStyle(DS.Color.readinessYellow.swiftUI)
        }
        .foregroundStyle(DS.Color.foreground.swiftUI)
      }
      Text(items == nil ? LocalizedStringKey("summary.sets.title") : LocalizedStringKey("summary.compare.title"))
        .groupTitle()
      ForEach(exerciseGroups, id: \.name) { group in
        exerciseRow(group, item: byName[group.name], text: text)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Spacing.md)
    .todayCard()
    .accessibilityIdentifier("summary.compare")
  }

  private func exerciseRow(
    _ group: (name: String, rows: [SummarySet]), item: ExerciseCompare.Item?, text: ExerciseCompareText
  ) -> some View {
    let open = expanded.contains(group.name)
    return VStack(alignment: .leading, spacing: 6) {
      Button {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
          if open { expanded.remove(group.name) } else { expanded.insert(group.name) }
        }
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: group.name).font(DS.TextStyle.body.weight(.semibold))
            Text(verbatim: item.map(text.previousLine) ?? setCountLine(group.rows))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Spacer(minLength: DS.Spacing.sm)
          if let item {
            VStack(alignment: .trailing, spacing: 4) {
              Text(verbatim: text.value(item.last, item.metric))
                .font(DS.TextStyle.body.weight(.bold))
                .monospacedDigit()
              ExerciseDeltaChip(delta: item.delta, text: text, light: lightSession)
            }
          }
          Image(systemName: "chevron.down")
            .font(.caption.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .rotationEffect(.degrees(open ? 180 : 0))
            .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .accessibilityElement(children: .combine)
      .accessibilityHint(Text(open ? LocalizedStringKey("summary.sets.hide") : LocalizedStringKey("summary.sets.show")))
      .accessibilityIdentifier(item.map { "summary.compare.\($0.key)" } ?? "summary.exercise")
      if open {
        ForEach(Array(group.rows.enumerated()), id: \.offset) { _, s in
          HStack {
            Text(setLabel(s))
              .font(DS.TextStyle.body.monospacedDigit())
              .foregroundStyle(DS.Color.foreground.swiftUI)
            Spacer()
            if s.warmup {
              Text(String(localized: "summary.warmup"))
                .font(DS.TextStyle.caption)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
          }
          .padding(.leading, DS.Spacing.sm)
          .opacity(s.warmup ? 0.5 : 1)
          .accessibilityElement(children: .combine)
          // Dữ liệu ghép, không phải câu dịch: `verbatim`, không tra xcstrings bằng khoá "%@, %@".
          .accessibilityLabel(Text(verbatim: "\(group.name), \(setLabel(s))"))
        }
      }
    }
  }

  /// "3 set" — dòng phụ của bài khi chưa có so sánh (không tính khởi động).
  private func setCountLine(_ rows: [SummarySet]) -> String {
    CountText.sets(rows.filter { !$0.warmup }.count)
  }

  /// "⏱ 44:01 · 14.610 kg · 24 hiệp · 8 bài" — một dòng phụ; đồng hồ chỉ khi đo được trên máy này (12/11).
  private var statsLine: some View {
    let stats = String(
      format: String(localized: "summary.stats.line"),
      unit.volume(Double(summary.volumeKg)).formatted(.number.locale(.app)), unit.label, summary.completedSets,
      summary.exerciseCount)
    let duration = summary.durationSec.flatMap { $0 > 0 ? $0 : nil }
    var a11y = String(
      format: String(localized: "summary.stats.accessibility"),
      unit.volume(Double(summary.volumeKg)), unit.label, summary.completedSets, summary.exerciseCount)
    if let duration { a11y = String(localized: "summary.duration \(WorkoutClock.spoken(duration))") + ", " + a11y }
    return HStack(spacing: 6) {
      if let duration {
        Image(systemName: "stopwatch").accessibilityHidden(true)
        Text(verbatim: WorkoutClock.format(duration) + " · " + stats)
      } else {
        Text(verbatim: stats)
      }
    }
    .font(DS.TextStyle.footnote.monospacedDigit())
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: a11y))
  }

  /// Câu của Koa: điều đáng nói nhất của buổi, bằng chính con số của bài ấy.
  private func koaLine(_ items: [ExerciseCompare.Item], _ text: ExerciseCompareText) -> String {
    if let top = ExerciseCompare.headline(items) {
      switch top.delta {
      case .weight: return String(localized: "summary.koa.weight \(top.name) \(text.chip(top.delta))")
      case .reps(1): return String(localized: "summary.koa.reps.one \(top.name)")
      case .reps(let n): return String(localized: "summary.koa.reps \(top.name) \(n)")
      default: return String(localized: "summary.koa.time \(top.name)")
      }
    }
    if items.allSatisfy({ $0.delta == .first }) { return String(localized: "summary.koa.first") }
    if let held = items.first(where: { $0.delta == .same }), let next = ExerciseCompare.next(held) {
      return String(localized: "summary.koa.held \(held.name) \(text.next(next))")
    }
    return String(localized: "summary.koa.steady")
  }

  /// Gửi buổi tập thành ảnh qua bảng chia sẻ của iOS.
  private var shareButton: some View {
    let card = shareCard
    let image = SessionShareImage { card }
    return ShareLink(
      item: image, preview: SharePreview(Text(verbatim: card.title), image: image)
    ) {
      Label("summary.share", systemImage: "square.and.arrow.up")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(DS.Color.foreground.swiftUI.opacity(0.08), in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .padding(.top, DS.Spacing.sm)
    .accessibilityIdentifier("summary.share")
  }

  private var shareCard: SessionShareCard {
    let shown = exerciseGroups.compactMap { g -> SessionShareCard.Line? in
      let work = g.rows.filter { !$0.warmup }
      let best = work.max { ($0.weightKg ?? 0, $0.reps, $0.durationSec ?? 0) < ($1.weightKg ?? 0, $1.reps, $1.durationSec ?? 0) }
      return best.map { .init(name: g.name, best: setLabel($0)) }
    }
    var stats = [SessionShareCard.Stat]()
    if let d = summary.durationSec, d > 0 {
      stats.append(.init(value: WorkoutClock.format(d), label: String(localized: "share.time")))
    }
    if summary.volumeKg > 0 {
      stats.append(.init(
        value: "\(unit.volume(Double(summary.volumeKg)).formatted(.number.locale(.app))) \(unit.label)",
        label: String(localized: "koa.reaction.volume")))
    }
    stats.append(.init(value: "\(summary.completedSets)", label: String(localized: "koa.reaction.sets")))
    return SessionShareCard(
      title: WorkoutHistoryView.fullName(summary.templateName),
      date: Date(timeIntervalSince1970: TimeInterval(summary.dateTime.millis) / 1000), stats: stats,
      lines: Array(shown.prefix(6)), more: max(0, shown.count - 6), record: summary.prDetected)
  }

  private func setLabel(_ s: SummarySet) -> String {
    if let secs = s.durationSec, secs > 0 {
      return "\(secs)s"
    }
    if let w = s.weightKg, w > 0 {
      // Một chữ số lẻ theo đơn vị (RN `displayWeight`), dấu thập phân của máy.
      return "\(unit.localizedLoad(w) ?? "") × \(s.reps)"
    }
    // Không tạ: "10 reps" như dòng "Set vừa xong" của màn tập — trước đây
    // là "× 10", dấu nhân không có vế trước (audit vòng 4, 26/10).
    return s.reps == 1 ? String(localized: "xi.reps.one") : String(localized: "xi.reps.other \(s.reps)")
  }
}

// MARK: - Fixture độc lập (không cần controller thật)

extension WorkoutSummaryView {
  static let sampleSummary = WorkoutSummary(
    sessionId: "preview-1",
    dateTime: EpochMillis(1_728_000_000_000),
    templateName: "Ngực – Vai – Tay",
    completedSets: 4,
    warmupSets: 1,
    holdSets: 1,
    exerciseCount: 2,
    volumeKg: 1340,
    sessionRpe: 8,
    prDetected: false
  )

  /// Fixture có PR (#305).
  static let prSummary = WorkoutSummary(
    sessionId: "preview-pr",
    dateTime: EpochMillis(1_728_000_000_000),
    templateName: "Ngực – Vai – Tay",
    completedSets: 5,
    warmupSets: 1,
    holdSets: 0,
    exerciseCount: 2,
    volumeKg: 1520,
    sessionRpe: 9,
    prDetected: true
  )

  /// Fixture rỗng (#305).
  static let emptySummary = WorkoutSummary(
    sessionId: "preview-empty",
    dateTime: EpochMillis(1_728_000_000_000),
    templateName: "Ngực – Vai – Tay",
    completedSets: 0,
    warmupSets: 0,
    holdSets: 0,
    exerciseCount: 0,
    volumeKg: 0,
    sessionRpe: 0,
    prDetected: false
  )

  static let sampleSets: [SummarySet] = [
    SummarySet(exerciseName: "Bench Press", weightKg: 40, reps: 8, warmup: true),
    SummarySet(exerciseName: "Bench Press", weightKg: 60, reps: 8),
    SummarySet(exerciseName: "Bench Press", weightKg: 60, reps: 8),
    SummarySet(exerciseName: "Bench Press", weightKg: 62.5, reps: 6),
    SummarySet(exerciseName: "Plank", reps: 0, durationSec: 45),
  ]
}

#Preview("Light") {
  NavigationStack {
    WorkoutSummaryView(summary: WorkoutSummaryView.sampleSummary, sets: WorkoutSummaryView.sampleSets)
  }
  .preferredColorScheme(.light)
}

#Preview("Dark") {
  NavigationStack {
    WorkoutSummaryView(summary: WorkoutSummaryView.sampleSummary, sets: WorkoutSummaryView.sampleSets)
  }
  .preferredColorScheme(.dark)
}

#Preview("PR detected") {
  NavigationStack {
    WorkoutSummaryView(summary: WorkoutSummaryView.prSummary, sets: WorkoutSummaryView.sampleSets) {}
  }
  .preferredColorScheme(.light)
}

#Preview("Empty") {
  NavigationStack {
    WorkoutSummaryView(summary: WorkoutSummaryView.emptySummary, sets: []) {}
  }
  .preferredColorScheme(.light)
}

#Preview("Dynamic Type XXL") {
  NavigationStack {
    WorkoutSummaryView(summary: WorkoutSummaryView.sampleSummary, sets: WorkoutSummaryView.sampleSets) {}
  }
  .dynamicTypeSize(.accessibility3)
}
/// Thẻ Gains của màn tổng kết buổi tập (#527 đợt 1), tách khỏi `WorkoutSummaryView` để snapshot
/// test dựng thẳng (#795). Đo lường `gains_earned` ở lại màn tổng kết.
struct KoaGainsCard: View {
  let g: WorkoutSummaryView.GainsGain
  @Environment(\.locale) private var locale
  /// 22 pt ở cỡ chữ mặc định, lớn theo Dynamic Type (#795: ảnh chữ lớn cho thấy tiêu đề đứng yên).
  @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 22

  var body: some View {
    let lang = AppPreferences.Lang(rawValue: String(locale.identifier.prefix(2))) ?? .vi
    let rankUp = g.after.rank > g.before.rank
    let rank = MascotRules.ranks[min(g.after.rank, MascotRules.ranks.count - 1)]
    let tier = KoaGains.tier(g.after.points)
    // lên bậc trong hạng: khoảnh khắc nhỏ, không che lý do buổi không có Gains
    let tierUp = g.repeatSession || g.overtrained || rankUp ? nil : g.tierUp
    DSCard {
      // xong buổi (05/11, Kiệt): lên hạng thì hét chiến thắng, còn lại vừa thở vừa vui. 22/12: Koa đứng cạnh con số.
      KoaHero(spot: rankUp ? .summaryRankUp : .summary, size: 124, build: g.after.rank) {
        Text(
          g.repeatSession
            ? String(localized: "koa.gains.second")
            : g.overtrained
            ? String(localized: "koa.gains.restNeeded \(g.streak)")
            : rankUp
              ? String(localized: "koa.gains.newRank \(rank.name(lang))")
              : tierUp != nil
                ? String(localized: "koa.tier.reached \(KoaTierText.name(tier, lang: lang))")
                : String(localized: "koa.gains.pump \(g.delta)")
        )
        .font(.system(size: titleSize, weight: .heavy))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
        if tierUp != nil { KoaTierPips(tier: tier, highlightNewest: true) }
        // Quá ngày tập liền (29/10, Kiệt): nói vì sao không có Gains thay cho bảng cộng.
        Text(
          verbatim: g.repeatSession
            ? String(localized: "koa.gains.secondWhy")
            : g.overtrained ? String(localized: "koa.gains.restWhy") : parts.joined(separator: " · "))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        if let tierUp {
          Text(verbatim: Self.stretch(tierUp))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        KoaTierBar(tier: tier)
        Text(String(localized: "koa.gains.toRank \(tier.remaining) \(KoaTierText.nextName(tier, lang: lang))"))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// "300 Gains. Từ bậc trước, bạn tập 7 buổi và phá 2 kỷ lục.": số thật của chặng vừa qua.
  static func stretch(_ s: KoaJourney.Step) -> String {
    let sessions = s.sessions == 1 ? String(localized: "koa.count.sessions.one") : String(localized: "koa.count.sessions.other \(s.sessions)")
    guard s.records > 0 else { return String(localized: "koa.tier.stretch \(s.total) \(sessions)") }
    let records = s.records == 1 ? String(localized: "koa.count.records.one") : String(localized: "koa.count.records.other \(s.records)")
    return String(localized: "koa.tier.stretch.records \(s.total) \(sessions) \(records)")
  }

  /// Bảng cộng của buổi: "+10 buổi trong lịch · kỷ lục +4 · …".
  private var parts: [String] {
    var parts: [String] = [
      g.planned
        ? String(localized: "koa.gains.part.planned \(KoaGains.plannedSession)")
        : String(localized: "koa.gains.part.offPlan \(KoaGains.offPlanSession)"),
    ]
    if g.pr { parts.append(String(localized: "koa.gains.part.pr \(KoaGains.personalRecord)")) }
    if g.overload { parts.append(String(localized: "koa.gains.part.overload \(KoaGains.overload)")) }
    if g.fullWeek { parts.append(String(localized: "koa.gains.part.week \(KoaGains.fullWeek)")) }
    if g.comeback { parts.append(String(localized: "koa.gains.part.comeback \(KoaGains.comebackAfterMiss)")) }
    if g.delta > g.raw { parts.append(String(localized: "koa.gains.part.memory")) }
    return parts
  }
}

#endif

#if canImport(SwiftUI)
/// Koa ăn mừng toàn màn hình ngay khi bấm xong buổi, TRƯỚC màn tổng kết (storyboard xong buổi, Kiệt duyệt 07/11).
/// Phủ trên màn tập; hết cảnh hay chạm thì `onEnd` mở màn tổng kết. Số trên cảnh = số của màn tổng kết.
struct WorkoutDoneReaction: View {
  /// Đủ cho trang tổng kết trượt lên hết rồi mới gỡ cảnh.
  static let handover = Duration.milliseconds(900)
  let summary: WorkoutSummary
  var sets: [SummarySet] = []
  let onEnd: () -> Void
  @Environment(\.weightUnit) private var unit
  @Environment(AppServices.self) private var services: AppServices?
  @Environment(WorkoutFlow.self) private var flow: WorkoutFlow?
  @Environment(\.locale) private var locale
  /// Chọn MỘT lần lúc mở: số của Gains về muộn thì chữ bổ sung, cảnh không đổi giữa chừng.
  @State private var story: KoaFinishStory?

  var body: some View {
    let gains = WorkoutSummaryView.gains(summary, services: services, flow: flow)
    let told = story ?? WorkoutSummaryView.story(summary, gains: gains, history: services?.koaGainsHistory)
    KoaReactionView(
      scene: told.scene,
      content: WorkoutSummaryView.reactionContent(
        summary, story: told,
        best: WorkoutSummaryView.best(sets, since: summary.dateTime, insights: flow?.insights, unit: unit, locale: locale),
        gains: gains, unit: unit, locale: locale),
      onEnd: onEnd)
      .onAppear {
        guard story == nil else { return }
        story = told
        // Cảnh này đã kể chuyện lên hạng: thẻ lên hạng ở Hôm nay không kể lại (3.3).
        if told == .rankUp, let gains { services?.koaRankTold = gains.after.rank }
      }
      .loadTask { await services?.ensureKoaGainsHistory() }
  }
}
#endif

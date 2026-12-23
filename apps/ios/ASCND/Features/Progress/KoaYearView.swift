import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// "Your year with Koa" (Kiệt approved the direction and D-1...D-7 on 04/12/2026).
/// Numbers are recomputed in `KoaYearRecap`; this file only presents them.
enum KoaYearText {
  static func koaLine(_ recap: KoaYearRecap.Recap) -> String {
    switch KoaYearRecap.line(recap) {
    case .quiet: String(localized: "year.line.quiet")
    case .loggedOnly(let logged): String(localized: "year.line.logged \(logged)")
    case .usual(let days):
      String(localized: "year.line.usual \(KoaMonthText.midSentence(KoaMonthText.weekday(days[0]))) \(KoaMonthText.midSentence(KoaMonthText.weekday(days[1])))")
    case .sessions(let sessions): String(localized: "year.line.sessions \(sessions)")
    }
  }

  static func summary(_ recap: KoaYearRecap.Recap) -> String {
    var parts: [String] = []
    if recap.records > 0 { parts.append(String(localized: "month.records \(recap.records)")) }
    if recap.fullWeeks > 0 { parts.append(String(localized: "month.fullweeks \(recap.fullWeeks)")) }
    if recap.logged > 0 { parts.append(String(localized: "logrhythm.days \(recap.logged)")) }
    return parts.isEmpty ? String(localized: "year.quiet") : parts.joined(separator: " · ")
  }

  static func date(_ date: LocalDate) -> String {
    date.calendarDate.formatted(.dateTime.day().month(.abbreviated).year().locale(.app))
  }

  static func number(_ value: Double, digits: Int = 0) -> String {
    value.formatted(.number.precision(.fractionLength(0...digits)).locale(.app))
  }
}

/// Year card above the month card in Journey (D-1). Hidden for an empty year.
struct KoaYearSection: View {
  let history: AppServices.GainsHistory
  let today: LocalDate
  @ScaledMetric(relativeTo: .title) private var sessionsSize: CGFloat = 26

  var body: some View {
    let recap = KoaYearRecap.recap(
      year: KoaYearRecap.year(on: today), days: history.days, week: history.week, logKinds: history.logKinds, today: today)
    if !recap.quiet {
      NavigationLink {
        KoaYearView(history: history, today: today)
      } label: {
        card(recap)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("journey.year")
    }
  }

  private func card(_ recap: KoaYearRecap.Recap) -> some View {
    HStack(alignment: .center, spacing: DS.Spacing.sm) {
      VStack(alignment: .leading, spacing: 4) {
        Text(String(localized: "year.card.title \(String(recap.year))"))
          .font(DS.TextStyle.caption.weight(.semibold))
          .textCase(.uppercase)
          .tracking(0.8)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Text(String(localized: recap.sessions > 0 ? "year.trainingDays \(recap.sessions)" : "logrhythm.days \(recap.logged)"))
          .font(.system(size: sessionsSize, weight: .bold).monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
        if recap.sessions > 0 {
          Text(verbatim: KoaYearText.summary(recap))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        if recap.isPreview {
          Text(String(localized: "year.preview \(KoaYearText.date(recap.dataAsOf))"))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Spacing.md)
    .contentShape(Rectangle())
    .todayCard()
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
  }
}

/// Full year recap page (`KoaYearRecap.year`). Metric reads fail as a whole rather than showing a partial year.
struct KoaYearView: View {
  let history: AppServices.GainsHistory
  let today: LocalDate
  @Environment(AppServices.self) private var services: AppServices?
  @Environment(\.weightUnit) private var weightUnit
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var book: KoaYearRecapBook?
  @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 22

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        switch book?.phase {
        case .ready(let metrics):
          content(KoaYearRecap.recap(
            year: KoaYearRecap.year(on: today), days: history.days, week: history.week, logKinds: history.logKinds,
            today: today, metrics: metrics))
        case .failed:
          DSErrorView(message: String(localized: "year.loadFailed")) {
            Task { await book?.load() }
          }
          .frame(minHeight: 320)
        case .loading, nil:
          DSLoadingView(message: String(localized: "year.loading"))
            .frame(minHeight: 320)
        }
      }
      .padding(DS.Spacing.md)
    }
    .navigationTitle(Text(String(localized: "year.title \(String(KoaYearRecap.year(on: today)))")))
    .ascndPage()
    .loadTask {
      guard book == nil, let services, let userId = services.session.session?.userId,
        let made = services.makeYearRecap(userId: userId, today: today)
      else { return }
      book = made
      await made.load()
    }
    // Tên bài lập kỷ lục trong "mốc nổi bật": trước đây chỉ có sau khi đã vào phòng Koa.
    .loadTask { await services?.ensureKoaShelf() }
  }

  @ViewBuilder private func content(_ recap: KoaYearRecap.Recap) -> some View {
    if recap.quiet {
      quiet(recap)
    } else {
      hero(recap)
      months(recap)
      stats(recap)
      if recap.sessions > 0, Set(recap.weekdays).count > 1 { weekdays(recap) }
      if let metrics = recap.metrics { metricCards(recap, metrics: metrics) }
      if !recap.highlights.isEmpty { highlights(recap) }
      koa(recap)
    }
  }

  private var rank: Int {
    KoaGains.compute(history.days, week: history.week, today: today).rank
  }

  private func hero(_ recap: KoaYearRecap.Recap) -> some View {
    VStack(spacing: 6) {
      MascotFigureView(
        emotion: recap.loggedOnly ? .idle : .proud, wearsOwn: true, size: 96,
        animated: false, build: rank)
        .accessibilityHidden(true)
      if recap.sessions > 0 {
        Text(String(localized: "year.trainingDays \(recap.sessions)"))
          .font(DS.TextStyle.largeTitle.monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
      } else {
        Text(String(localized: "logrhythm.days \(recap.logged)"))
          .font(DS.TextStyle.largeTitle.monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
      }
      if recap.isPreview {
        Text(String(localized: "year.preview \(KoaYearText.date(recap.dataAsOf))"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      if recap.metrics?.truncated == true {
        Text("year.truncated")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
    .multilineTextAlignment(.center)
    .accessibilityElement(children: .combine)
  }

  private func quiet(_ recap: KoaYearRecap.Recap) -> some View {
    VStack(spacing: DS.Spacing.md) {
      MascotFigureView(emotion: .idle, wearsOwn: true, size: 96, animated: false, build: rank)
        .accessibilityHidden(true)
      Text("year.quiet")
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(DS.Spacing.md)
    .todayCard()
    .accessibilityElement(children: .combine)
  }

  private func months(_ recap: KoaYearRecap.Recap) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("year.months")
        .font(DS.TextStyle.caption.weight(.semibold))
        .textCase(.uppercase)
        .tracking(0.8)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.sm), count: typeSize.isAccessibilitySize ? 2 : 4),
        spacing: DS.Spacing.sm
      ) {
        ForEach(recap.months) { month in
          NavigationLink {
            KoaMonthView(history: history, key: month.key, today: today)
          } label: {
            monthTile(month)
          }
          .buttonStyle(.plain)
        }
      }
      if let first = recap.firstActiveMonth {
        Text(String(localized: "year.firstMonth \(KoaMonthText.monthName(first))"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      // một tháng thì chưa có gì để so "đều nhất"
      if let steadiest = recap.steadiestMonth, recap.months.filter({ $0.sessions > 0 }).count > 1 {
        Text(String(localized: "year.steadiestMonth \(KoaMonthText.monthName(steadiest))"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
  }

  private func monthTile(_ month: KoaYearRecap.Month) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(verbatim: KoaMonthText.monthName(month.key, style: .abbreviated))
        .font(DS.TextStyle.caption.weight(.semibold))
        .textCase(.uppercase)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .lineLimit(1)
      // Tháng chưa có gì (thường là trước khi người dùng có app) chỉ để tên: 11 ô "0 0" đọc như bảng điểm kém (22/12).
      if !month.quiet {
        Label { Text(verbatim: "\(month.sessions)") } icon: { Image(systemName: "dumbbell.fill") }
          .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Label { Text(verbatim: "\(month.logged)") } icon: { Image(systemName: "square.and.pencil") }
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(DS.Spacing.sm)
    .todayCard(radius: DS.Radius.md)
    .opacity(month.quiet ? 0.55 : 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      Text(verbatim: "\(KoaMonthText.monthYear(month.key)): \(String(localized: "year.trainingDays \(month.sessions)")), \(String(localized: "logrhythm.days \(month.logged)"))"))
    .accessibilityAddTraits(.isButton)
  }

  private func stats(_ recap: KoaYearRecap.Recap) -> some View {
    let lang = AppPreferences.Lang(rawValue: AppServices.appLang) ?? .vi
    var tiles: [(String, String)] = [
      (recap.records, String(localized: "month.stat.records")),
      (recap.fullWeeks, String(localized: "month.stat.fullweeks")),
      (recap.logged, String(localized: "month.stat.logged")),
    ].filter { $0.0 > 0 }.map { ("\($0.0)", $0.1) }
    if let up = recap.rankUps.last {
      let name = MascotRules.ranks[min(up, MascotRules.ranks.count - 1)].name(lang)
      tiles.append((name, String(localized: "month.stat.rank")))
    } else if let step = recap.tierUps.last {
      let tier = KoaGains.tier(step: step)
      tiles.append((KoaTierText.name(rank: tier.rank, tier: tier.tier, lang: lang), String(localized: "month.stat.tier")))
    }
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      if !tiles.isEmpty {
        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: DS.Spacing.sm), GridItem(.flexible(), spacing: DS.Spacing.sm)],
          spacing: DS.Spacing.sm
        ) {
          ForEach(tiles, id: \.1) { value, label in
            VStack(alignment: .leading, spacing: 2) {
              Text(verbatim: value)
                .font(DS.TextStyle.title.monospacedDigit())
                .foregroundStyle(DS.Color.foreground.swiftUI)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
              Text(verbatim: label)
                .font(DS.TextStyle.caption)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DS.Spacing.sm + 4)
            .todayCard(radius: DS.Radius.lg)
            .accessibilityElement(children: .combine)
          }
        }
      }
      if recap.logged > 0 {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: DS.Spacing.md) { split(recap) }
          VStack(alignment: .leading, spacing: 4) { split(recap) }
        }
        .font(DS.TextStyle.caption.monospacedDigit())
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .padding(.horizontal, 4)
      }
    }
  }

  @ViewBuilder private func split(_ recap: KoaYearRecap.Recap) -> some View {
    Text(String(localized: "logrhythm.meals \(recap.meals)"))
    Text(String(localized: "logrhythm.water \(recap.water)"))
    Text(String(localized: "logrhythm.sleep \(recap.sleep)"))
  }

  private func weekdays(_ recap: KoaYearRecap.Recap) -> some View {
    let top = recap.weekdays.max() ?? 0
    let usual = Set(recap.usualDays)
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("month.weekdays")
        .font(DS.TextStyle.caption.weight(.semibold))
        .textCase(.uppercase)
        .tracking(0.8)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      HStack(alignment: .bottom, spacing: 6) {
        ForEach(0..<7, id: \.self) { i in
          VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 4)
              .fill(usual.contains(i) ? KoaMonthView.tint : DS.Color.mutedForeground.swiftUI.opacity(recap.weekdays[i] > 0 ? 0.45 : 0.15))
              .frame(height: top > 0 ? max(4, CGFloat(recap.weekdays[i]) / CGFloat(top) * 56) : 4)
            Text(verbatim: KoaMonthText.weekday(i, short: true))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .frame(maxWidth: .infinity)
        }
      }
      .frame(minHeight: 80, alignment: .bottom)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        Text(verbatim: (0..<7).filter { recap.weekdays[$0] > 0 }
          .map { "\(KoaMonthText.weekday($0)) \(recap.weekdays[$0])" }.joined(separator: ", ")))
    }
    .padding(DS.Spacing.md)
    .todayCard()
  }

  private func metricCards(_ recap: KoaYearRecap.Recap, metrics: KoaYearRecap.Metrics) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      if metrics.volumeLoad > 0 {
        metricCard(
          label: String(localized: "year.volume"),
          value: "\(KoaYearText.number(Double(weightUnit.volume(metrics.volumeLoad)))) \(weightUnit.label)",
          detail: nil)
      }
      metricCard(
        label: String(localized: "year.readiness"),
        value: metrics.readinessAverage.map { KoaYearText.number($0) } ?? "—",
        detail: metrics.readinessAverage == nil
          ? String(localized: "year.readiness.need \(metrics.readinessDays) \(KoaYearRecap.minReadinessDays)")
          : String(localized: "year.readiness.days \(metrics.readinessDays)"))
      metricCard(
        label: String(localized: "year.sleep"),
        value: metrics.sleepAverageMinutes.map { SleepInsights.duration($0.rounded()) } ?? "—",
        detail: metrics.sleepAverageMinutes == nil
          ? String(localized: "year.sleep.need \(metrics.sleepNights) \(KoaYearRecap.minSleepNights)")
          : String(localized: "year.sleep.nights \(metrics.sleepNights)"))
    }
  }

  private func metricCard(label: String, value: String, detail: String?) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: label)
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Text(verbatim: value)
        .font(DS.TextStyle.title2.monospacedDigit())
        .foregroundStyle(DS.Color.foreground.swiftUI)
      if let detail {
        Text(verbatim: detail)
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Spacing.md)
    .todayCard()
    .accessibilityElement(children: .combine)
  }

  private func highlights(_ recap: KoaYearRecap.Recap) -> some View {
    let lang = AppPreferences.Lang(rawValue: AppServices.appLang) ?? .vi
    let records = services?.koaShelfRecords?.records ?? [:]
    return VStack(alignment: .leading, spacing: 0) {
      // chọn theo độ quan trọng, bày theo ngày (như trang tháng)
      ForEach(recap.highlights.sorted { $0.date < $1.date }) { moment in
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
          Image(systemName: KoaMomentsStore.symbol(moment.kind))
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(moment.major ? KoaMonthView.tint : DS.Color.mutedForeground.swiftUI)
            .frame(width: iconWidth)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: moment.kind == .record
              ? records[moment.date].map { String(localized: "month.record \($0.exercise)") }
                ?? KoaMomentsStore.line(moment, lang: lang)
              : KoaMomentsStore.line(moment, lang: lang))
              .font(DS.TextStyle.body)
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
            Text(moment.date.calendarDate, format: .dateTime.day().month(.abbreviated).locale(.app))
              .font(DS.TextStyle.caption.monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
      }
    }
    .padding(.vertical, DS.Spacing.xs)
    .todayCard()
  }

  private func koa(_ recap: KoaYearRecap.Recap) -> some View {
    HStack(alignment: .top, spacing: DS.Spacing.sm) {
      MascotFigureView(emotion: recap.quiet ? .idle : .happy, wearsOwn: true, size: 52, animated: false, build: rank)
        .accessibilityHidden(true)
      Text(verbatim: KoaYearText.koaLine(recap))
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(uiColor: .systemGray5), in: RoundedRectangle(cornerRadius: 16))
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

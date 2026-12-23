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
    // Dấu cách không ngắt: "23 thg 12, 2026" không bị gãy giữa hai dòng.
    date.calendarDate.formatted(.dateTime.day().month(.abbreviated).year().locale(.app))
      .replacingOccurrences(of: " ", with: "\u{00A0}")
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
      RecapTiles(tiles: RecapParts.tiles(
        records: recap.records, fullWeeks: recap.fullWeeks, rankUp: recap.rankUps.last, tierUp: recap.tierUps.last))
      RecapLogged(logged: recap.logged, meals: recap.meals, water: recap.water, sleep: recap.sleep)
      if recap.sessions > 0, Set(recap.weekdays).count > 1 { RecapWeekdays(counts: recap.weekdays, usual: Set(recap.usualDays)) }
      if let metrics = recap.metrics { metricCards(recap, metrics: metrics) }
      if !recap.highlights.isEmpty {
        RecapHighlights(moments: recap.highlights) { services?.koaShelfRecords?.records[$0]?.exercise }
      }
    }
  }

  private var rank: Int {
    KoaGains.compute(history.days, week: history.week, today: today).rank
  }

  private func hero(_ recap: KoaYearRecap.Recap) -> some View {
    KoaHero(spot: recap.loggedOnly ? .yearQuiet : .yearDone, trailing: false, build: rank) {
      if recap.sessions > 0 {
        Text(String(localized: "year.trainingDays \(recap.sessions)"))
          .font(DS.TextStyle.largeTitle.monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        Text(String(localized: "logrhythm.days \(recap.logged)"))
          .font(DS.TextStyle.largeTitle.monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(verbatim: KoaYearText.koaLine(recap))
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
      if recap.isPreview {
        Text(String(localized: "year.preview \(KoaYearText.date(recap.dataAsOf))"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      if recap.metrics?.truncated == true {
        Text("year.truncated")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .accessibilityElement(children: .combine)
  }

  private func quiet(_ recap: KoaYearRecap.Recap) -> some View {
    KoaHero(spot: .yearQuiet, trailing: false, build: rank) {
      Text("year.quiet")
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
    }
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
      // Một dòng số: buổi tập, chưa có buổi thì ngày ghi. Tháng chưa có gì (thường là trước khi có app) để gạch mờ:
      // 11 ô "0 0" đọc như bảng điểm kém (22/12), ô trống thì hàng cao hàng thấp (23/12).
      if month.sessions > 0 {
        Label { Text(verbatim: "\(month.sessions)") } icon: { Image(systemName: "dumbbell.fill") }
          .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
          .foregroundStyle(RecapParts.tint)
      } else if month.logged > 0 {
        Label { Text(verbatim: "\(month.logged)") } icon: { Image(systemName: "square.and.pencil") }
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      } else {
        Text(verbatim: "–")
          .font(DS.TextStyle.footnote)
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

  /// Khối lượng, sẵn sàng, giấc ngủ: ba hàng một thẻ. Chưa đủ ngày thì chỉ nói còn thiếu bao nhiêu, không hiện số gạch.
  private func metricCards(_ recap: KoaYearRecap.Recap, metrics: KoaYearRecap.Metrics) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if metrics.volumeLoad > 0 {
        metricRow(
          label: String(localized: "year.volume"),
          value: "\(KoaYearText.number(Double(weightUnit.volume(metrics.volumeLoad)))) \(weightUnit.label)",
          detail: nil)
        Divider().padding(.leading, DS.Spacing.md)
      }
      metricRow(
        label: String(localized: "year.readiness"),
        value: metrics.readinessAverage.map { KoaYearText.number($0) },
        detail: metrics.readinessAverage == nil
          ? String(localized: "year.readiness.need \(metrics.readinessDays) \(KoaYearRecap.minReadinessDays)")
          : String(localized: "year.readiness.days \(metrics.readinessDays)"))
      Divider().padding(.leading, DS.Spacing.md)
      metricRow(
        label: String(localized: "year.sleep"),
        value: metrics.sleepAverageMinutes.map { SleepInsights.duration($0.rounded()) },
        detail: metrics.sleepAverageMinutes == nil
          ? String(localized: "year.sleep.need \(metrics.sleepNights) \(KoaYearRecap.minSleepNights)")
          : String(localized: "year.sleep.nights \(metrics.sleepNights)"))
    }
    .todayCard()
  }

  private func metricRow(label: String, value: String?, detail: String?) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: DS.Spacing.sm) {
        metricText(label: label, detail: detail)
        Spacer(minLength: DS.Spacing.sm)
        metricValue(value)
      }
      VStack(alignment: .leading, spacing: 4) {
        metricText(label: label, detail: detail)
        metricValue(value)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 12)
    .accessibilityElement(children: .combine)
  }

  private func metricText(label: String, detail: String?) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: label)
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.foreground.swiftUI)
      if let detail {
        Text(verbatim: detail)
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
  }

  @ViewBuilder private func metricValue(_ value: String?) -> some View {
    if let value {
      Text(verbatim: value)
        .font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
        .foregroundStyle(DS.Color.foreground.swiftUI)
    }
  }
}

import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

/// Giấc ngủ — 7 ngày (#527) — `app/sleep-insights.tsx` @ fac9ac2 trên
/// `SleepInsightsBook`.
///
/// Như RN: đọc hỏng là lỗi có thử lại (không phải "chưa có dữ liệu"); một thẻ
/// chủ: giờ ngủ trung bình + dòng "đạt / thiếu … so với mục tiêu", ba cột
/// chống lưng (chất lượng · deep — "—" khi không ai đo tầng · nợ ngủ), cột
/// chồng nông · REM · sâu (sâu ở đáy), đêm không đo tầng là cột RỖNG RUỘT, đường
/// mục tiêu; thẻ nhận xét; sổ các đêm mới → cũ (giờ ngủ thật — `asleepMinutes`
/// — chứ không phải giờ nằm), xoá hỏi lại rồi dựng lại điểm.
///
/// Khác RN: nợ ngủ trên số đêm đã ghi; màu tầng theo bảng DS (`metricPurple` / `metricBlue`).
struct SleepInsightsView: View {
  let book: SleepInsightsBook
  let lang: AppPreferences.Lang
  /// Khối trên cùng khi mở từ hàng Kết quả của Tiến bộ (trạng thái + lời khuyên); `nil` ở lối khác.
  var top: AnyView? = nil
  /// Vừa ghi hay xoá một đêm: trạng thái ở đầu màn và tab Tiến bộ đọc lại (trước đây giữ số cũ).
  var onChanged: () -> Void = {}

  @Environment(AppServices.self) private var services
  @State private var confirm: SleepInsights.Night?
  @State private var logging: Logging?

  /// Tấm ghi giấc ngủ; `night` nil là đêm qua.
  private struct Logging: Identifiable {
    let night: LocalDate?
    var id: String { night?.description ?? "last" }
  }
  @State private var outcome: SleepInsightsBook.DeleteOutcome?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        if let top { top }
        switch book.phase {
        case .loading:
          DSLoadingView()
        case .failed:
          DSErrorView(message: String(localized: "sleep.loadFailed")) {
            Task { await book.load() }
          }
        case .ready(let nights, let target):
          // Trung bình / lời khuyên: bảy ngày TRƯỚC hôm nay (`AverageWindow`, Kiệt 27/10);
          // đêm dậy sáng nay vẫn ở danh sách.
          if let s = SleepInsights.stats(book.averaged(nights), targetHours: target) {
            hero(s, nights: nights, target: target)
            // Câu đầu của `insights` khi ngủ thiếu nói lại đúng dòng dưới số lớn: thẻ này chỉ nói điều mới (22/12).
            let tips = Array(
              SleepInsights.insights(s, targetHours: target).dropFirst(s.avgTotal < target - 0.5 ? 1 : 0))
            if !tips.isEmpty { insights(tips) }
            log(nights)
          } else if !nights.isEmpty {
            log(nights)
          } else {
            KoaEmptyCard(
              spot: .sleep, title: String(localized: "sleep.empty.title"),
              message: String(localized: "sleep.empty.message"), actionTitle: String(localized: "today.do.sleep")
            ) { logging = Logging(night: nil) }
          }
        }
      }
      .padding(DS.Spacing.md)
    }
    .navigationTitle(Text("sleep.title"))
    .navigationBarTitleDisplayMode(.large)
    .ascndPage()
    .toolbar {
      BodyLogToolbarButton(label: String(localized: "today.do.sleep")) { logging = Logging(night: nil) }
    }
    .sheet(item: $logging) { target in
      LogSleepView(
        makeLogger: { services.makeSleepLogger(userId: book.userId) }, onDone: { Task { await book.load(); onChanged() } },
        night: target.night)
    }
    .loadTask { if case .loading = book.phase { await book.load() } }
    .refreshable { await book.load() }
    // Xoá xong rung `.success`, xoá hỏng rung `.error` — cả hai đều là kết
    // quả thật của hành động, không phải trạng thái trung gian.
    .dsHaptic(trigger: outcome) { _, new in
      switch new {
      case .deleted?: .success
      case .failed?, .nothingWritten?, .rebuildFailed?: .error
      case nil: nil
      }
    }
    .alert(
      Text("sleep.delete.title"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
      presenting: confirm
    ) { night in
      Button("common.cancel", role: .cancel) {}
      Button("sleep.delete.confirm", role: .destructive) {
        Task {
          outcome = await book.delete(night)
          onChanged()
        }
      }
    } message: { _ in
      Text("sleep.delete.message")
    }
  }

  // MARK: - Thẻ chủ

  private func hero(_ s: SleepInsights.Stats, nights: [SleepInsights.Night], target: Double) -> some View {
    // Giờ viết "7h26" như mọi màn khác (22/12, trước là "7,4h"); chất lượng là thang 10, số theo ngôn ngữ của app.
    let m = (
      // Chỉ đêm có điểm thật (05/12): đêm chưa trả lời ba câu không kéo trung bình xuống 0.
      quality: s.avgRated.map { Self.n($0, 1) }, deep: s.avgDeep.map(SleepInsights.clock), debt: SleepInsights.clock(s.debt))
    return DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        Label("sleep.last7", systemImage: "moon.fill")
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: SleepInsights.clock(s.avgTotal))
            .font(DS.TextStyle.hero.monospacedDigit())
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Text(verbatim: SleepInsights.caption(s, targetHours: target)(lang))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        .accessibilityElement(children: .combine)
        Divider().opacity(0.6)
        // Theo dòng chữ đầu: nhãn dài hai dòng không đẩy số của cột ấy lên cao hơn hai cột bên (23/12).
        HStack(alignment: .firstTextBaseline) {
          column("sleep.avgQuality", m.quality, tint: nil)
          column("sleep.avgDeep", m.deep, tint: s.avgDeep == nil ? nil : DS.Color.metricPurple.swiftUI)
          column("sleep.debt", m.debt, tint: nil)
        }
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
          ChartHeader(goal: ChartGoalKey(value: SleepInsights.goal(target))) {
            Text("sleep.chart.head").font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          // Chú giải tầng chỉ khi có ít nhất một đêm đo tầng — trước 29/10 luôn hiện, nên
          // tuần không đo tầng thấy "Nông · REM · Sâu" mà biểu đồ không có màu nào trong ba.
          if nights.contains(where: \.stagesKnown) { legend }
          chart(nights, target: target)
          let notes = [
            nights.contains(where: \.stagesKnown) && nights.contains(where: { !$0.stagesKnown })
              ? String(localized: "sleep.chart.unstaged") : nil,
          ].compactMap { $0 }
          ForEach(notes, id: \.self) { t in
            Text(verbatim: t).font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          missingNights(book.missing(nights))
        }
      }
    }
  }

  /// Còn đêm chưa ghi trong bảy đêm của trung bình: bấm để ghi bù đêm gần nhất (22/12, trước chỉ có câu báo).
  @ViewBuilder private func missingNights(_ days: [LocalDate]) -> some View {
    if let latest = days.first {
      Button {
        logging = Logging(night: latest)
      } label: {
        HStack(spacing: DS.Spacing.sm) {
          Text("sleep.chart.missing \(days.count)")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          Spacer(minLength: 0)
          Text("sleep.backfill").fontWeight(.semibold).foregroundStyle(DS.Color.primary.swiftUI)
        }
        .font(DS.TextStyle.footnote)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("sleep.backfill")
    }
  }

  private func column(_ label: LocalizedStringKey, _ value: String?, tint: Color?) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: value ?? String(localized: "metric.note.noData"))
        .font(value == nil ? DS.TextStyle.body : DS.TextStyle.headline.monospacedDigit())
        .foregroundStyle(value == nil ? DS.Color.mutedForeground.swiftUI : tint ?? DS.Color.foreground.swiftUI)
      Text(label)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  static func n(_ x: Double, _ digits: Int) -> String {
    x.formatted(.number.precision(.fractionLength(digits...digits)).locale(.app))
  }

  /// Giờ theo ngôn ngữ của app, như màn ghi giấc ngủ (22/12: đây ghi "10:00 CH", kia ghi "22:00").
  private static func time(_ d: Date) -> String {
    d.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(.app))
  }

  /// Nông: tím nhạt của Giấc ngủ (trước là `secondary`, gần trùng nền thẻ — chấm chú giải vô hình).
  private static let light = DS.Color.metricPurple.swiftUI.opacity(0.4)
  private static let whole = DS.Color.metricPurple.swiftUI
  private static let rem = DS.Color.metricBlue.swiftUI
  private static let deep = DS.Color.metricPurple.swiftUI

  /// Thứ tự chú giải đi theo thứ tự trong cột: nông · REM · sâu.
  private var legend: some View {
    HStack(spacing: DS.Spacing.md) {
      dot(Self.light, "sleep.stage.light")
      dot(Self.rem, "sleep.stage.rem")
      dot(Self.deep, "sleep.stage.deep")
    }
    .font(DS.TextStyle.caption)
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }

  private func dot(_ c: Color, _ label: LocalizedStringKey) -> some View {
    HStack(spacing: 4) {
      Circle().fill(c).frame(width: 8, height: 8).accessibilityHidden(true)
      Text(label)
    }
  }

  private struct Segment: Identifiable {
    let id: String
    let night: String
    let stage: Int
    let hours: Double
    /// Đêm đủ mục tiêu: cả cột đậm; chưa đủ: nhạt.
    let reached: Bool
  }

  private func chart(_ nights: [SleepInsights.Night], target: Double) -> some View {
    let top = SleepInsights.maxH(nights, targetHours: target)
    let label = { (n: SleepInsights.Night) -> String in n.id }
    var segments: [Segment] = []
    for n in nights where n.stagesKnown {
      // Sâu ở đáy, REM giữa, nông trên (quy ước hypnogram).
      let hit = n.totalH >= target
      segments.append(Segment(id: n.id + "d", night: label(n), stage: 0, hours: n.deepH, reached: hit))
      segments.append(Segment(id: n.id + "r", night: label(n), stage: 1, hours: n.remH, reached: hit))
      segments.append(Segment(id: n.id + "l", night: label(n), stage: 2, hours: n.lightH, reached: hit))
    }
    let unstaged = nights.filter { !$0.stagesKnown }
    let weekday = Dictionary(uniqueKeysWithValues: nights.map { n in
      (n.id, n.waketime.map { Date(timeIntervalSince1970: TimeInterval($0.millis) / 1000) })
    })
    return Chart {
      RuleMark(y: .value("target", target))
        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      ForEach(segments) { seg in
        BarMark(x: .value("night", seg.night), y: .value("h", seg.hours))
          .foregroundStyle(seg.stage == 0 ? Self.deep : seg.stage == 1 ? Self.rem : Self.light)
          // Đêm chưa đủ mục tiêu nhạt cả cột (`GoalStyle`, Kiệt 04/12).
          .opacity(seg.reached ? 1 : GoalStyle.below)
      }
      // Đêm không ai đo tầng: một cột một màu (tím của Giấc ngủ). Trước 29/10 là khung rỗng
      // — trông như cột chưa tải xong (Kiệt: "biểu đồ khó hiểu").
      ForEach(unstaged) { n in
        BarMark(x: .value("night", n.id), y: .value("h", n.totalH), width: .ratio(0.6))
          .foregroundStyle(GoalStyle.tint(Self.whole, reached: n.totalH >= target))
          .cornerRadius(4)
      }
      // Số giờ trên đầu mỗi cột.
      ForEach(nights) { n in
        PointMark(x: .value("night", n.id), y: .value("h", n.totalH))
          .opacity(0)
          .annotation(
            position: .top,
            spacing: GoalStyle.labelSpacing(n.totalH, goal: target, domainTop: max(top * 1.1, 1), height: 150)
          ) {
            Text(verbatim: SleepInsights.duration(n.minutes))
              .font(.system(size: 9).monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
      }
    }
    .chartYScale(domain: 0...max(top * 1.1, 1))
    .chartYAxis(.hidden)
    .chartXAxis {
      AxisMarks(values: nights.map(\.id)) { v in
        AxisValueLabel {
          if let id = v.as(String.self), let d = weekday[id] ?? nil {
            Text(d, format: .dateTime.weekday(.short).locale(.app)).font(DS.TextStyle.caption)
          }
        }
      }
    }
    .frame(height: 150)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("sleep.last7"))
    .accessibilityValue(Text(verbatim: nights.map { n in
      let day = (weekday[n.id] ?? nil).map { $0.formatted(.dateTime.weekday(.wide).locale(.app)) + " " } ?? ""
      return day + SleepInsights.duration(n.minutes)
    }.joined(separator: ", ")))
  }

  // MARK: - Nhận xét

  private func insights(_ tips: [AssistantSuggestions.Text3]) -> some View {
    DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        Label("sleep.insights", systemImage: "lightbulb")
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        ForEach(Array(tips.enumerated()), id: \.offset) { _, t in
          Text(verbatim: t(lang))
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  // MARK: - Sổ các đêm

  private func log(_ nights: [SleepInsights.Night]) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      SectionHeading(String(localized: "sleep.logged"))
      if outcome == .failed || outcome == .nothingWritten || outcome == .rebuildFailed {
        Text(outcome == .rebuildFailed ? LocalizedStringKey("sleep.delete.rebuildFailed") : LocalizedStringKey("sleep.delete.failed"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
      VStack(spacing: 0) {
        ForEach(Array(nights.reversed().enumerated()), id: \.element.id) { i, n in
          if i > 0 { Divider().opacity(0.6) }
          row(n)
        }
      }
      .todayCard()
    }
  }

  private func row(_ n: SleepInsights.Night) -> some View {
    let date = { (t: EpochMillis?) in t.map { Date(timeIntervalSince1970: TimeInterval($0.millis) / 1000) } }
    return HStack(spacing: DS.Spacing.md) {
      VStack(alignment: .leading, spacing: 2) {
        if let bed = date(n.bedtime), let wake = date(n.waketime) {
          Text(verbatim: "\(Self.time(bed)) → \(Self.time(wake))")
            .font(DS.TextStyle.body.monospacedDigit())
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Text(wake, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(.app))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 0) {
        Text(verbatim: SleepInsights.duration(n.minutes))
          .font(DS.TextStyle.headline.monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Text("sleep.asleep")
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .accessibilityElement(children: .combine)
      Button {
        confirm = n
      } label: {
        Image(systemName: "trash")
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(book.deleting)
      .accessibilityLabel(Text("sleep.delete.a11y"))
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, DS.Spacing.xs)
  }
}

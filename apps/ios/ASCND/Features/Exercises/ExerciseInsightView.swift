import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

/// Tiến bộ từng bài (#527 Phase 2) — `app/exercise-insight.tsx` @ fac9ac2,
/// trên `InsightBook` (#437, golden) và `InsightScreen` (phạm vi, nhóm, chữ số
/// — golden sinh từ RN). Lịch tuần lấy từ `TodayController.library`.
///
/// RN behavior (giữ nguyên):
/// - phạm vi theo kế hoạch, mặc định cả tuần; mở từ chip của một bài (`ex`)
///   thì chỉ bài ấy, kèm "Xem tất cả" thay vì một bộ lọc phải tự gỡ;
/// - một câu tóm tắt trước mọi con số — và câu riêng khi chưa bài nào đủ buổi
///   (không in "0 đang tiến bộ · 0 đáng để ý" ngay trên một thẻ);
/// - phạm vi rỗng là HAI trạng thái: lịch thật sự trống, hay lịch có bài mà
///   chưa ghi buổi nào trong 90 ngày — hai câu, hai lời khuyên khác nhau;
/// - ba nhóm: Đáng để ý / Đang ổn / Cần thêm buổi;
/// - thẻ: tên, loại · số buổi · lần gần nhất, chip xu hướng, con số tốt nhất +
///   % thay đổi, đường nhỏ theo NGÀY THẬT của buổi (không nhãn số: chỉ số nội
///   bộ in ra trông như mức tải), một dòng cảnh báo (dao động hay bỏ lâu);
///   chạm để mở bằng chứng, kỷ lục 90 ngày, độ sẵn sàng, 1RM ước lượng, độ
///   tin cậy;
/// - chú thích 1RM nói MỘT lần ở cuối, cùng câu về cửa sổ 90 ngày;
/// - lỗi đọc ≠ chưa ghi gì.
struct ExerciseInsightView: View {
  let insights: InsightBook
  let today: TodayController
  @State private var single: String?
  @State private var scope: InsightScreen.Scope = .week

  @Environment(\.weightUnit) private var unit
  @Environment(\.locale) private var locale

  /// - Parameter single: `exerciseKey` của một bài (chip trên hàng kế hoạch).
  init(insights: InsightBook, today: TodayController, single: String? = nil) {
    self.insights = insights
    self.today = today
    _single = State(initialValue: single)
  }

  private var keys: Set<String>? {
    // Hôm nay đổi lịch riêng (nghỉ, dời buổi) thì lọc theo buổi của hôm nay, không theo lịch mẫu.
    let index = WorkoutPlanning.routineIndex(today.today)
    let own = scope == .today ? today.library?.override(on: today.today) : nil
    let days = own.map { [RoutineDay(dayOfWeek: index, isRest: $0.isRest, templateId: $0.templateId)] }
    return InsightScreen.planKeys(
      scope, days: days ?? today.library?.routine ?? [], templates: today.library?.templates ?? [], today: today.today)
  }
  private var shown: [ExerciseInsight] { InsightScreen.shown(insights.insights, keys: keys, single: single) }
  /// Mức tạ: buổi gần nhất so với buổi trước (Kiệt duyệt mock 28/10), bài tập gần đây trước.
  private var items: [ExerciseCompare.Item] {
    shown.compactMap { ExerciseCompare.item(insights.history(for: $0.exerciseName)) }
      .sorted { $0.last.date > $1.last.date }
  }
  private var text: ExerciseCompareText { ExerciseCompareText(unit: unit, locale: locale) }

  var body: some View {
    content
      .navigationTitle(Text("xi.title"))
      .ascndPage()
      .refreshable { await insights.refresh() }
      .loadTask { if !insights.loaded { await insights.load() } }
  }

  @ViewBuilder private var content: some View {
    if insights.insights.isEmpty, insights.failure != nil {
      DSErrorView(message: String(localized: "eg.loadFailed")) {
        Task { await insights.refresh() }
      }
    } else if !insights.loaded {
      DSLoadingView()
    } else if insights.insights.isEmpty {
      DSEmptyState(
        systemImage: "waveform.path.ecg", title: String(localized: "xi.empty"),
        message: String(localized: "xi.empty.hint"))
    } else if single != nil, let item = items.first {
      // Mở từ một bài (chip "Lần trước" ở màn tập): vào thẳng màn của bài ấy.
      ExerciseCompareDetail(item: item, insight: shown.first)
    } else {
      list
    }
  }

  private var list: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        if single != nil {
          HStack {
            Text("xi.only").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
            Spacer()
            Button(String(localized: "xi.showAll")) { single = nil }
              .buttonStyle(TapTargetStyle())
          }
        } else {
          Picker(selection: $scope) {
            Text("xi.scope.today").tag(InsightScreen.Scope.today)
            Text("xi.scope.week").tag(InsightScreen.Scope.week)
            Text("xi.scope.all").tag(InsightScreen.Scope.all)
          } label: {
            EmptyView()
          }
          .pickerStyle(.segmented)
          .dsHaptic(.selection, trigger: scope)
          summaryCard
        }

        if shown.isEmpty {
          emptyScope
        }

        if !items.isEmpty {
          DSCard {
            VStack(spacing: 0) {
              ForEach(Array(items.enumerated()), id: \.element.id) { pair in
                if pair.offset > 0 { Divider().opacity(0.6) }
                NavigationLink {
                  ExerciseCompareDetail(
                    item: pair.element, insight: shown.first { $0.exerciseKey == pair.element.key })
                } label: {
                  ExerciseCompareRow(item: pair.element, text: text)
                }
                .buttonStyle(.plain)
              }
            }
          }
        }

        Text("xp.footnote")
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Text(String(localized: "xi.windowNote \(PerformanceHistory.windowDays)"))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .padding(DS.Spacing.md)
    }
  }

  /// "So với buổi trước": bao nhiêu bài tăng tạ / thêm reps / giữ / giảm.
  @ViewBuilder private var summaryCard: some View {
    let s = ExerciseCompare.summary(items)
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        Text("xp.summary.title")
          .groupTitle()
        // Một hàng nếu vừa; không thì 2×2, rồi một cột (AX5 28/10 cắt thành "0…").
        let counts = Group {
          Text(String(localized: "xp.summary.weightUp \(s.weightUp)")).foregroundStyle(DS.Color.statusGood.swiftUI)
          Text(s.repsUp == 1 ? String(localized: "xp.summary.repsUp.one") : String(localized: "xp.summary.repsUp \(s.repsUp)")).foregroundStyle(DS.Color.statusGood.swiftUI.opacity(0.8))
          Text(String(localized: "xp.summary.same \(s.same)")).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          Text(String(localized: "xp.summary.down \(s.down)")).foregroundStyle(DS.Color.statusAttention.swiftUI)
        }
        ViewThatFits(in: .horizontal) {
          HStack(spacing: DS.Spacing.md) { counts }.lineLimit(1)
          Grid(alignment: .leading, horizontalSpacing: DS.Spacing.md, verticalSpacing: 4) {
            GridRow {
              Text(String(localized: "xp.summary.weightUp \(s.weightUp)")).foregroundStyle(DS.Color.statusGood.swiftUI)
              Text(s.repsUp == 1 ? String(localized: "xp.summary.repsUp.one") : String(localized: "xp.summary.repsUp \(s.repsUp)")).foregroundStyle(DS.Color.statusGood.swiftUI.opacity(0.8))
            }
            GridRow {
              Text(String(localized: "xp.summary.same \(s.same)")).foregroundStyle(DS.Color.mutedForeground.swiftUI)
              Text(String(localized: "xp.summary.down \(s.down)")).foregroundStyle(DS.Color.statusAttention.swiftUI)
            }
          }
          .lineLimit(1)
          VStack(alignment: .leading, spacing: 4) { counts }
        }
        .font(DS.TextStyle.footnote.weight(.semibold))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
    }
  }

  /// Phạm vi rỗng không phải lịch sử rỗng — và là hai trạng thái.
  @ViewBuilder private var emptyScope: some View {
    let planned = (keys?.isEmpty == false)
    DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.xs) {
        Text(emptyTitle(planned: planned))
          .font(DS.TextStyle.body)
        Text(emptyHint(planned: planned))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func emptyTitle(planned: Bool) -> LocalizedStringKey {
    if planned { return "xi.scope.unlogged" }
    return scope == .today ? "xi.scope.emptyToday" : "xi.scope.emptyWeek"
  }

  private func emptyHint(planned: Bool) -> LocalizedStringKey {
    planned ? "xi.empty.hint" : "xi.scope.hint"
  }
}

/// Phân tích của một bài trên trang của chính bài ấy: xu hướng, 1RM ước lượng, độ tin cậy, rồi vì sao.
/// 23/12: trước là thẻ đóng / mở nhắc lại tên bài, con số và danh sách buổi đã có ngay phía trên, kèm một đường nhỏ
/// chỉ còn là một chấm khi mọi buổi bằng nhau.
struct InsightCard: View {
  let insight: ExerciseInsight
  let unit: WeightUnit
  let locale: Locale

  private var i: ExerciseInsight { insight }

  /// Một mức tải dương theo đơn vị + dấu thập phân của máy ("62,5 kg").
  private func load(_ kg: Double) -> String { unit.localizedLoad(kg, locale: locale) ?? unit.load(kg) }
  private func number(_ kg: Double) -> String {
    unit.text(kg).replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
  }

  private var tint: Color {
    switch i.trend {
    case .improving: DS.Color.readinessGreen.swiftUI
    case .declining: DS.Color.readinessRed.swiftUI
    case .plateau: DS.Color.readinessYellow.swiftUI
    case .stable, .insufficientData: DS.Color.mutedForeground.swiftUI
    }
  }

  private var trendIcon: String {
    switch i.trend {
    case .improving: "arrow.up.right"
    case .declining: "arrow.down.right"
    case .plateau, .stable: "minus"
    case .insufficientData: "waveform.path.ecg"
    }
  }

  /// "Đang lên · 5%": phần trăm chỉ ghi khi có đổi.
  private var trendText: String {
    let name = Self.trendName(i.trend)
    guard let pct = InsightScreen.changePercent(i), pct != 0 else { return name }
    return "\(name) · \(pct > 0 ? "+" : "−")\(abs(pct))%"
  }

  var body: some View {
    DSCard {
      VStack(alignment: .leading, spacing: 0) {
        row("xi.row.trend") {
          Label(trendText, systemImage: trendIcon).foregroundStyle(tint)
        }
        if let e1 = i.bestE1rmKg {
          Divider().opacity(0.6)
          row("xi.e1rm") { Text(verbatim: "\(unit.volume(e1)) \(unit.label)").monospacedDigit() }
        }
        Divider().opacity(0.6)
        row("xi.row.conf") { Text(verbatim: Self.confidenceName(i.confidence)) }
        if let warn { note(warn, color: DS.Color.readinessYellow.swiftUI) }
        if let windowBest { note(windowBest, color: DS.Color.foreground.swiftUI) }
        ForEach(notes, id: \.self) { note($0, color: DS.Color.mutedForeground.swiftUI) }
      }
    }
  }

  private func row(_ title: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
    let value = value()
    return AdaptiveRow {
      Text(title).font(DS.TextStyle.body).frame(maxWidth: .infinity, alignment: .leading)
      value.font(DS.TextStyle.body.weight(.semibold))
    }
    .frame(minHeight: 44)
    .accessibilityElement(children: .combine)
  }

  private func note(_ text: String, color: Color) -> some View {
    Text(verbatim: text)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(color)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.top, DS.Spacing.sm)
  }

  /// Dòng duy nhất đổi việc người ta nên làm với thẻ này.
  private var warn: String? {
    for e in i.evidence {
      if case .volatile(let spread) = e {
        let percent = Int((spread * 100 + 0.5).rounded(.down))
        return String(localized: "xi.volatile \(percent)")
      }
    }
    for e in i.evidence {
      if case .lastTrained(_, let stale) = e, stale { return String(localized: "xi.stale") }
    }
    return nil
  }

  /// Kỷ lục 90 ngày: tải, hay rep ở một mức tải, hay rep trần.
  private var windowBest: String? {
    for e in i.evidence {
      guard case .windowBest(let of, let value, let previous, let atWeightKg, let daysAgo) = e else { continue }
      var text: String
      if of == .weight {
        text = String(localized: "xi.window.weight \(load(value)) \(number(previous))")
      } else {
        let reps = Int(value)
        let prev = Int(previous)
        if let w = atWeightKg, w > 0 {
          text = reps == 1
            ? String(localized: "xi.window.reps.one \(load(w)) \(prev)")
            : String(localized: "xi.window.reps.other \(reps) \(load(w)) \(prev)")
        } else {
          text = reps == 1
            ? String(localized: "xi.window.repsBody.one \(prev)")
            : String(localized: "xi.window.repsBody.other \(reps) \(prev)")
        }
      }
      if let days = daysAgo {
        text += " · " + (days == 1 ? String(localized: "xi.window.ago.one") : String(localized: "xi.window.ago.other \(days)"))
      }
      return text
    }
    return nil
  }

  private var notes: [String] {
    var out: [String] = []
    for e in i.evidence {
      switch e {
      case .noUpwardTrend(let sessions): out.append(String(localized: "xi.noUpward \(sessions)"))
      case .tooFewSessions: out.append(String(localized: "xi.needMore \(ExerciseTrend.minSessions)"))
      case .bodyweightUnknown: out.append(String(localized: "xi.bodyweightUnknown"))
      default: continue
      }
    }
    return out
  }

  static func trendName(_ t: ExerciseTrend.Trend) -> String {
    switch t {
    case .improving: String(localized: "xi.trend.improving")
    case .stable: String(localized: "xi.trend.stable")
    case .plateau: String(localized: "xi.trend.plateau")
    case .declining: String(localized: "xi.trend.declining")
    case .insufficientData: String(localized: "xi.trend.insufficient")
    }
  }

  static func confidenceName(_ c: ExerciseTrend.Confidence) -> String {
    switch c {
    case .none: String(localized: "xi.conf.none")
    case .low: String(localized: "xi.conf.low")
    case .medium: String(localized: "xi.conf.medium")
    case .high: String(localized: "xi.conf.high")
    }
  }
}

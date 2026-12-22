import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

/// Mô phỏng hành trình Gains (29/11, Kiệt duyệt mock `gains-projection.html` bản 2): MỘT dòng trong thẻ sẵn có,
/// chạm thì biểu đồ "giữ nhịp / thêm 1 buổi" mở ngay tại chỗ (không sang trang). Không có dữ liệu đủ thì
/// `GainsProjection.project` trả `nil` và không có gì hiện. Chỉ nói về Gains và hạng của Koa.
struct GainsProjectionLine: View {
  let projection: GainsProjection.Projection
  @State private var expanded = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.locale) private var locale

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Button {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { expanded.toggle() }
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
          Text(verbatim: Self.line(projection, lang: lang))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          Image(systemName: "chevron.down")
            .font(.caption.weight(.semibold))
            .rotationEffect(.degrees(expanded ? 180 : 0))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      // Vùng chạm 44 điểm (22/12, trước chỉ cao bằng một dòng chữ) mà thẻ không cao thêm.
      .padding(.vertical, -DS.Spacing.sm)
      .accessibilityValue(Text(expanded ? LocalizedStringKey("xi.a11y.expanded") : LocalizedStringKey("xi.a11y.collapsed")))
      .accessibilityHint(Text("gains.projection.hint"))
      .accessibilityIdentifier("progress.gainsProjection")
      if expanded { detail.transition(.opacity) }
    }
  }

  private var lang: AppPreferences.Lang { AppPreferences.Lang(rawValue: String(locale.identifier.prefix(2))) ?? .vi }

  static func goalName(_ g: GainsProjection.Goal, lang: AppPreferences.Lang) -> String {
    switch g {
    case .rank(let r): MascotRules.ranks[min(r, MascotRules.ranks.count - 1)].name(lang)
    case .tier(let r, let t): KoaTierText.name(rank: r, tier: t, lang: lang)
    }
  }

  /// "Còn 340 Gains tới Swole · khoảng 8 tuần nếu giữ nhịp."
  static func line(_ p: GainsProjection.Projection, lang: AppPreferences.Lang) -> String {
    p.weeks == 1
      ? String(localized: "gains.projection.line.one \(p.remaining) \(goalName(p.goal, lang: lang))")
      : String(localized: "gains.projection.line \(p.remaining) \(goalName(p.goal, lang: lang)) \(p.weeks)")
  }

  private static let pace = DS.Color.foreground.swiftUI
  private static let more = DS.Color.readinessYellow.swiftUI

  private var detail: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      Chart {
        RuleMark(y: .value("goal", projection.target))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.5))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
        ForEach(Array(projection.curve.enumerated()), id: \.offset) { w, g in
          LineMark(x: .value("week", w), y: .value("gains", g), series: .value("s", "pace"))
            .foregroundStyle(Self.pace)
        }
        if projection.weeksWithOneMore != nil {
          ForEach(Array(projection.curveWithOneMore.enumerated()), id: \.offset) { w, g in
            LineMark(x: .value("week", w), y: .value("gains", g), series: .value("s", "more"))
              .foregroundStyle(Self.more)
              .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
          }
        }
      }
      .chartXAxis {
        AxisMarks(values: .automatic(desiredCount: 4)) { v in
          AxisValueLabel { if let w = v.as(Int.self) { Text(w == 0 ? String(localized: "gains.projection.now") : String(localized: "gains.projection.week \(w)")) } }
        }
      }
      .chartYAxis(.hidden)
      .frame(height: 130)
      .accessibilityHidden(true)
      legend(Self.pace, String(localized: "gains.projection.pace \(projection.pace)"), dashed: false)
      if let faster = projection.weeksWithOneMore {
        legend(Self.more, projection.weeks - faster == 1
          ? String(localized: "gains.projection.more.one") : String(localized: "gains.projection.more \(projection.weeks - faster)"), dashed: true)
      }
      Text("gains.projection.note")
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func legend(_ color: Color, _ text: String, dashed: Bool) -> some View {
    HStack(spacing: 6) {
      Capsule()
        .fill(color.opacity(dashed ? 0.8 : 1))
        .frame(width: 12, height: 3)
        .accessibilityHidden(true)
      Text(verbatim: text).font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }
}

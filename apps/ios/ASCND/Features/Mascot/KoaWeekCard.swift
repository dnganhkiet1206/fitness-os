import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thẻ "Tuần của Koa" (#527 GĐ2, mock `gd2-progress-koa-week.html`) — thay thẻ thử
/// thách tuần chung: số buổi theo lịch thật của chính bạn, bảy ngày, thưởng đủ tuần.
struct KoaWeekCard: View {
  let state: KoaWeek.State
  let claim: KoaWeekBook.Claim
  /// Nhận hỏng → nút Thử lại (KOA-T17: trước đây chỉ có chữ, phải vào lại màn mới thử).
  var onRetry: (() -> Void)? = nil

  var body: some View {
    DSCard {
      VStack(alignment: .leading, spacing: 12) {
        Text(String(localized: "dp.week.count \(min(state.done, state.target)) \(state.target)"))
          .font(DS.TextStyle.title2)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        TodayWeekStrip(
          days: state.days.map { .init(date: $0.date, trained: $0.trained, planned: $0.planned, rest: $0.rest) },
          today: TodayPlanHero.today(), target: nil, showsHeader: false)
        KoaWeekLegend()
          .padding(.bottom, 4)
        // Thẻ này để làm gì (Kiệt 21/10: viết rõ lợi ích, không chỉ luật).
        Text("kw.why")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.85))
          .fixedSize(horizontal: false, vertical: true)
        Text(String(localized: "kw.reward \(KoaGains.fullWeek) \(KoaWeek.rewardCoins)"))
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Text("kw.rules")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        switch claim {
        case .claimed:
          Label(String(localized: "kw.claimed"), systemImage: "checkmark.circle.fill")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.readinessGreen.swiftUI)
        case .justClaimed(let coins):
          Label(String(localized: "kw.just \(coins)"), systemImage: "sparkles")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.readinessGreen.swiftUI)
        case .failed:
          HStack(spacing: DS.Spacing.sm) {
            Text("kw.retry")
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.destructive.swiftUI)
            if let onRetry {
              Spacer(minLength: 0)
              Button(action: onRetry) {
                Label("common.retry", systemImage: "arrow.clockwise")
                  .font(DS.TextStyle.footnote.weight(.semibold))
                  .padding(.horizontal, 12)
                  .frame(minHeight: 44)
                  .background(DS.Color.foreground.swiftUI.opacity(0.08), in: Capsule())
              }
              .buttonStyle(.plain)
              .accessibilityIdentifier("koaWeek.retry")
            }
          }
        case .notYet:
          EmptyView()
        }
      }
    }
    .accessibilityElement(children: .contain)
  }

}

/// Chú thích ký hiệu của dải (Kiệt 21/10: dải ở Today không tự giải thích).
struct KoaWeekLegend: View {
  @ScaledMetric(relativeTo: .caption) private var dot = 9.0

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) { items }
      // không vừa một hàng thì xuống hàng tiếp, không xếp thành năm dòng
      FlowRows(spacing: 10, centered: false) { items }
    }
    .font(DS.TextStyle.caption)
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    .accessibilityHidden(true)
  }

  @ViewBuilder private var items: some View {
    item("kw.legend.done") { mark(.done) }
    item("kw.legend.planned") { mark(.todo) }
    item("wp.status.missed") { mark(.missed) }
    item("wp.status.rest") { mark(.rest) }
    item("kw.legend.today") {
      RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(DS.Color.primary.swiftUI, lineWidth: 1.5)
        .frame(width: dot + 1, height: dot + 1)
    }
  }

  private func mark(_ status: DayStatus) -> some View {
    PlanDayMark(status: status, tint: DS.Color.metricRose.swiftUI, muted: DS.Color.mutedForeground.swiftUI, size: dot)
  }

  private func item(_ key: LocalizedStringKey, @ViewBuilder mark: () -> some View) -> some View {
    HStack(spacing: 4) {
      mark()
      Text(key).fixedSize()
    }
  }
}

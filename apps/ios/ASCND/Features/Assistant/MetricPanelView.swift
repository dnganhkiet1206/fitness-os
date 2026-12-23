import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

/// Bảng 7 ngày của điểm sẵn sàng trên màn Xu hướng (Hồi phục).
///
/// 20/12 (Kiệt: "mấy chỉ số này có thừa k… có ở các thẻ riêng rồi"): ~~bốn ô Nhịp tim / Giấc ngủ /
/// Calo / Sẵn sàng~~ bỏ — trùng các ô của thẻ Hồi phục ngay trên (RHR, Giấc ngủ, vòng điểm) và các thẻ
/// riêng (Sinh trắc học, Giấc ngủ, Dinh dưỡng); ô Nhịp tim còn đọc nhịp tim hôm nay, khác RHR ở thẻ
/// trên, dễ hiểu sai. Chỉ giữ bảng 7 ngày của sẵn sàng — không thẻ nào khác có.
///
/// Gốc: bốn ô chỉ số hôm nay + bảng 7 ngày của ô đang chọn — các ô `metrics` của
/// `(tabs)/assistant.tsx` và `components/ascnd/metric-panel.tsx` @ fac9ac2.
///
/// Như RN: ô hiện số của hôm nay hoặc "—" (không bao giờ 0 thay cho "chưa
/// có"), kèm nhận xét ngắn (nhịp tim < 60 thấp / ≤ 80 bình thường / cao; ngủ
/// ≥ 7 giờ tốt; sẵn sàng theo trạng thái); chạm một ô thì chỉ loại ấy được đọc;
/// bảng có dòng đầu, ô số, 7 cột (ngày thiếu là cột mờ, hôm nay đậm), đường
/// mốc (7 giờ / mục tiêu calo / trung bình) và nút "Hỏi coach về chỉ số này"
/// gửi đúng câu có số.
struct MetricPanelView: View {
  let book: MetricHistoryBook
  let signal: AssistantSignalBook?
  let lang: AppPreferences.Lang
  /// Hỏi coach về số này; `nil` (AI chưa deploy) → không có nút.
  let onAsk: ((String) -> Void)?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    // Khung luôn có: `Group` rỗng thì `.loadTask` không chạy.
    VStack(spacing: 0) { panel }
      // Chỉ còn điểm sẵn sàng 7 ngày (Kiệt 20/12): sổ dùng chung, lần trước có thể đã chọn loại khác.
      .loadTask { if book.kind != .readiness { await book.select(.readiness, kcalTarget: kcalTarget) } }
  }

  private var kcalTarget: Double { signal?.signal.kcalTarget ?? 2200 }

  // MARK: - Bảng

  @ViewBuilder private var panel: some View {
    switch book.phase {
    case .loading:
      DSLoadingView()
    case .failed:
      DSErrorView(message: String(localized: "metric.loadFailed")) {
        Task { await book.load(kcalTarget: kcalTarget) }
      }
    // Cả tuần chưa có số: thẻ điểm ở trên đã nói cần gì, không thêm một thẻ chỉ có câu "chưa có ngày nào" (23/12).
    case .ready(let a) where !a.bars.contains(where: { !$0.missing }):
      EmptyView()
    case .ready(let a):
      DSCard {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          Text(verbatim: a.headline(lang))
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
          if !a.stats.isEmpty {
            HStack(spacing: DS.Spacing.lg) {
              ForEach(a.stats) { st in
                VStack(alignment: .leading, spacing: 2) {
                  Text(verbatim: st.label(lang))
                    .font(DS.TextStyle.caption)
                    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                  Text(verbatim: st.value(lang))
                    .font(DS.TextStyle.headline.monospacedDigit())
                    .foregroundStyle(DS.Color.foreground.swiftUI)
                }
                .accessibilityElement(children: .combine)
              }
            }
          }
          chart(a)
          if let onAsk {
          Button {
            onAsk(a.ask(lang))
          } label: {
            // Lối vào AI mang ký hiệu ASCND Intelligence như mọi chỗ AI (thay `sparkles`).
            Label {
              Text("metric.ask")
            } icon: {
              IntelligenceMark(size: 16)
            }
              .font(DS.TextStyle.footnote.weight(.semibold))
              .frame(minHeight: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          // Đọc cả câu sẽ hỏi.
          .accessibilityHint(Text(verbatim: a.ask(lang)))
          }
        }
      }
    }
  }

  /// Giấc ngủ và kcal có mục tiêu thật (đường ngang = 7 giờ / mục tiêu kcal): chưa đạt thì nhạt,
  /// đạt thì đậm (`GoalStyle`, Kiệt 04/12). Nhịp tim và sẵn sàng không có mục tiêu — đường ngang
  /// là trung bình — nên vẫn chỉ làm đậm cột hôm nay.
  private func barColor(_ b: MetricAnalysis.Bar, _ a: MetricAnalysis.Analysis) -> Color {
    let brand = DS.Color.brand.swiftUI
    switch (book.kind, a.baseline?.value) {
    case (.sleep, let t?):
      return GoalStyle.tint(brand, reached: b.value >= t)
    case (.kcal, let t?):
      return GoalStyle.tint(brand, reached: GoalStyle.kcalReached(b.value, target: t))
    default:
      return b.today ? brand : brand.opacity(GoalStyle.below)
    }
  }

  private func chart(_ a: MetricAnalysis.Analysis) -> some View {
    Chart {
      ForEach(a.bars) { b in
        BarMark(
          x: .value("day", b.date.description),
          y: .value("value", b.missing ? 0 : b.value)
        )
        .foregroundStyle(barColor(b, a))
        .cornerRadius(3)
      }
      if let base = a.baseline {
        RuleMark(y: .value("baseline", base.value))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .annotation(position: .top, alignment: .trailing) {
            // Nền nhỏ để chữ không lẫn vào cột (15/10, audit).
            Text(verbatim: base.label(lang))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .padding(.horizontal, 6)
              .padding(.vertical, 1)
              .background(DS.Color.card.swiftUI, in: Capsule())
          }
      }
    }
    .chartXAxis {
      AxisMarks(values: a.bars.map { $0.date.description }) { v in
        AxisValueLabel {
          if let d = v.as(String.self), let bar = a.bars.first(where: { $0.date.description == d }) {
            Text(verbatim: bar.weekday(lang))
              .font(DS.TextStyle.caption.weight(bar.today ? .bold : .regular))
              .foregroundStyle(bar.missing ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
          }
        }
      }
    }
    .chartYAxis(.hidden)
    .frame(height: 140)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: a.headline(lang)))
    .transaction { if reduceMotion { $0.animation = nil } }
  }
}

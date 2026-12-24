import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Words and numbers of gym strength, shared by the row on the photos page, its own page and the compare sheet.
///
/// Chữ số của "Sức mạnh": một chỗ, ba nơi dùng (hàng ở Ảnh tiến trình, trang riêng, tấm So sánh).
enum GymStrengthText {
  static func weight(_ kg: Double, _ unit: WeightUnit) -> String {
    "\(WeightTrendCard.number(unit.convert(kg).rounded())) \(unit.label)"
  }

  /// "+6%"; dưới nửa phần trăm coi như giữ mức.
  static func percent(_ pct: Double) -> String {
    let p = pct.rounded()
    return p == 0 ? String(localized: "strength.same") : WeightTrendCard.signed(p) + "%"
  }

  static func tint(_ pct: Double) -> Color {
    pct.rounded() > 0 ? DS.Color.readinessGreen.swiftUI : DS.Color.mutedForeground.swiftUI
  }
}

/// Hàng "Sức mạnh" ở Ảnh tiến trình: ảnh cho thấy dáng, hàng này cho thấy sức. Chưa đủ dữ liệu thì không hiện.
struct GymStrengthRow: View {
  let insights: InsightBook
  let today: LocalDate
  @Environment(\.weightUnit) private var unit
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let lifts = GymStrength.lifts(insights.performances, on: today)
    if !lifts.isEmpty {
      NavigationLink { GymStrengthView(insights: insights, today: today) } label: {
        HStack(spacing: 12) {
          if !typeSize.isAccessibilitySize { IconTile("dumbbell.fill", tint: DS.Color.metricRose.swiftUI) }
          VStack(alignment: .leading, spacing: 2) {
            Text("strength.title").font(DS.TextStyle.body.weight(.semibold)).foregroundStyle(DS.Color.foreground.swiftUI)
            Text(verbatim: lifts.prefix(2).map { "\($0.name) \(GymStrengthText.weight($0.best, unit))" }.joined(separator: " · "))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .multilineTextAlignment(.leading)
            if typeSize.isAccessibilitySize { percent(lifts) }
          }
          Spacer(minLength: 0)
          if !typeSize.isAccessibilitySize { percent(lifts) }
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        .padding(.vertical, DS.Spacing.md)
        .padding(.horizontal, DS.Spacing.card)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .dsCard()
      .accessibilityElement(children: .combine)
    }
  }

  @ViewBuilder private func percent(_ lifts: [GymStrength.Lift]) -> some View {
    if let change = GymStrength.change(lifts) {
      Text(verbatim: GymStrengthText.percent(change))
        .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
        .foregroundStyle(GymStrengthText.tint(change))
    }
  }
}

/// Thẻ "Sức mạnh" ở tab Tiến bộ (Kiệt 24/12: "đưa vào chỗ phù hợp và dễ biết hơn"). Đây là câu trả lời thẳng nhất cho
/// "mình có mạnh lên không", nên hiện số ngay ở trang chính: thay đổi chung, rồi ba bài đứng đầu.
struct GymStrengthCard: View {
  let lifts: [GymStrength.Lift]
  let open: () -> Void
  @Environment(\.weightUnit) private var unit
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Button(action: open) {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        HStack(alignment: .center, spacing: 12) {
          if !typeSize.isAccessibilitySize { IconTile("dumbbell.fill", tint: DS.Color.metricRose.swiftUI) }
          summary.frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        ForEach(lifts.prefix(3)) { l in
          RowDivider()
          lift(l)
        }
      }
      .padding(DS.Spacing.md)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .todayCard()
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier("progress.strength")
  }

  @ViewBuilder private var summary: some View {
    VStack(alignment: .leading, spacing: 2) {
      if lifts.isEmpty {
        Text("strength.empty").font(DS.TextStyle.headline)
        note("strength.empty.hint")
      } else if let change = GymStrength.change(lifts) {
        Text(verbatim: GymStrengthText.percent(change))
          .font(DS.TextStyle.number(28, .title).weight(.bold))
          .foregroundStyle(change.rounded() > 0 ? DS.Color.readinessGreen.swiftUI : DS.Color.foreground.swiftUI)
        note("strength.change")
      } else {
        Text("strength.soon").font(DS.TextStyle.headline)
        note("strength.soon.hint")
      }
    }
    .multilineTextAlignment(.leading)
    .fixedSize(horizontal: false, vertical: true)
  }

  private func note(_ key: LocalizedStringKey) -> some View {
    Text(key).font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }

  private func lift(_ l: GymStrength.Lift) -> some View {
    let row = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: DS.Spacing.sm))
    return row {
      Text(verbatim: l.name)
        .font(DS.TextStyle.body)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(verbatim: GymStrengthText.weight(l.best, unit)).font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
      if let pct = l.changePct {
        Text(verbatim: GymStrengthText.percent(pct))
          .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
          .foregroundStyle(GymStrengthText.tint(pct))
      }
    }
    .foregroundStyle(DS.Color.foreground.swiftUI)
  }
}

/// "Sức mạnh" (Kiệt 23/12): mức nâng tối đa ước tính của từng bài, tính từ chính các set đã ghi trong 90 ngày.
///
/// Chỉ so bạn với chính bạn. Không có bậc "người mới / nâng cao": app không có số liệu làm căn cứ, có cũng chỉ là đoán.
struct GymStrengthView: View {
  let insights: InsightBook
  let today: LocalDate
  @Environment(\.weightUnit) private var unit
  @Environment(\.dynamicTypeSize) private var typeSize

  private var lifts: [GymStrength.Lift] { GymStrength.lifts(insights.performances, on: today) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        if lifts.isEmpty {
          if insights.loaded {
            KoaEmptyCard(
              spot: .firstSession, title: String(localized: "strength.empty"), message: String(localized: "strength.empty.hint"))
          } else if insights.failure != nil {
            DSErrorView(message: String(localized: "eg.loadFailed")) { Task { await insights.refresh() } }
          } else {
            DSLoadingView()
          }
        } else {
          headline
          VStack(spacing: 0) {
            ForEach(Array(lifts.enumerated()), id: \.element.id) { i, l in
              if i > 0 { RowDivider() }
              if let item = ExerciseCompare.item(insights.history(for: l.name)) {
                NavigationLink {
                  ExerciseCompareDetail(item: item, insight: insights.insight(for: l.name))
                } label: {
                  row(l, opens: true)
                }
                .buttonStyle(.plain)
              } else {
                row(l, opens: false)
              }
            }
          }
          .dsCard()
          Text("strength.note")
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .padding(DS.Spacing.md)
    }
    .mainPage()
    .navigationTitle(Text("strength.title"))
    .navigationBarTitleDisplayMode(.large)
    .ascndPage()
    .refreshable { await insights.refresh() }
    .loadTask { if !insights.loaded { await insights.load() } }
  }

  private var headline: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let change = GymStrength.change(lifts) {
        Text(verbatim: GymStrengthText.percent(change))
          .font(DS.TextStyle.number(40, .largeTitle).weight(.bold))
          .foregroundStyle(change.rounded() > 0 ? DS.Color.readinessGreen.swiftUI : DS.Color.foreground.swiftUI)
        Text("strength.change").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      } else {
        Text("strength.soon").font(DS.TextStyle.headline)
        Text("strength.soon.hint").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Spacing.card)
    .dsCard()
    .accessibilityElement(children: .combine)
  }

  /// `opens`: bài chưa đủ buổi thì chưa có trang so sánh, nên không vẽ mũi tên.
  private func row(_ l: GymStrength.Lift, opens: Bool) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: l.name).font(DS.TextStyle.body.weight(.semibold)).multilineTextAlignment(.leading)
        if let x = l.perBodyweight {
          Text(String(localized: "strength.bodyweight \(x.formatted(.number.precision(.fractionLength(1)).locale(.app)))"))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        if typeSize.isAccessibilitySize { numbers(l, .leading) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if !typeSize.isAccessibilitySize {
        StrengthLine(values: insights.history(for: l.name).compactMap(\.bestE1rmKg))
          .frame(width: 64, height: 28)
          .accessibilityHidden(true)
        numbers(l, .trailing)
          .fixedSize()
          .frame(minWidth: 76, alignment: .trailing)
      }
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .opacity(opens ? 1 : 0)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 12)
    .frame(minHeight: 60)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  private func numbers(_ l: GymStrength.Lift, _ side: HorizontalAlignment) -> some View {
    VStack(alignment: side, spacing: 2) {
      Text(verbatim: GymStrengthText.weight(l.best, unit)).font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
      if let pct = l.changePct {
        Text(verbatim: GymStrengthText.percent(pct))
          .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
          .foregroundStyle(GymStrengthText.tint(pct))
      }
    }
  }
}

/// Đường nhỏ của một bài: mỗi buổi một điểm, chấm ở buổi mới nhất.
private struct StrengthLine: View {
  let values: [Double]

  var body: some View {
    Canvas { ctx, size in
      guard values.count > 1, let lo = values.min(), let hi = values.max() else { return }
      let span = max(hi - lo, hi * 0.02, 0.1)
      let mid = (hi + lo) / 2
      func at(_ i: Int) -> CGPoint {
        CGPoint(
          x: 3 + (size.width - 6) * Double(i) / Double(values.count - 1),
          y: size.height / 2 - (values[i] - mid) / span * (size.height - 8))
      }
      var line = Path()
      line.move(to: at(0))
      for i in 1..<values.count { line.addLine(to: at(i)) }
      let tint = DS.Color.metricRose.swiftUI
      ctx.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      let end = at(values.count - 1)
      ctx.fill(Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)), with: .color(tint))
    }
  }
}

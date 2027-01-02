import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// The only main card on Today during a break: when training resumes, the days left, and two ways out.
///
/// Thẻ "Đang tạm nghỉ" ở Hôm nay (Kiệt chọn mock A 01/01/2027): nói ngày tập lại, và thay luôn thẻ việc chính — trước
/// hai thẻ chồng nhau, một bảo nghỉ, một mời lên lịch. Chưa có lịch tuần thì dải nhỏ phía sau nhắc, không giục.
struct KoaPauseCard: View {
  let pause: KoaPause
  let today: LocalDate
  /// Chưa có lịch tuần: mở trang chọn lịch. `nil` = đã có lịch.
  var planAhead: (() -> Void)?
  let logFree: () -> Void
  let endEarly: () -> Void
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dynamicTypeSize) private var typeSize

  /// Dải ngày dài hơn thế này thì vạch quá mảnh, chỉ còn câu chữ.
  private static let maxBars = 15
  /// Từ số cột này trở lên thì chỉ ghi thứ ở hai đầu.
  private static let maxLabels = 7

  var body: some View {
    VStack(spacing: 0) {
      card.zIndex(1)
      if let planAhead { strip(planAhead) }
    }
  }

  private var card: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("dp.eyebrow.paused").eyebrow()
      Text(verbatim: backTitle)
        .font(DS.TextStyle.title)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      if pause.daysLeft(from: today) < Self.maxBars { days.padding(.vertical, DS.Spacing.xs) }
      Text("pause.card.what")
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
      DSButton(String(localized: "pause.card.end"), style: .secondary, action: endEarly)
        .accessibilityIdentifier("today.pause.end")
        .padding(.top, DS.Spacing.xs)
      Button(action: logFree) {
        Text("dp.title.logFree")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .frame(maxWidth: .infinity, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(DS.Color.primary.swiftUI)
      .accessibilityIdentifier("today.pause.logFree")
    }
    .padding([.horizontal, .top], DS.Spacing.card)
    .padding(.bottom, DS.Spacing.xs)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
    .background(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous).fill(DS.Color.background.swiftUI))
  }

  private var backTitle: String {
    // Nửa đêm UTC của ngày ấy, định dạng theo UTC — không lệch ngày theo múi giờ máy.
    var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).locale(.app)
    style.timeZone = TimeZone(identifier: "UTC")!
    let day = Date(timeIntervalSince1970: TimeInterval(pause.returnDay.daysSinceEpoch) * 86_400).formatted(style)
    return String(localized: "pause.sheet.back \(day)")
  }

  /// Hôm nay, những ngày nghỉ còn lại, rồi ngày tập lại.
  private var days: some View {
    let list = (0...pause.daysLeft(from: today)).map { today.adding(days: $0) }
    return HStack(alignment: .top, spacing: 6) {
      ForEach(list, id: \.self) { d in
        let isBack = d == pause.returnDay, isToday = d == today
        VStack(spacing: 6) {
          Capsule()
            .fill(
              isBack ? DS.Color.metricOrangeGraphic.swiftUI
                : isToday ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI.opacity(0.35))
            .frame(height: 5)
          if !typeSize.isAccessibilitySize, list.count <= Self.maxLabels || isBack || isToday {
            Text(verbatim: TodayPlanHero.narrowWeekday(d))
              .font(.caption.weight(isBack || isToday ? .semibold : .regular))
              .foregroundStyle(isBack || isToday ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
              .fixedSize()
          }
        }
        .frame(maxWidth: .infinity)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("pause.card.eyebrow \(pause.daysLeft(from: today))"))
  }

  /// Dải nằm sau thẻ, cùng kiểu với dải của `TodayOverloadStack`.
  private func strip(_ open: @escaping () -> Void) -> some View {
    let layout = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: DS.Spacing.sm))
    return Button(action: open) {
      layout {
        Text("pause.strip.noPlan").foregroundStyle(DS.Color.foreground.swiftUI)
        if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
        Text(verbatim: "\(String(localized: "pause.strip.plan")) ›").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .font(DS.TextStyle.footnote.weight(.semibold))
      .frame(maxWidth: .infinity, minHeight: TodayOverloadStack<EmptyView>.minPeek, alignment: .leading)
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, typeSize.isAccessibilitySize ? DS.Spacing.sm : 0)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("today.pause.plan")
    .padding(.top, DS.Radius.xl)
    .background {
      let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
      Color.clear.todayCard().overlay { shape.fill(.black.opacity(scheme == .dark ? 0.32 : 0.05)) }
    }
    .padding(.horizontal, DS.Spacing.sm)
    .padding(.top, -DS.Radius.xl)
  }
}

/// Chọn số ngày tạm nghỉ (1…14). Không hỏi lý do: nghỉ là việc của người dùng.
struct KoaPauseSheet: View {
  let today: LocalDate
  let start: (Int) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var days = 3

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      // Lối ra không nghỉ: chip "Huỷ" góc trên như mọi tấm (Kiệt duyệt mock 27/12), thay chữ mờ ở đáy.
      SheetChip(title: String(localized: "common.cancel")) { dismiss() }
        .accessibilityIdentifier("pause.cancel")
      Text("pause.sheet.title")
        .font(DS.TextStyle.title2.weight(.bold))
      Text("pause.sheet.body")
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
      daysPicker
      Text(String(localized: "pause.sheet.back \(returnDay)"))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Spacer(minLength: 0)
      DSButton(String(localized: "pause.sheet.start"), style: .primary) {
        start(days)
        dismiss()
      }
      .accessibilityIdentifier("pause.start")
    }
    .padding(DS.Spacing.lg)
    .mediumSheet()
  }

  /// Số ngày nghỉ. Chữ cỡ trợ năng: nhãn một dòng riêng, nút −/+ ở dòng dưới. Chung một hàng thì
  /// "Days off: 3" bị nút ép hẹp và cắt chữ (bộ kiểm a11y 04/11: "Text clipped", khung 82×19 ở cỡ
  /// thường). VoiceOver đọc nhãn ở nút −/+ như cũ, dòng chữ riêng không đọc lần hai.
  @ViewBuilder private var daysPicker: some View {
    let label = Text(String(localized: "pause.sheet.days \(days)")).font(DS.TextStyle.headline.monospacedDigit())
    if typeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        label
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityHidden(true)
        Stepper(value: $days, in: 1...KoaPause.maxDays) { label }
          .labelsHidden()
          .accessibilityIdentifier("pause.days")
      }
    } else {
      Stepper(value: $days, in: 1...KoaPause.maxDays) { label }
        .accessibilityIdentifier("pause.days")
    }
  }

  private var returnDay: String {
    KoaPause(from: today, days: days).returnDay.calendarDate.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(locale))
  }
}

/// Từ lần đổi buổi sang nghỉ thứ hai trong tuần (Kiệt duyệt 03/11): Koa gợi ý Tạm nghỉ, trạng thái
/// trung thực cho tuần bận hay mệt. Không trách, không trừ gì; bỏ qua được.
struct KoaSwapNudge: View {
  let build: Int
  let pause: () -> Void
  let dismiss: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(alignment: .top, spacing: DS.Spacing.sm) {
        MascotFigureView(emotion: .idle, wearsOwn: true, size: 48, animated: false, build: build)
          .accessibilityHidden(true)
        Text("swap.nudge.line")
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text("swap.nudge.why")
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
      DSButton(String(localized: "swap.nudge.pause"), style: .secondary, action: pause)
        .accessibilityIdentifier("today.swap.pause")
      Button(action: dismiss) {
        // cả dải 44 điểm nhận chạm, không chỉ phần chữ (nút `.plain`, xem `TodayPlanHero.minTap`)
        Text("swap.nudge.no")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .frame(maxWidth: .infinity, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(DS.Color.primary.swiftUI)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Spacing.md)
    .todayCard()
  }
}

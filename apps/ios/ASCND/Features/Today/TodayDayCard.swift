import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Một việc ghi được từ Today — màn ghi nào mở (`todo-card.tsx` của RN).
enum TodayTodo: String, CaseIterable, Identifiable {
  case meal, workout, sleep, bio, weight, water, mealPhoto, mealScan, mealManual
  var id: String { rawValue }
}

/// "Hôm nay của bạn" (18/10, chủ dự án duyệt mock A `today-one-log.html`): Ngủ ·
/// Bữa · Nước · Tập trong MỘT thẻ, một nút "Ghi cả ngày" mở một form điền sẵn
/// (`DayLogSheet`). Thay danh sách "Ngày của bạn". Ô vẫn chạm được để ghi riêng
/// từng việc như trước. Luật ô: `DayCheckIn`.
struct TodayDayCard: View {
  struct Tile: Identifiable {
    let item: DayCheckIn.Item
    let state: DayCheckIn.State
    /// Dòng số: đã ghi gì, hoặc gợi ý nút sẽ ghi gì.
    let detail: String
    /// Apple Health điền (chỉ giấc ngủ).
    var auto = false
    /// Đã ghi nhưng chưa tới mục tiêu ngày (chỉ Nước): huy hiệu "Đã ghi", không phải "Đã xong"
    /// (Kiệt 17/12: "đã xong chỉ dành cho việc đã hoàn thành mục tiêu").
    var belowGoal = false
    var id: DayCheckIn.Item { item }
  }

  let tiles: [Tile]
  /// Dòng phụ của ô Bữa: bữa kế tiếp theo kế hoạch ăn ("Tiếp theo: Bữa tối · Cơm").
  var planNext: String?
  /// Đã tập xong mà muốn ghi buổi phát sinh.
  var onExtraWorkout: (() -> Void)?
  /// Nút ghi nhanh trên thẻ Nước, ghi rõ lượng ("+ 8 oz") — chạm thẻ thì mở màn Nước
  /// để chọn lượng (Kiệt 22/10: chạm thẻ tự ghi mà không biết ghi bao nhiêu).
  /// "Lượng khác" bên cạnh: nhập đúng lượng đã uống (Kiệt 22/10).
  var quickWater: (label: String, add: () -> Void, custom: () -> Void)?
  /// "Ghi 23:00–7:00" trên thẻ Giấc ngủ: ghi đêm qua theo giờ quen, một chạm (Kiệt 22/10).
  var quickSleep: (label: String, log: () -> Void)?
  /// Lối nhanh trên thẻ Bữa (Kiệt 22/10): chụp món, quét mã vạch, nhập tay — mở
  /// thẳng bước ấy của màn ghi bữa.
  var mealQuick: ((TodayTodo) -> Void)?
  /// Ô ghi cân, luôn hiện dưới dải thẻ (Kiệt 03/12: thay thanh "Kể cho Koa…", ghi cân ở
  /// đây thay vì ở Tiến bộ); `nil` = ẩn.
  var weighIn: (detail: String, done: Bool)?
  let onTap: (DayCheckIn.Item) -> Void
  var onWeight: () -> Void = {}
  /// Không gian zoom của Hôm nay: ô và ô cân phóng thành màn ghi của chúng (03/12).
  var zoom: Namespace.ID?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.pageWidth) private var page
  // Chữ của thẻ lớn theo Dynamic Type (#795 đợt 2c: bộ kiểm accessibility báo cỡ cố định). Tên theo
  // cỡ ở mức chữ mặc định, đúng bản thiết kế đã duyệt: ở mặc định thẻ không đổi.
  @ScaledMetric(relativeTo: .caption2) private var pt11: CGFloat = 11
  @ScaledMetric(relativeTo: .caption) private var pt12: CGFloat = 12
  @ScaledMetric(relativeTo: .footnote) private var pt13: CGFloat = 13
  @ScaledMetric(relativeTo: .subheadline) private var pt14: CGFloat = 14
  @ScaledMetric(relativeTo: .subheadline) private var pt15: CGFloat = 15
  @ScaledMetric(relativeTo: .title2) private var pt22: CGFloat = 22

  private var states: [DayCheckIn.Item: DayCheckIn.State] {
    Dictionary(uniqueKeysWithValues: tiles.map { ($0.item, $0.state) })
  }

  var body: some View {
    let progress = DayCheckIn.progress(states)
    let pending = progress.done < progress.total
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(alignment: .firstTextBaseline) {
        Text("day.card.title")
          .font(DS.TextStyle.title)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .accessibilityAddTraits(.isHeader)
        Spacer()
        Text(verbatim: String(localized: "day.card.progress \("\(progress.done)/\(progress.total)")"))
          .font(.system(size: pt13, weight: pending ? .regular : .bold))
          .contentTransition(.numericText(value: Double(progress.done)))
          .animation(DSMotion.animation(DSMotion.count, reduceMotion: reduceMotion), value: progress.done)
          .foregroundStyle(pending ? DS.Color.mutedForeground.swiftUI : DS.Color.readinessGreen.swiftUI)
      }
      .padding(.horizontal, 4)
      if page == .compact {
        // Dải thẻ vuốt ngang như "Đánh giá" của Apple Health (Kiệt 22/10): mỗi việc một
        // thẻ lớn, thẻ sau ló ở mép phải; không gộp trong một khung.
        ScrollView(.horizontal) {
          // HStack (bốn thẻ) + fixedSize dọc: mọi thẻ cao bằng thẻ cao nhất.
          HStack(alignment: .top, spacing: 12) {
            ForEach(tiles) { t in
              tile(t)
                .containerRelativeFrame(.horizontal) { w, _ in w * 0.86 }
            }
          }
          .fixedSize(horizontal: false, vertical: true)
          .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
      } else {
        // iPad, iPhone Duo mở: đủ chỗ cho cả bốn việc cùng lúc, không phải vuốt (22/12).
        TwoColumns(spacing: 12) { ForEach(tiles) { tile($0) } }
      }
      if let weighIn {
        weightRow(weighIn)
      }
    }
  }

  /// Ô kiểu thẻ đánh giá của Apple Health (Kiệt 22/10): cảnh Koa ở trên, dải màu
  /// của mục bên dưới — "Giấc ngủ ›", số đã ghi (hay gợi ý), dòng trạng thái.
  private func tile(_ t: Tile) -> some View {
    let color = Self.color(t.item)
    let detail = t.detail.prefix(1).uppercased() + t.detail.dropFirst()
    return VStack(alignment: .leading, spacing: 0) {
      Button { onTap(t.item) } label: {
        VStack(alignment: .leading, spacing: 0) {
          // Khung cố định, ảnh `.fill` phủ lên — ảnh không đẩy giãn ô.
          Color.clear
            .aspectRatio(638 / 384, contentMode: .fit)
            .overlay {
              picture(t)
            }
            .clipped()
          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
              Text(verbatim: Self.name(t.item))
                .font(.system(size: pt15, weight: .semibold))
              Image(systemName: "chevron.right")
                .font(.system(size: pt12, weight: .bold))
            }
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            Text(verbatim: detail)
              .font(.system(size: pt22, weight: .bold).monospacedDigit())
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .lineLimit(1).minimumScaleFactor(0.7)
              // Số lăn như ở Dinh dưỡng khi vừa ghi ("8 / 65 oz" → "16 / 65 oz") — Kiệt 22/10.
              .dsCount(value: t.detail, reduceMotion: reduceMotion)
            // Không lặp: số liệu đã là "Chưa ghi" thì bỏ dòng trạng thái.
            if Self.badgeText(t)?.lowercased() != t.detail.lowercased() { status(t) }
            if t.item == .meal, let planNext {
              Label(planNext, systemImage: "list.bullet.clipboard")
                .font(.system(size: pt11, weight: .semibold))
                .foregroundStyle(DS.Color.metricOrangeGraphic.swiftUI)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                // Trong dải cuộn ngang, nhãn được đo hai dòng nhưng vẽ một dòng rồi cắt (ảnh
                // `todayDayCardMeal.largeType` lượt đầu): cố định chiều dọc để chữ xuống dòng thật.
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          .padding(.horizontal, 16)
          .padding(.top, 12)
          .padding(.bottom, hasChip(t) ? 4 : 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle(scale: 0.97))
      // Ô phóng thành màn ghi của nó, đóng thì thu về đúng ô (Kiệt 03/12: chỗ nào liên kết thì liền mạch).
      .modifier(ZoomSource(id: "tile.\(t.item)", space: zoom))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: Self.name(t.item)))
      .accessibilityValue(Text(verbatim: [Self.badgeText(t), t.detail].compactMap { $0 }.joined(separator: ", ")))
      .accessibilityAddTraits(.isButton)
      .accessibilityIdentifier("today.tile.\(t.item)")
      // Hàng nút nhanh dính đáy thẻ — thẻ Nước và thẻ Bữa thẳng hàng (Kiệt 22/10).
      Spacer(minLength: 0)
      if t.item == .sleep, t.state != .done, let quickSleep {
        chip(quickSleep.label, systemImage: "moon.zzz.fill", color: color, id: "today.sleep.quick", action: quickSleep.log)
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
      }
      if t.item == .water, let quickWater {
        chipRow {
          chip(quickWater.label, color: color, id: "today.water.add", action: quickWater.add)
          chip(String(localized: "water.custom"), systemImage: "pencil", color: color, id: "today.water.custom", action: quickWater.custom)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
      }
      if t.item == .meal, let mealQuick {
        chipRow {
          chip(String(localized: "day.meal.photo"), systemImage: "camera.fill", color: color, id: "today.meal.photo") { mealQuick(.mealPhoto) }
          chip(String(localized: "day.meal.scan"), systemImage: "barcode.viewfinder", color: color, id: "today.meal.scan") { mealQuick(.mealScan) }
          chip(String(localized: "day.meal.manual"), systemImage: "square.and.pencil", color: color, id: "today.meal.manual") { mealQuick(.mealManual) }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
      }
      // Đã tập xong: nút riêng ghi buổi phát sinh (19/10, chủ dự án).
      if t.item == .workout, t.state == .done, let onExtraWorkout {
        chip(String(localized: "day.workout.extra"), color: color, id: "today.workout.extra", action: onExtraWorkout)
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    // Dải dưới ngả màu của mục, như dải tím dưới hình của Apple Health.
    .background(color.opacity(0.14))
    .background(DS.Color.card.swiftUI)
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    // Bóng từ hình, không từ nội dung (05/12, "tụt fps") — xem `DSOuterShadow`.
    .background {
      DSOuterShadow(shape: RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous), color: .black.opacity(0.05), radius: 6, y: 2)
    }
  }

  private func hasChip(_ t: Tile) -> Bool {
    (t.item == .water && quickWater != nil) || (t.item == .meal && mealQuick != nil) || (t.item == .sleep && t.state != .done && quickSleep != nil) || (t.item == .workout && t.state == .done && onExtraWorkout != nil)
  }

  /// Hàng nút nhanh của thẻ: một hàng như thiết kế; chữ cỡ trợ năng thì xếp dọc, không cắt chữ.
  ///
  /// Ba nút của thẻ Bữa không vừa một hàng ở màn 390 điểm bằng tiếng Anh: "Barcode" bị cắt thành
  /// "Barco…" (ảnh `todayDayCardMeal.light`, 03/11), và "Mã vạch" thành "Mã v…" ở máy 375 điểm (22/12).
  /// Chật thì khoảng cách giữa nút còn 4, rồi CẢ HÀNG thu nhỏ cùng một nấc (tới 82%), không để mỗi nút một cỡ
  /// chữ. Vẫn không vừa (tiếng dài ở máy hẹp, hai cột trên iPhone Duo) mới bỏ biểu tượng, giữ trọn chữ.
  @ViewBuilder private func chipRow<Chips: View>(@ViewBuilder _ chips: () -> Chips) -> some View {
    if typeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 0) { chips() }
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { chips() }
        HStack(spacing: 4) { chips() }
        HStack(spacing: 4) { chips() }.environment(\.chipScale, 0.94)
        HStack(spacing: 4) { chips() }.environment(\.chipScale, 0.88)
        HStack(spacing: 4) { chips() }.environment(\.chipScale, 0.82)
        HStack(spacing: 4) { chips() }.labelStyle(.titleOnly).environment(\.chipScale, 0.94)
      }
    }
  }

  /// Nút phụ trên thẻ: "+ Buổi phát sinh", "+ 8 oz".
  private func chip(
    _ text: String, systemImage: String = "plus", color: Color, id: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Label(text, systemImage: systemImage)
        .modifier(ChipText(size: pt13))
        .foregroundStyle(color)
        .frame(minHeight: 30)
        .background(color.opacity(0.16), in: Capsule())
        .frame(minHeight: 44, alignment: .leading)
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityIdentifier(id)
  }

  /// "✓ Đã xong" · "✓ Đã ghi" (chưa tới mục tiêu) · "◌ Chưa ghi" · "Nghỉ" · "Apple Health".
  private func status(_ t: Tile) -> some View {
    HStack(spacing: 5) {
      switch t.state {
      case .partial:
        Image(systemName: "checkmark.circle").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      case .done where t.belowGoal:
        Image(systemName: "checkmark.circle").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      case .done:
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(.white, DS.Color.readinessGreen.swiftUI)
      case .todo:
        Image(systemName: "circle.dashed").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      case .rest:
        Image(systemName: "moon.zzz.fill").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Text(verbatim: (Self.badgeText(t) ?? "").prefix(1).uppercased() + (Self.badgeText(t) ?? "").dropFirst())
        .foregroundStyle(t.state == .done && !t.belowGoal ? DS.Color.readinessGreen.swiftUI : DS.Color.mutedForeground.swiftUI)
    }
    .font(.system(size: pt14, weight: .semibold))
    .accessibilityHidden(true)
  }

  /// Ảnh của thẻ; ngày nghỉ là cảnh nghỉ, không phải Koa nâng tạ (22/12).
  @ViewBuilder private func picture(_ t: Tile) -> some View {
    if t.item == .workout, t.state == .rest {
      RestDayScene()
    } else {
      Image(Self.scene(t.item))
        .resizable()
        .scaledToFill()
        .accessibilityHidden(true)
    }
  }

  static func scene(_ i: DayCheckIn.Item) -> String {
    switch i {
    case .sleep: "DaySleepScene"
    case .meal: "DayMealScene"
    case .water: "DayWaterScene"
    case .workout: "DayWorkoutScene"
    }
  }

  /// Ô ghi cân (Kiệt 03/12): cùng viên kính, cùng cỡ với thanh "Kể cho Koa…" cũ, nằm đúng
  /// chỗ ấy. Chạm mở màn ghi cân; đã cân hôm nay thì hiện số và dấu xong.
  private func weightRow(_ w: (detail: String, done: Bool)) -> some View {
    Button(action: onWeight) {
      HStack(spacing: 10) {
        Image(systemName: "scalemass.fill")
          .font(.system(size: pt13, weight: .semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(width: 28, height: 28)
          .background(DS.Color.foreground.swiftUI.opacity(0.08), in: Circle())
          .accessibilityHidden(true)
        // Chữ lớn (AX): tên và chi tiết xếp hai dòng — cùng hàng thì chi tiết bị cắt "…".
        let stack = typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
        stack {
          Text("today.todo.weight")
            .font(.system(size: pt15, weight: .semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Text(verbatim: w.detail)
            .font(.system(size: pt15).monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
        }
        Spacer(minLength: 0)
        if w.done {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.white, DS.Color.readinessGreen.swiftUI)
        } else {
          Image(systemName: "plus")
            .font(.system(size: pt13, weight: .bold))
            .foregroundStyle(DS.Color.background.swiftUI)
            .frame(width: 28, height: 28)
            .background(DS.Color.foreground.swiftUI, in: Circle())
        }
      }
      .padding(.horizontal, 12)
      .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .glassComposer(radius: 26)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("today.weight")
    // Ô phóng thành màn ghi cân, như các ô của dải thẻ (03/12).
    .modifier(ZoomSource(id: "weight", space: zoom))
  }

  // MARK: - Bảng

  static func name(_ i: DayCheckIn.Item) -> String {
    switch i {
    case .sleep: String(localized: "today.sig.sleep")
    case .meal: String(localized: "today.sig.meal")
    case .water: String(localized: "today.sig.water")
    case .workout: String(localized: "today.sig.workout")
    }
  }

  static func color(_ i: DayCheckIn.Item) -> Color {
    switch i {
    case .sleep: DS.Color.metricPurple.swiftUI
    case .meal: DS.Color.metricOrangeGraphic.swiftUI
    case .water: DS.Color.metricCyan.swiftUI
    case .workout: DS.Color.metricRose.swiftUI
    }
  }

  static func badgeText(_ t: Tile) -> String? {
    switch t.state {
    case .partial: String(localized: "day.tile.logged")
    case .done where t.belowGoal: String(localized: "day.tile.logged")
    case .done: t.auto ? String(localized: "day.tile.auto") : String(localized: "today.tube.done")
    case .todo: String(localized: "day.tile.todo")
    case .rest: String(localized: "day.tile.rest")
    }
  }
}

extension EnvironmentValues {
  /// Nấc thu nhỏ chung của một hàng nút nhanh (`TodayDayCard.chipRow`).
  @Entry fileprivate var chipScale: CGFloat = 1
}

/// Chữ và lề ngang của nút nhanh, theo nấc chung của cả hàng.
private struct ChipText: ViewModifier {
  let size: CGFloat
  @Environment(\.chipScale) private var scale

  func body(content: Content) -> some View {
    content
      .font(.system(size: size * scale, weight: .semibold))
      .lineLimit(1).minimumScaleFactor(0.8)
      .padding(.horizontal, 12 * scale)
  }
}

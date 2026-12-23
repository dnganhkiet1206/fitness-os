import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// "Eat like yesterday" pill next to the "Today's meals" title: copies all of yesterday's meals
/// with one tap; tapping again undoes the copy. Hidden when yesterday has nothing to copy.
///
/// "Ăn như hôm qua" (Kiệt 13/12: "có tới 3 chỗ log và 2 chỗ log trùng nhau"): danh sách "Ghi nhanh
/// bữa quen" bỏ hẳn — bữa quen của từng khung giờ nằm ngay trong "Bữa ăn hôm nay"
/// (`DayMealsSection`), còn chép cả ngày hôm qua thành nút nhỏ cạnh tiêu đề. Cùng logic với bản cũ:
/// `MealLogger.copyYesterday` + `undo`, khoá chạm liên tục (Kiệt 11/12).
struct EatLikeYesterdayButton: View {
  let userId: String
  /// Hôm nay đã có bữa: không còn gì để chép (trừ khi vừa chép, nút còn để hoàn tác).
  var todayHasMeals = false
  /// Ghi / hoàn tác xong (vào hàng chờ): trang đọc lại số của hôm nay.
  let onLogged: () -> Void
  @Environment(AppServices.self) private var services
  @State private var logger: MealLogger?
  /// Các bữa vừa chép (giữ để nút còn hiện trạng thái "đã chép").
  @State private var copiedMeals: [MealLog.RecentMeal]?
  /// Đổi mỗi lần hoàn tác — rung nhẹ.
  @State private var undoTick = 0
  /// Đổi khi sang ngày mới: dựng lại sổ, "hôm qua" cũng đổi.
  @State private var day = 0
  /// Một lần chạm đang ghi / hoàn tác: chạm thứ hai bị bỏ qua.
  @State private var busy = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var motion: Animation? { DSMotion.animation(.snappy, reduceMotion: reduceMotion) }
  private var yesterday: [MealLog.RecentMeal] { copiedMeals ?? logger?.yesterdayMeals ?? [] }
  private var copied: Bool { copiedMeals != nil }

  var body: some View {
    // Khung luôn có mặt: `.task` gắn lên `Group` rỗng không bao giờ chạy (soát simulator 03/12).
    ZStack {
      if copied || (!yesterday.isEmpty && !todayHasMeals) { pill.transition(.opacity) }
    }
    .sensoryFeedback(.success, trigger: copiedMeals != nil)
    .sensoryFeedback(.impact(weight: .light), trigger: undoTick)
    .onNewDay { day += 1 }
    .loadTask(id: "\(userId)|\(day)") {
      let l = services.makeMealLogger(userId: userId, date: nil, mealType: nil)
      logger = l
      copiedMeals = nil
      await l?.loadRecents()
    }
  }

  private var pill: some View {
    let meal = MascotRoomView.signalColor(.meal)
    return Button {
      guard !busy else { return }
      busy = true
      Task {
        if copied { await undoCopy() } else { await copy() }
        busy = false
      }
    } label: {
      HStack(spacing: 6) {
        Image(systemName: copied ? "checkmark" : "arrow.uturn.backward")
          .font(.caption.weight(.bold))
          .contentTransition(.symbolEffect(.replace))
        Text("meal.yesterday.title")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .foregroundStyle(copied ? Color.white : meal)
      .padding(.horizontal, 12)
      .frame(minHeight: 32)
      .background(Capsule().fill(copied ? meal : meal.opacity(0.14)))
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.96))
    .disabled(busy || (logger?.saving ?? false))
    .accessibilityIdentifier("nutrition.again.yesterday")
    .accessibilityValue(Text(verbatim: "\(YesterdayMealsCard.names(yesterday)) · \(YesterdayMealsCard.kcal(yesterday))"))
    .accessibilityHint(copied ? Text("quicklog.again.undo.hint") : Text(verbatim: ""))
  }

  private func copy() async {
    guard let logger else { return }
    let meals = logger.yesterdayMeals
    if case .queued = await logger.copyYesterday(online: services.sync.online) {
      withAnimation(motion) { copiedMeals = meals }
      logger.startNext()
      Telemetry.capture(.eatLikeYesterday)
      AccessibilityNotification.Announcement(String(localized: "meal.yesterday.done")).post()
      onLogged()
    }
  }

  /// Bấm lại: huỷ cả lần chép.
  private func undoCopy() async {
    guard let logger, !logger.copiedIds.isEmpty else { return }
    if case .queued = await logger.undo(logger.copiedIds, online: services.sync.online) {
      withAnimation(motion) { copiedMeals = nil }
      undoTick += 1
      AccessibilityNotification.Announcement(String(localized: "quicklog.again.undone")).post()
      onLogged()
    }
  }
}

/// The meal ring shared by "Quick log your usual meals" and "Today's meals": faint ring = not
/// logged, green check = just logged, solid glowing ring = logged.
///
/// Vòng bữa dùng chung cho "Ghi nhanh bữa quen" và "Bữa ăn hôm nay" (Kiệt 11/12: lấy Ghi nhanh làm
/// mẫu cho Bữa ăn hôm nay). Chưa ghi = nền cam nhạt, biểu tượng cam; vừa ghi = ✓ xanh; đã ghi = vòng
/// cam đặc có quầng. 34pt.
struct QuickLogGlyph: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let symbol: String
  let done: Bool
  var flash = false
  /// Số lần khung bữa đã ghi hôm nay; từ 2 trở lên hiện số nhỏ ở góc vòng (Kiệt 11/12: ghi nhanh một
  /// bữa đã có trong "Bữa ăn hôm nay" thì bữa ấy ghi 2 lần — phải thấy số 2).
  var count = 0

  var body: some View {
    let meal = MascotRoomView.signalColor(.meal)
    let green = DS.Color.readinessGreen.swiftUI
    // Hiệu ứng ✓ (symbol replace): biểu tượng bữa biến thành ✓ trên nền xanh, rồi biến ngược về
    // biểu tượng bữa trên vòng cam sáng.
    ZStack {
      Circle().fill(flash ? green : done ? meal : meal.opacity(0.14))
        .shadow(color: done && !flash ? meal.opacity(0.55) : .clear, radius: done && !flash ? 6 : 0)
      Image(systemName: flash ? "checkmark" : symbol)
        .font(.system(size: flash ? 15 : 14, weight: flash ? .bold : .semibold))
        .foregroundStyle(done || flash ? Color.white : meal)
        .contentTransition(.symbolEffect(.replace))
    }
    .frame(width: 34, height: 34)
    .overlay(alignment: .topTrailing) {
      if count >= 2 {
        // Nền màu chữ, số màu nền: luôn tương phản ở cả sáng lẫn tối (trước đây chữ trắng trên nền
        // màu chữ — chế độ tối thành trắng trên trắng; Kiệt 11/12: "số bị khó đọc quá").
        Text(verbatim: "\(count)")
          .font(.system(size: 12, weight: .heavy, design: .rounded).monospacedDigit())
          .foregroundStyle(DS.Color.background.swiftUI)
          .padding(.horizontal, 5)
          .frame(minWidth: 19, minHeight: 19)
          .background(DS.Color.foreground.swiftUI, in: Capsule())
          .overlay(Capsule().stroke(DS.Color.card.swiftUI, lineWidth: 2))
          .offset(x: 7, y: -7)
          .contentTransition(.numericText())
          .transition(.scale.combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? nil : .snappy, value: count)
    .accessibilityHidden(true)
  }
}

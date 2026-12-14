import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// "Eat again" on the Nutrition page: copy all of yesterday's meals, or re-log one of the last
/// three meals, with a single tap. Hidden when there is nothing to repeat.
///
/// "Ăn lại" (15/10, audit giữ chân — ghi bữa quá nhiều bước). Trước 03/12 nằm trong bảng Ghi
/// nhanh; Kiệt gỡ dải Ghi nhanh (03/12) nên chuyển nguyên về trang Dinh dưỡng, dưới ô "Bạn vừa ăn
/// gì?". Cùng logic: `MealLogger.copyYesterday` / `repeatMeal` + `save`, cùng khoá chuỗi.
struct EatAgainSection: View {
  let userId: String
  /// Ghi xong (vào hàng chờ): trang đọc lại số của hôm nay.
  let onLogged: () -> Void
  @Environment(AppServices.self) private var services
  @State private var logger: MealLogger?
  /// "Ăn như hôm qua" đã chép: các bữa vừa chép (giữ để hàng còn hiện dấu tích).
  @State private var copiedMeals: [MealLog.RecentMeal]?
  /// Các bữa đã "ăn lại" lần này: id bữa gần đây → id bữa vừa ghi (để hoàn tác).
  @State private var logged: [String: String] = [:]
  /// Đổi mỗi lần hoàn tác — rung nhẹ.
  @State private var undoTick = 0
  /// Đã đọc xong bữa gần đây: trước đó mục giữ sẵn chỗ (khung mờ), để trang không bị đẩy xuống lúc
  /// người dùng đang định chạm (Kiệt 04/12: "thiết kế ... để người dùng đỡ log nhầm").
  @State private var loaded = false
  /// Hàng vừa ghi đang hiện ✓ xanh (định danh hàng); ✓ mờ dần rồi vòng sáng lên.
  @State private var flashing: Set<String> = []
  /// Một lần chạm đang ghi / hoàn tác. Đặt ngay lúc chạm (trước khi `Task` chạy), nên chạm liên tục
  /// không chạy chồng lên sổ dùng chung — chạm thứ hai từng ghi đè món của lần đầu hay ghi trùng
  /// (Kiệt 11/12: "bấm nhanh liên tục dữ liệu có thể hiện sai").
  @State private var busy = false
  /// Lượt ✓ mới nhất của mỗi hàng: ✓ cũ hết giờ không xoá ✓ của lần chạm sau.
  @State private var flashTurn: [String: Int] = [:]
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Đổi trạng thái hàng; Giảm chuyển động thì đổi tức thì.
  private var motion: Animation? { DSMotion.animation(.snappy, reduceMotion: reduceMotion) }
  /// ✓ mờ dần; Giảm chuyển động thì chỉ đổi, không mờ dần.
  private var fade: Animation? { DSMotion.animation(.easeOut(duration: 0.6), reduceMotion: reduceMotion) }
  /// Khung giữ chỗ nhường cho hàng thật — token lò xo `fastState` (0,2 s như cũ; 12/12 thay
  /// `easeOut` viết tay để khối cao lên cùng nhịp với phần còn lại của app).
  private var reveal: Animation? { DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion) }
  /// Chữ mẫu của khung giữ chỗ — luôn bị `redacted` che, không ai đọc được, chỉ để hàng mờ cao đúng
  /// bằng hàng thật (không phải chữ hiện cho người dùng nên không cần dịch).
  private static let sampleTitle = "Bữa tối"
  private static let sampleLine = "Salmon Bowl · 720 kcal"

  var body: some View {
    // Khung luôn có mặt (kể cả khi chưa có gì để ăn lại): `.task` gắn lên `Group` rỗng không bao
    // giờ chạy, nên mục không bao giờ tải (soát simulator 03/12).
    VStack(spacing: 0) {
      if !loaded {
        placeholder
      } else if showsRepeats {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
          header
          rows.todayCard()
        }
        .transition(.opacity)
      }
    }
    .sensoryFeedback(.success, trigger: logged.count)
    .sensoryFeedback(.success, trigger: copiedMeals != nil)
    .sensoryFeedback(.impact(weight: .light), trigger: undoTick)
    .task(id: userId) {
      let l = services.makeMealLogger(userId: userId, date: nil, mealType: nil)
      logger = l
      copiedMeals = nil
      logged = [:]
      await l?.loadRecents()
      withAnimation(reveal) { loaded = true }
    }
  }

  private var header: some View {
    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
      Text("quicklog.again")
        .font(DS.TextStyle.caption.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      // Kiệt 04/12: "thêm dòng chú thích để người dùng bt" — hàng không còn nút riêng.
      Text("quicklog.again.hint")
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .multilineTextAlignment(.trailing)
    }
    .padding(.horizontal, 4)
  }

  /// Khung giữ chỗ khi đang đọc: cùng tiêu đề và bốn hàng mờ cao như hàng thật (bữa hôm qua + ba bữa
  /// gần đây — trường hợp thường gặp), nên khi dữ liệu tới trang gần như không xê dịch.
  private var placeholder: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      header
      VStack(spacing: 0) {
        ForEach(0..<4, id: \.self) { _ in
          HStack(spacing: 12) {
            Circle().fill(DS.Color.mutedForeground.swiftUI.opacity(0.12)).frame(width: 34, height: 34)
            // Chữ thật cùng cỡ với hàng thật, che bằng `redacted`: cao đúng bằng hàng thật.
            VStack(alignment: .leading, spacing: 2) {
              Text(verbatim: Self.sampleTitle).font(.system(size: 17, weight: .semibold))
              Text(verbatim: Self.sampleLine).font(DS.TextStyle.caption)
            }
            .redacted(reason: .placeholder)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.5))
            Spacer(minLength: 0)
          }
          .padding(.horizontal, DS.Spacing.md)
          .padding(.vertical, 10)
          .frame(minHeight: 56)
        }
      }
      .todayCard()
    }
    .accessibilityHidden(true)
  }

  private var rows: some View {
    VStack(spacing: 0) {
      if !yesterday.isEmpty || copiedYesterday {
        row(
          symbol: "arrow.uturn.backward",
          done: copiedYesterday,
          flash: flashing.contains("nutrition.again.yesterday"),
          title: String(localized: "meal.yesterday.title"),
          subtitle: YesterdayMealsCard.names(yesterday),
          trailing: YesterdayMealsCard.kcal(yesterday),
          id: "nutrition.again.yesterday"
        ) { tap { copiedYesterday ? await undoYesterday() : await copyYesterday() } }
        .disabled(busy || (logger?.saving ?? false))
      }
      ForEach(Array(recentMeals.enumerated()), id: \.element.id) { i, m in
        VStack(spacing: 0) {
          if i > 0 || !yesterday.isEmpty || copiedYesterday {
            Divider().padding(.leading, 60).opacity(0.6)
          }
          row(
            symbol: MealSlotGlyph.symbol(m.mealType),
            done: logged[m.id] != nil,
            flash: flashing.contains("nutrition.again.\(m.id)"),
            title: DiaryView.mealName(m.mealType),
            subtitle: m.foods.map { $0.food.name }.joined(separator: ", "),
            trailing: "\(DiaryView.whole(m.kcal)) kcal",
            id: "nutrition.again.\(m.id)",
            label: Text("quicklog.again.a11y \(DiaryView.mealName(m.mealType)) \(DiaryView.whole(m.kcal))")
          ) { tap { logged[m.id] != nil ? await undo(m) : await relog(m) } }
          // Mỗi hàng ghi riêng (Kiệt 04/12: "sao mấy nút này k bấm đc"); bấm lại hàng đã ghi để
          // hoàn tác (Kiệt 04/12: "cho bấm lại 1 lần nữa để hoàn tác"). Chỉ khoá khi đang ghi.
          .disabled(busy || (logger?.saving ?? false))
        }
      }
    }
  }

  /// Bữa có năng lượng thật — bữa chỉ có nước / đồ uống 0 kcal không phải "bữa để ăn lại" (16/10).
  private var recentMeals: [MealLog.RecentMeal] {
    Array((logger?.recentMeals ?? []).filter { $0.kcal > 0 }.prefix(3))
  }

  private var yesterday: [MealLog.RecentMeal] { copiedMeals ?? logger?.yesterdayMeals ?? [] }
  private var copiedYesterday: Bool { copiedMeals != nil }
  private var showsRepeats: Bool { !yesterday.isEmpty || copiedYesterday || !recentMeals.isEmpty }


  /// Một hàng "Ăn lại": chạm cả hàng để ghi, chạm lại để hoàn tác. Không có nút riêng (Kiệt 04/12:
  /// "nhiều nút quá nhìn sợ, bấm 1 hàng bên này để log là đc rồi"); trạng thái nằm ở vòng bên trái
  /// (Kiệt 04/12: "dấu tích xanh hiện lên sau đó mờ dần đi và vòng đó sáng lên"): chưa ghi = vòng mờ
  /// (nền cam nhạt, biểu tượng cam); vừa chạm = ✓ xanh; ✓ mờ dần còn vòng cam đặc có quầng = đã ghi
  /// — như khung bữa đã có món của "Bữa ăn hôm nay". Cỡ chữ, vòng 34pt và lề như khung bữa.
  private func row(
    symbol: String, done: Bool, flash: Bool, title: String, subtitle: String, trailing: String, id: String,
    label: Text? = nil, action: @escaping () -> Void
  ) -> some View {
    return Button(action: action) {
      HStack(spacing: 12) {
        // Hiệu ứng ✓ cũ (symbol replace) giữ nguyên: biểu tượng bữa biến thành ✓ trên nền xanh, rồi
        // biến ngược về biểu tượng bữa trên vòng cam sáng.
        QuickLogGlyph(symbol: symbol, done: done, flash: flash)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: title)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
          if !subtitle.isEmpty {
            Text(verbatim: subtitle)
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .lineLimit(1)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // kcal là số riêng bên phải, cỡ đọc được (Kiệt 11/12: "số bị khó đọc quá").
        Text(verbatim: trailing)
          .font(.system(size: 15, weight: .semibold).monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
          .fixedSize()
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .accessibilityIdentifier(id)
    .accessibilityLabel(label ?? Text(verbatim: title))
    .accessibilityValue(done ? Text("quicklog.again.done") : Text(verbatim: ""))
    .accessibilityHint(done ? Text("quicklog.again.undo.hint") : Text(verbatim: ""))
  }

  /// Chạy một lần chạm; chạm khi lần trước chưa xong thì bỏ qua (hàng đang khoá).
  private func tap(_ work: @escaping @MainActor () async -> Void) {
    guard !busy else { return }
    busy = true
    Task {
      await work()
      busy = false
    }
  }

  private func copyYesterday() async {
    guard let logger else { return }
    let meals = logger.yesterdayMeals
    if case .queued = await logger.copyYesterday(online: services.sync.online) {
      withAnimation(motion) { copiedMeals = meals }
      logger.startNext()
      flash("nutrition.again.yesterday")
      Telemetry.capture(.eatLikeYesterday)
      AccessibilityNotification.Announcement(String(localized: "meal.yesterday.done")).post()
      changed()
    }
  }

  private func relog(_ m: MealLog.RecentMeal) async {
    guard let logger else { return }
    logger.startNext()
    logger.repeatMeal(m, keepingType: true)
    if case .queued = await logger.save(online: services.sync.online), let id = logger.savedId {
      withAnimation(motion) { logged[m.id] = id }
      logger.startNext()
      flash("nutrition.again.\(m.id)")
      Telemetry.capture(.eatAgainUsed)
      AccessibilityNotification.Announcement(String(localized: "quicklog.again.done")).post()
      changed()
    }
  }

  /// Bấm lại hàng đã ghi: huỷ đúng bữa vừa ghi (lệnh huỷ qua hàng đợi, số giảm ngay).
  private func undo(_ m: MealLog.RecentMeal) async {
    guard let logger, let id = logged[m.id] else { return }
    if case .queued = await logger.undo([id], online: services.sync.online) {
      withAnimation(motion) { logged[m.id] = nil }
      undone()
    }
  }

  /// Bấm lại "Ăn như hôm qua": huỷ cả lần chép, hàng quay về như trước.
  private func undoYesterday() async {
    guard let logger, !logger.copiedIds.isEmpty else { return }
    if case .queued = await logger.undo(logger.copiedIds, online: services.sync.online) {
      withAnimation(motion) { copiedMeals = nil }
      undone()
    }
  }

  /// ✓ xanh hiện ngay, giữ một nhịp rồi mờ dần, để lại vòng sáng (đã ghi). Giảm chuyển động: chỉ
  /// đổi, không mờ dần.
  private func flash(_ id: String) {
    let turn = (flashTurn[id] ?? 0) + 1
    flashTurn[id] = turn
    withAnimation(motion) { _ = flashing.insert(id) }
    Task {
      try? await Task.sleep(for: .milliseconds(900))
      guard flashTurn[id] == turn else { return }
      withAnimation(fade) {
        _ = flashing.remove(id)
      }
    }
  }

  private func undone() {
    undoTick += 1
    AccessibilityNotification.Announcement(String(localized: "quicklog.again.undone")).post()
    changed()
  }

  /// Đọc lại ngay (số chờ hiện liền), rồi đọc lại khi hàng đợi gửi xong: `daily_logs` chỉ được dựng
  /// lại cuối lượt gửi, nên lượt đọc đầu có thể rơi vào khe "đã gửi, chưa dựng" (soát simulator
  /// 04/12: hoàn tác xong vòng kcal vẫn trừ bữa đã huỷ).
  private func changed() {
    onLogged()
    let sync = services.sync
    Task {
      await sync.settle()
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

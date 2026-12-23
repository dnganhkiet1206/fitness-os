import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn Nhật ký bữa ăn (#527 Phase 3 · 3.10) — `app/diary.tsx` + `DayMeals` trên
/// `MealDiaryBook`.
///
/// Như RN:
/// - một ngày, tên ngày to nhất trên đầu ("Hôm nay" / "Hôm qua" kèm ngày đầy
///   đủ bên dưới; xa hơn thì đọc ngày ra); mũi tên "ngày sau" MỜ ở hôm nay chứ
///   không biến mất; nút "Hôm nay" chỉ khi đang ở ngày khác;
/// - đang tải / đọc hỏng / rỗng là ba câu khác nhau;
/// - "Tổng cả ngày" cộng từ chính danh sách; mỗi loại bữa một thẻ đóng sẵn,
///   chạm để mở ra từng món;
/// - mỗi món có nút Sửa khẩu phần và Xoá ngay trên hàng (không vuốt);
/// - xoá hỏi lại, câu hỏi nói tên món (hay số món của cả bữa) và đúng ngày;
///   xong thì "Đã xoá" kèm Hoàn tác khi chụp lại được hàng.
///
/// - ghi bữa CHO NGÀY ĐANG XEM: thẻ rỗng "nhấn để ghi", nút "Ghi một bữa cho
///   ngày này" khi ngày đã có bữa, và "Thêm" trên thẻ bữa (đúng bữa ấy) — mở
///   `LogMealView` mang ngày (và bữa) theo;
///
/// Khác RN / chưa có:
/// - "Thêm" vào một bữa là nút trong thẻ đã mở + hành động VoiceOver, không vuốt;
/// - bữa vừa lưu hiện ra khi hàng đợi gửi xong (sổ đọc lại mỗi lần hàng đợi
///   vơi đi), không vá lạc quan;
/// - chưa có "Chia sẻ lên Cộng đồng" (Cộng đồng chưa port);
/// - xoá cả bữa là nút trong thẻ đã mở + hành động VoiceOver, không phải vuốt.
struct DiaryView: View {
  let book: MealDiaryBook
  /// Ngày nào đã ghi, trong 30 ngày xem được (`NutritionInsightsBook(back:)`), cho chấm của dải ngày.
  /// `nil` / hỏng: dải vẫn chuyển ngày, chỉ không có chấm.
  var week: NutritionInsightsBook?
  /// `false` (màn sửa ngày từ sổ lịch sử, 14/12): không có hàng gợi ý bữa quen / bữa kế hoạch —
  /// khung trống chỉ là "Chưa ghi", để không trông như đã ăn.
  var suggest = true
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Phía của ngày vừa chọn: nội dung của ngày mới trượt vào từ phía ấy (03/12, liền mạch).
  @State private var slideFrom: Edge = .trailing
  /// Ngày mà khối nội dung đang mang: chỉ đổi khi ngày mới đã tải xong (hay lỗi), để cú trượt chở
  /// dữ liệu thật chứ không chở vòng tải (`book.go` đặt `.loading` ngay).
  @State private var shownDate: LocalDate?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        dayBar
        weekStrip
        // Đổi ngày (‹ ›, dải ngày, "Hôm nay"): tổng và các bữa của ngày mới trượt vào từ phía ngày ấy.
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          dayTotal
          DayMealsSection(book: book, slots: true, suggest: suggest) { Task { await week?.load() } }
        }
        .id(shownDate ?? book.date)
        // Khối cũ đi ngay: nó đọc chung `book` nên đã mang số của ngày mới, trượt / mờ ra sẽ thấy hai bản.
        .transition(reduceMotion ? .opacity : .asymmetric(
          insertion: .move(edge: slideFrom).combined(with: .opacity), removal: .identity))
      }
      .onChange(of: book.phase) { _, phase in
        if case .loading = phase { return }
        guard shownDate != book.date else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.12)) { shownDate = book.date }
      }
      .padding(DS.Spacing.md)
    }
    // Popup "Đã xoá · Hoàn tác" có đếm ngược (Kiệt 13/12) nổi ở đáy màn.
    .undoToastHost()
    .ascndPage()
    .refreshable { await book.load() }
    .loadTask(id: book.date) { await book.load() }
    // Đang xem hôm nay mà để app mở qua nửa đêm: sang hôm nay mới.
    .onNewDay { book.followToday() }
    .loadTask { await week?.load() }
  }

  // MARK: - Ngày

  /// ‹ Hôm nay / Thứ Hai, 12 thg 10 › — không thẻ (thiết kế lại 13/10); nút
  /// "Hôm nay" chỉ khi đang ở ngày khác.
  private var dayBar: some View {
    HStack(spacing: DS.Spacing.sm) {
      arrow("chevron.left", label: String(localized: "diary.prevDay"), enabled: canGo(-1)) { move(-1) }
      VStack(spacing: 1) {
        Text(verbatim: Self.dayLabel(book.date, today: book.today))
          .font(DS.TextStyle.headline)
          .lineLimit(1)
          .accessibilityAddTraits(.isHeader)
        if let sub = Self.daySub(book.date, today: book.today) {
          Text(verbatim: sub)
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
        } else {
          Button { move(Self.distance(from: book.date, to: book.today)) } label: {
            Text(String(localized: "diary.today"))
              .font(DS.TextStyle.caption.weight(.semibold))
              .foregroundStyle(MascotRoomView.signalColor(.meal))
          }
          .buttonStyle(TapTargetStyle())
          // Vùng chạm 44 pt nhưng hàng ngày không cao thêm.
          .padding(.vertical, -11)
        }
      }
      .frame(maxWidth: .infinity)
      // Không gộp: nút "Hôm nay" bên trong phải bấm được bằng VoiceOver.
      arrow("chevron.right", label: String(localized: "diary.nextDay"), enabled: !book.isToday) { move(1) }
    }
  }

  /// Dải ngày chung (13/11): tuần T2→CN của ngày đang xem, ngày đang xem tô màu Bữa ăn, chấm = đã ghi
  /// bữa; chạm để xem ngày ấy. Trước đây ô tô đậm nhạt theo calo của bảy ngày lùi.
  private var weekStrip: some View {
    let today = book.today
    var logged: Set<LocalDate> = []
    if case .ready(let rows)? = week?.phase { for r in rows { logged.insert(r.date) } }
    // Ngày đang xem theo chính danh sách bữa (vừa ghi / vừa xoá hết), không đợi `daily_logs`.
    if case .ready(let meals) = book.phase {
      if meals.isEmpty { logged.remove(book.date) } else { logged.insert(book.date) }
    }
    return WeekDayStrip(
      days: WeekDay.week(of: book.date).map { WeekDay(date: $0, mark: logged.contains($0) ? .done : .none) },
      today: today, selected: book.date, accent: MascotRoomView.signalColor(.meal)
    ) { d, cell in
      // Ngày ngoài 30 ngày mờ đi và không chạm: trước 22/12 chạm vào mà không có gì xảy ra.
      let open = d.date == book.date || canGo(Self.distance(from: book.date, to: d.date))
      Button { move(Self.distance(from: book.date, to: d.date)) } label: { cell }
        .buttonStyle(TodayPressStyle(scale: 0.94))
        .disabled(!open)
        .opacity(open ? 1 : 0.4)
    }
  }

  static func distance(from a: LocalDate, to b: LocalDate) -> Int { b.daysSinceEpoch - a.daysSinceEpoch }

  /// Chỉ trong 30 ngày gần nhất (Kiệt 14/12: lịch sử chỉ 30 ngày, đỡ tốn backend).
  private func canGo(_ delta: Int) -> Bool {
    let target = book.date.adding(days: delta)
    return target <= book.today && target > book.today.adding(days: -MealHistory.windowDays)
  }

  /// Sang ngày cách `delta` ngày, nội dung trượt theo hướng ấy (lùi: từ trái, tới: từ phải).
  private func move(_ delta: Int) {
    guard delta != 0, canGo(delta) else { return }
    slideFrom = delta > 0 ? .trailing : .leading
    if shownDate == nil { shownDate = book.date }
    withAnimation(reduceMotion ? nil : .spring(duration: 0.3)) { _ = book.go(delta) }
  }

  /// "1.840 / 2.508 kcal" của ngày đang xem (cộng từ chính danh sách bữa).
  @ViewBuilder private var dayTotal: some View {
    if case .ready(let meals) = book.phase {
      let total = MealDiary.dayTotal(meals)
      let target = NutritionToday.calorieTarget(profile?.profile)
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(verbatim: DiaryView.whole(total.kcal))
          .font(DS.TextStyle.number(26, .title).weight(.bold))
        Text(verbatim: target > 0 ? "/ \(DiaryView.whole(target)) kcal" : "kcal")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Spacer(minLength: 0)
        if total.kcal > 0 {
          Text(verbatim: DiaryView.macros(total.protein, total.carbs, total.fat))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .padding(.horizontal, 4)
      .accessibilityElement(children: .combine)
    }
  }

  private func arrow(_ icon: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.body.weight(.semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(width: 44, height: 44)
        .background(Circle().fill(.thinMaterial))
        .overlay(Circle().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.1)))
    }
    .buttonStyle(TodayPressStyle())
    .disabled(!enabled)
    .opacity(enabled ? 1 : 0.35)
    .accessibilityLabel(Text(verbatim: label))
    .dsHaptic(.selection, trigger: book.date)
  }

  // MARK: - Chữ

  /// "Hôm nay" / "Hôm qua" gọi bằng tên; xa hơn thì đọc ngày ra.
  static func dayLabel(_ d: LocalDate, today: LocalDate) -> String {
    if d == today { return String(localized: "diary.today") }
    if d == today.adding(days: -1) { return String(localized: "diary.yesterday") }
    return d.dayMonth(weekday: true, today: today)
  }

  /// Dòng ngày đầy đủ khi dòng trên là một cái TÊN.
  static func daySub(_ d: LocalDate, today: LocalDate) -> String? {
    guard d == today || d == today.adding(days: -1) else { return nil }
    return d.calendarDate.formatted(Date.FormatStyle().day().month(.abbreviated).locale(.app))
  }

  /// Câu hỏi lại khi xoá cả bữa — số 1 là khoá riêng (catalog không dùng plural).
  static func deleteGroupMessage(count: Int, meal: String, today: Bool) -> String {
    switch (count == 1, today) {
    case (true, true): String(localized: "diary.meal.delete.today.one \(meal)")
    case (true, false): String(localized: "diary.meal.delete.day.one \(meal)")
    case (false, true): String(localized: "diary.meal.delete.today \(count) \(meal)")
    case (false, false): String(localized: "diary.meal.delete.day \(count) \(meal)")
    }
  }

  static func mealName(_ type: String) -> String {
    switch type {
    case "breakfast": String(localized: "diary.meal.breakfast")
    case "lunch": String(localized: "diary.meal.lunch")
    case "dinner": String(localized: "diary.meal.dinner")
    case "snack": String(localized: "diary.meal.snack")
    case "preworkout": String(localized: "diary.meal.preworkout")
    case "postworkout": String(localized: "diary.meal.postworkout")
    default: type
    }
  }

  static func whole(_ x: Double) -> String {
    Int((x + 0.5).rounded(.down)).formatted(.number.locale(.app))
  }

  static func macros(_ p: Double, _ c: Double, _ f: Double) -> String {
    // Theo ngôn ngữ (19/10): "P35 · C0 · F0" là chữ tắt tiếng Anh, người đọc
    // tiếng Việt không đoán được P / C / F.
    String(localized: "macros.short \(whole(p)) \(whole(c)) \(whole(f))")
  }

  /// Macro với chất thiếu hiện "—" thay vì 0 giả (NUT-01/NUT-02): số đã
  /// biết giữ nguyên, chất nguồn không báo thì nói thẳng là chưa biết.
  static func macros(_ p: Double, _ c: Double, _ f: Double, missing: Set<MissingNutrient>) -> String {
    guard !missing.isDisjoint(with: [.protein, .carbs, .fat]) else { return macros(p, c, f) }
    func cell(_ key: String.LocalizationValue, _ v: Double, _ m: MissingNutrient) -> String {
      String(localized: key) + " " + (missing.contains(m) ? "—" : whole(v) + "g")
    }
    return [
      cell("logMeal.protein", p, .protein),
      cell("logMeal.carbs", c, .carbs),
      cell("logMeal.fat", f, .fat),
    ].joined(separator: " · ")
  }
}

/// Các thẻ bữa của MỘT ngày (`DayMeals` của RN) — dùng ở màn Nhật ký và trên
/// tab Dinh dưỡng (ngày hôm nay). Giữ trạng thái sửa / xoá / hoàn tác / ghi
/// thêm của chính nó; ngày nào là việc của sổ.
struct DayMealsSection: View {
  let book: MealDiaryBook
  /// Tab Dinh dưỡng (thiết kế lại 13/10): một thẻ danh sách theo KHUNG bữa
  /// (sáng / trưa / tối / ăn vặt luôn có hàng; khung trống có nút "Ghi" vào
  /// đúng khung ấy), không có thẻ tổng ngày (thẻ ngân sách đã nói). Màn Nhật ký
  /// giữ kiểu thẻ từng bữa.
  var slots = false
  /// Gợi ý bữa quen / bữa kế hoạch ở khung trống (chỉ hôm nay). Màn sửa ngày của sổ lịch sử: tắt.
  var suggest = true
  /// Sau mỗi lần ghi / sửa / xoá thành công — để thẻ khác trên cùng màn
  /// (thẻ calo của tab) đọc lại.
  var onChanged: () -> Void = {}
  @Environment(AppServices.self) private var services
  @State private var editing: MealDiary.Item?
  @State private var pendingItem: MealDiary.Item?
  @State private var pendingGroup: MealDiary.Group?
  @State private var undo: [DeletedMealItem] = []
  @State private var notice: String?
  /// Mỗi lần báo mới một id: popup đếm lại từ đầu.
  @State private var noticeId = UUID()
  @State private var error: String?
  @State private var logging: LogMealRequest?
  /// Bản ghi bữa đã đăng lên Cộng đồng; `nil` = chưa biết (chưa hiện lối chia sẻ).
  @State private var shared: Set<String>?
  @State private var sharing: ShareMealRequest?
  /// Kế hoạch ăn áp dụng hôm nay (19/10: bữa hôm nay ↔ kế hoạch ăn ↔ ghi).
  @State private var plan: TodayMealPlan?
  @State private var eatingPlan: String?
  @State private var planTick = 0
  /// Số món mỗi khung ở lần đọc trước — khung có thêm món thì ✓ xanh (như Ghi nhanh).
  @State private var slotCounts: [String: Int]?
  @State private var flashing: Set<String> = []
  @State private var flashTurn = 0
  /// Khung đang huỷ lần ghi gần nhất (chạm vòng biểu tượng).
  @State private var undoingSlot: String?
  /// Bữa quen gần đây (Kiệt 13/12: gộp "Ghi nhanh bữa quen" vào đây) — chỉ dùng ở tab, hôm nay.
  @State private var usual: MealLogger?
  /// Khung đang ghi bữa quen (một chạm một lần).
  @State private var eatingUsual: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Bữa của ngày đang hiện (rỗng khi chưa tải xong) — giá trị cho animation của danh sách.
  private var shownMeals: [MealDiary.Meal] {
    if case .ready(let meals) = book.phase { return meals }
    return []
  }

  var body: some View {
    VStack(spacing: DS.Spacing.md) {
      content
    }
    // Xoá / hoàn tác / đổi khẩu phần (12/12): hàng mờ đi, hàng dưới trượt lên bằng lò xo `standard`.
    // Giảm chuyển động: đổi tức thì.
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: shownMeals)
    // "Đã xoá · Hoàn tác" là popup nổi có đếm ngược, không còn là thẻ nằm giữa trang (Kiệt 13/12);
    // màn chứa vẽ nó (`undoToastHost`).
    .preference(key: UndoToastKey.self, value: toast)
    // load-task: kết quả gắn với ngày đang xem; đổi ngày phải bỏ lượt cũ, quay lại trang thì chạy lại từ đầu.
    .task(id: "\(book.userId)|\(book.date)|\(planTick)") {
      plan = slots && suggest && book.isToday ? await TodayMealPlan.load(services, userId: book.userId) : nil
    }
    // load-task: như trên.
    .task(id: "\(book.userId)|\(book.date)") {
      guard slots, suggest, book.isToday else {
        usual = nil
        return
      }
      let l = services.makeMealLogger(userId: book.userId, date: nil, mealType: nil)
      await l?.loadRecents()
      usual = l
    }
    // Bữa hôm nay đổi (ghi ở đâu cũng vậy) → đọc lại kế hoạch: bữa vừa ghi theo
    // kế hoạch có nhãn, bữa dự kiến đã ăn thôi hiện.
    .onChange(of: book.phase) { _, phase in
      planTick += 1
      flashNewMeals(phase)
    }
    .sensoryFeedback(.success, trigger: flashTurn)
    // Trang mở khi ngày đã đọc xong: ghi số món làm mốc, để lần ghi đầu tiên cũng nháy ✓.
    .onAppear { if slotCounts == nil, case .ready = book.phase { flashNewMeals(book.phase) } }
    .task(id: book.userId) { shared = await services.sharedPostSourceIds(userId: book.userId) }
    .sheet(item: $sharing) { req in
      NavigationStack {
        CommunityShareRecipeScreen(mealId: req.mealId) {
          sharing = nil
          Task { shared = await services.sharedPostSourceIds(userId: book.userId) }
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(String(localized: "common.cancel")) { sharing = nil }
          }
        }
      }
      .fullSheet()
    }
    // Bữa vừa lưu đi qua hàng đợi: hàng đợi vơi đi thì đọc lại ngày.
    .onChange(of: services.sync.pendingCount) { old, new in
      if new < old {
        Task {
          // Đợi hết lượt gửi: bản ghi rời hàng đợi NGAY khi server nhận, còn `daily_logs` chỉ dựng lại
          // cuối lượt — đọc ngay thì rơi vào khe "đã gửi, chưa dựng", vòng calo tụt rồi nhảy lại (Kiệt 13/12).
          await services.sync.settle(atMost: .seconds(5))
          await book.load()
          onChanged()
        }
      }
    }
    .sheet(item: $logging) { req in
      LogMealView(userId: book.userId, date: book.date, mealType: req.mealType) {
        Task {
          await book.load()
          onChanged()
        }
      }
    }
    .onChange(of: book.date) { _, _ in clearNotice() }
    .sheet(item: $editing) { item in
      ServingsSheet(item: item, busy: book.busy) { servings in
        Task { await save(item, servings) }
      }
      // Nền đặc màu trang (16/10, chủ dự án: thẻ trên bảng kính khó nhìn — như Ghi nhanh).
      .presentationBackground(DS.Color.background.swiftUI)
    }
    .alert(
      String(localized: "diary.item.delete"),
      isPresented: Binding(get: { pendingItem != nil }, set: { if !$0 { pendingItem = nil } }),
      presenting: pendingItem
    ) { item in
      Button(String(localized: "diary.delete"), role: .destructive) { Task { await delete([item]) } }
      Button(String(localized: "common.cancel"), role: .cancel) {}
    } message: { item in
      Text(book.isToday
        ? String(localized: "diary.item.delete.today \(item.foodName)")
        : String(localized: "diary.item.delete.day \(item.foodName)"))
    }
    .alert(
      pendingGroup.map { String(localized: "diary.meal.delete \(DiaryView.mealName($0.type))") } ?? "",
      isPresented: Binding(get: { pendingGroup != nil }, set: { if !$0 { pendingGroup = nil } }),
      presenting: pendingGroup
    ) { group in
      Button(String(localized: "diary.delete"), role: .destructive) { Task { await delete(group.items) } }
      Button(String(localized: "common.cancel"), role: .cancel) {}
    } message: { group in
      Text(DiaryView.deleteGroupMessage(count: group.items.count, meal: DiaryView.mealName(group.type), today: book.isToday))
    }
    .alert(
      error ?? "",
      isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
    ) {
      Button(String(localized: "common.ok"), role: .cancel) {}
    }
  }

  /// Lời báo đang hiện, thành popup cho màn chứa vẽ (tách khỏi `body`: chuỗi modifier dài làm trình
  /// biên dịch không kiểm kiểu kịp).
  private var toast: UndoToast? {
    guard let notice else { return nil }
    var restoreAction: (@MainActor () -> Void)?
    if !undo.isEmpty {
      restoreAction = { Task { await restore() } }
    }
    return UndoToast(id: noticeId, text: notice, undo: restoreAction, expire: { clearNotice() })
  }

  // MARK: - Nội dung

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      DSLoadingView()
    case .failed(.offline):
      DSOfflineView { Task { await book.load() } }
    case .failed:
      DSErrorView(message: String(localized: "async.loadFailed")) { Task { await book.load() } }
    case .ready(let meals) where slots:
      slotList(MealDiary.groups(meals))
    case .ready(let meals):
      let total = MealDiary.dayTotal(meals)
      if total.kcal > 0 {
        DSCard {
          HStack(alignment: .firstTextBaseline) {
            Text(String(localized: "diary.dayTotal"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            Spacer()
            Text(verbatim: "\(DiaryView.whole(total.kcal)) kcal  "
              + DiaryView.macros(total.protein, total.carbs, total.fat))
              .font(DS.TextStyle.headline.monospacedDigit())
          }
          .accessibilityElement(children: .combine)
        }
      }
      let groups = MealDiary.groups(meals)
      if groups.isEmpty {
        // Thẻ rỗng là lối ghi — mang NGÀY theo (`/log-meal?date=`).
        Button { logging = LogMealRequest(mealType: nil) } label: {
          DSCard {
            HStack(spacing: DS.Spacing.sm) {
              Image(systemName: "fork.knife").accessibilityHidden(true)
              Text(book.isToday ? String(localized: "diary.empty.today") : String(localized: "diary.empty.day"))
                .font(DS.TextStyle.body)
                .multilineTextAlignment(.leading)
              Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
          }
        }
        .buttonStyle(.plain)
      } else {
        ForEach(groups) { g in
          MealGroupCard(
            group: g, busy: book.busy,
            onEdit: { editing = $0 },
            onDelete: { pendingItem = $0 },
            onDeleteGroup: { pendingGroup = g },
            onAddTo: { logging = LogMealRequest(mealType: g.type) },
            onShare: shareAction(g))
        }
        Button { logging = LogMealRequest(mealType: nil) } label: {
          Label(String(localized: "diary.addMeal"), systemImage: "plus")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.primary.swiftUI)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).stroke(DS.Color.border.swiftUI, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
  }

  /// Khung bữa luôn có hàng, theo thứ tự trong ngày; trước / sau tập chỉ khi
  /// đã có món (không phải ai cũng tập).
  static let standardSlots = ["breakfast", "lunch", "dinner", "snack"]

  private func slotList(_ groups: [MealDiary.Group]) -> some View {
    let byType = Dictionary(groups.map { ($0.type, $0) }, uniquingKeysWith: { a, _ in a })
    let extra = groups.map(\.type).filter { !Self.standardSlots.contains($0) }
    let types = Self.standardSlots + extra
    return VStack(spacing: 0) {
      ForEach(Array(types.enumerated()), id: \.element) { i, type in
        if i > 0 { Divider().padding(.leading, 60).opacity(0.6) }
        if let g = byType[type] {
          MealGroupCard(
            group: g, busy: book.busy, plain: true,
            onEdit: { editing = $0 },
            onDelete: { pendingItem = $0 },
            onDeleteGroup: { pendingGroup = g },
            onAddTo: { logging = LogMealRequest(mealType: g.type) },
            onShare: shareAction(g),
            fromPlan: plan.map { !$0.planned(type).isEmpty && $0.book.isLoggedToday(type, day: $0.day) } ?? false,
            flash: flashing.contains(type),
            onUndo: { Task { await undoLast(g) } },
            undoing: undoingSlot == type)
        } else if let plan, !plan.planned(type).isEmpty {
          PlannedSlotRow(
            type: type, items: plan.planned(type), busy: eatingPlan == type,
            onEat: { Task { await eatPlanned(type) } },
            onLog: { logging = LogMealRequest(mealType: type) })
        } else if let meal = usualMeal(type) {
          UsualSlotRow(
            type: type, meal: meal, busy: eatingUsual == type,
            onEat: { Task { await eatUsual(meal) } },
            onLog: { logging = LogMealRequest(mealType: type) })
        } else {
          EmptySlotRow(type: type) { logging = LogMealRequest(mealType: type) }
        }
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    .todayCard()
  }

  /// Khung vừa có thêm món (ghi ở Ghi nhanh, kế hoạch hay màn Ghi bữa): ✓ xanh một nhịp rồi mờ về
  /// vòng sáng — cùng nhịp với "Ghi nhanh bữa quen". Lần đọc đầu và đổi ngày không nháy.
  private func flashNewMeals(_ phase: MealDiaryBook.Phase) {
    guard slots, book.isToday, case .ready(let meals) = phase else {
      if case .loading = phase { slotCounts = nil }
      return
    }
    let counts = Dictionary(MealDiary.groups(meals).map { ($0.type, $0.items.count) }, uniquingKeysWith: +)
    defer { slotCounts = counts }
    guard let before = slotCounts else { return }
    let grew = Set(counts.filter { $0.value > (before[$0.key] ?? 0) }.map(\.key))
    guard !grew.isEmpty else { return }
    flashTurn += 1
    let turn = flashTurn
    withAnimation(DSMotion.animation(.snappy, reduceMotion: reduceMotion)) { flashing.formUnion(grew) }
    Task {
      try? await Task.sleep(for: .milliseconds(900))
      guard turn == flashTurn else { return }
      withAnimation(DSMotion.animation(.easeOut(duration: 0.6), reduceMotion: reduceMotion)) { flashing = [] }
    }
  }

  /// Chạm vòng biểu tượng của khung bữa (Kiệt 11/12): huỷ lần ghi gần nhất của khung (mọi món của
  /// bản ghi ấy), có thanh "Hoàn tác" như khi xoá. Bữa vừa ghi còn trong hàng đợi thì đợi gửi xong rồi
  /// mới huỷ (xoá chỉ chạm hàng đã lên server).
  private func undoLast(_ g: MealDiary.Group) async {
    guard undoingSlot == nil, !book.busy, let entryId = g.items.last?.entryId else { return }
    undoingSlot = g.type
    defer { undoingSlot = nil }
    var items = g.items.filter { $0.entryId == entryId }
    if items.contains(where: \.pending) {
      await services.sync.settle()
      await book.load()
      guard case .ready(let meals) = book.phase,
        let fresh = MealDiary.groups(meals).first(where: { $0.type == g.type })
      else { return }
      items = fresh.items.filter { $0.entryId == entryId }
    }
    guard !items.isEmpty else { return }
    // Không popup "Hoàn tác" (Kiệt 13/12): ở khung bữa, chạm lại hàng là ghi lại.
    await delete(items, quiet: true)
  }

  /// Bữa quen gần nhất của khung (có năng lượng thật — bữa chỉ có nước 0 kcal không phải "bữa để ăn
  /// lại", 16/10).
  private func usualMeal(_ type: String) -> MealLog.RecentMeal? {
    usual?.recentMeals.first { $0.mealType == type && $0.kcal > 0 }
  }

  /// Ghi lại bữa quen của khung, một chạm (như hàng "Ghi nhanh bữa quen" cũ). Ghi xong khung thành
  /// khung đã có món; chạm vòng biểu tượng để huỷ, như mọi khung đã ghi.
  private func eatUsual(_ meal: MealLog.RecentMeal) async {
    guard let usual, eatingUsual == nil, !usual.saving else { return }
    eatingUsual = meal.mealType
    defer { eatingUsual = nil }
    usual.startNext()
    usual.repeatMeal(meal, keepingType: true)
    if case .queued = await usual.save(online: services.sync.online) {
      usual.startNext()
      Telemetry.capture(.eatAgainUsed)
      AccessibilityNotification.Announcement(String(localized: "quicklog.again.done")).post()
      await book.load()
      onChanged()
    } else {
      error = String(localized: "async.error.generic")
    }
  }

  /// "Ăn đúng kế hoạch": bữa dự kiến thành bữa hôm nay, một chạm.
  private func eatPlanned(_ meal: String) async {
    guard let plan, eatingPlan == nil else { return }
    eatingPlan = meal
    defer { eatingPlan = nil }
    if case .queued = await plan.book.eat(meal: meal, day: plan.day, online: services.sync.online) {
      Telemetry.capture(.mealLogged, ["source": "plan"])
      services.didLog()
      AccessibilityNotification.Announcement(String(localized: "plan.eaten \(DiaryView.mealName(meal))")).post()
      await book.load()
      onChanged()
    } else {
      error = String(localized: "async.error.generic")
    }
  }

  // MARK: - Lệnh

  private func delete(_ items: [MealDiary.Item], quiet: Bool = false) async {
    clearNotice()
    let outcome = await book.delete(items, online: services.sync.online)
    if case .done(let snaps) = outcome {
      if quiet {
        AccessibilityNotification.Announcement(String(localized: "diary.deleted")).post()
      } else {
        undo = snaps
        say(String(localized: "diary.deleted"))
      }
      onChanged()
    } else {
      report(outcome)
    }
  }

  private func restore() async {
    let snaps = undo
    clearNotice()
    let outcome = await book.restore(snaps, online: services.sync.online)
    if case .done = outcome {
      say(String(localized: "diary.restored"))
      onChanged()
    } else {
      report(outcome)
    }
  }

  private func save(_ item: MealDiary.Item, _ servings: Double) async {
    let outcome = await book.setServings(item, to: servings, online: services.sync.online)
    editing = nil
    if case .done = outcome {
      if servings != item.servings {
        say(String(localized: "diary.updated"))
        onChanged()
      }
    } else {
      report(outcome)
    }
  }

  private func say(_ text: String) {
    noticeId = UUID()
    notice = text
    AccessibilityNotification.Announcement(text).post()
  }

  /// Lối chia sẻ của một nhóm bữa (`shareTarget`), `nil` = không hiện.
  private func shareAction(_ g: MealDiary.Group) -> (() -> Void)? {
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    switch CommunityShareRecipe.target(group: g, shared: shared, viewed: book.date, today: today) {
    case .meal(let id)?: return { sharing = ShareMealRequest(mealId: id) }
    case .pick?: return { sharing = ShareMealRequest(mealId: nil) }
    case nil: return nil
    }
  }

  private func clearNotice() {
    notice = nil
    undo = []
  }

  private func report(_ outcome: MealDiaryBook.EditOutcome) {
    let text: String
    switch outcome {
    case .done: return
    case .onlineOnly: text = String(localized: "diary.error.onlineOnly")
    case .nothingWritten: text = String(localized: "diary.error.nothingWritten")
    case .rebuildFailed: text = String(localized: "diary.error.rebuild")
    case .pendingSync: text = String(localized: "diary.error.pendingSync")
    case .failed: text = String(localized: "async.error.generic")
    }
    error = text
    AccessibilityNotification.Announcement(text).post()
  }
}

/// Một loại bữa, đóng sẵn: đầu thẻ trả lời "bữa sáng tốn bao nhiêu"; mở ra
/// thì có từng món.
private struct MealGroupCard: View {
  let group: MealDiary.Group
  let busy: Bool
  /// Hàng trong thẻ danh sách khung bữa (tab Dinh dưỡng): không có `DSCard`
  /// riêng, có vòng màu bữa ở đầu, dòng phụ là tên món.
  var plain = false
  let onEdit: (MealDiary.Item) -> Void
  let onDelete: (MealDiary.Item) -> Void
  let onDeleteGroup: () -> Void
  let onAddTo: () -> Void
  /// "Chia sẻ lên Cộng đồng" (`onShare` của RN) — chỉ có khi còn bản ghi chưa đăng.
  var onShare: (() -> Void)?
  /// Bữa này đúng như kế hoạch ăn hôm nay (19/10) — nhãn nhỏ cạnh tên bữa.
  var fromPlan = false
  /// Bữa vừa vào khung: ✓ xanh như "Ghi nhanh bữa quen".
  var flash = false
  /// Khung bữa (tab Dinh dưỡng): chạm vòng biểu tượng = huỷ lần ghi gần nhất của khung; chạm phần
  /// còn lại của thẻ mới mở thẻ (Kiệt 11/12).
  var onUndo: (() -> Void)?
  var undoing = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var open = false

  private var name: String { DiaryView.mealName(group.type) }

  private var sub: String {
    let n = group.items.count
    let count = n == 1 ? String(localized: "diary.items.one") : String(localized: "diary.items \(n)")
    let entries = group.entries > 1 ? String(localized: "diary.entries \(group.entries)") + " · " : ""
    return entries + count + " · " + DiaryView.macros(group.protein, group.carbs, group.fat)
  }

  /// Dòng phụ của hàng khung bữa: tên các món, ngắn.
  private var itemNames: String {
    group.items.map(\.foodName).formatted(.list(type: .and).locale(.app))
  }

  /// Việc chọn trong bảng nổi (sửa / xoá món, thêm, xoá bữa, chia sẻ): chạy SAU khi bảng đóng, vì
  /// mỗi việc lại mở một sheet / hộp thoại của màn cha.
  @State private var pending: (() -> Void)?

  var body: some View {
    Group {
      if plain {
        content.padding(.horizontal, DS.Spacing.md).padding(.vertical, 10)
      } else {
        DSCard { content }
      }
    }
    // Thẻ mở ra thành bảng nổi, không bung trong thẻ chính (Kiệt 11/12).
    .sheet(isPresented: $open, onDismiss: {
      let run = pending
      pending = nil
      run?()
    }) {
      detail
    }
  }

  /// Đóng bảng rồi mới làm việc đã chọn.
  private func after(_ action: @escaping () -> Void) {
    pending = action
    open = false
  }

  /// Bảng nổi của bữa (kiểu `DetailSheet` dùng chung): tên, tổng kcal lớn + đạm / tinh bột / béo,
  /// từng món (chạm để sửa khẩu phần, nút xoá riêng), hàng ba việc ghim ở đáy.
  private var detail: some View {
    DetailSheet(
      title: name,
      subtitle: group.entries > 1 ? String(localized: "diary.entries \(group.entries)") : nil,
      total: (DiaryView.whole(group.kcal), "kcal"),
      stats: [
        .init(label: String(localized: "logMeal.protein"), value: "\(DiaryView.whole(group.protein)) g", tint: DS.Color.metricRose.swiftUI),
        .init(label: String(localized: "logMeal.carbs"), value: "\(DiaryView.whole(group.carbs)) g", tint: DS.Color.metricOrangeGraphic.swiftUI),
        .init(label: String(localized: "logMeal.fat"), value: "\(DiaryView.whole(group.fat)) g", tint: DS.Color.readinessYellow.swiftUI),
      ],
      sectionTitle: group.items.count == 1 ? String(localized: "diary.items.one") : String(localized: "diary.items \(group.items.count)"),
      actions: sheetActions,
      close: { open = false },
      icon: { MealSlotGlyph(type: group.type, filled: true, count: group.entries) },
      tag: { if fromPlan { PlanTag() } }
    ) {
      ForEach(Array(group.items.enumerated()), id: \.element.id) { i, it in
        if i > 0 { Divider().padding(.leading, DS.Spacing.md).opacity(0.6) }
        DetailSheetRow(
          title: it.foodName,
          badge: MealDiary.servingsBadge(it.servings).map { "×\($0)" },
          subtitle: DiaryView.macros(it.protein, it.carbs, it.fat),
          value: DiaryView.whole(it.kcal),
          tap: { after { onEdit(it) } },
          tapA11y: String(localized: "diary.item.edit \(it.foodName)"),
          trailing: ("trash", String(localized: "diary.item.deleteNamed \(it.foodName)"), { after { onDelete(it) } }),
          pendingA11y: it.pending ? String(localized: "diary.item.pending") : nil,
          disabled: busy)
      }
    }
  }

  /// Ba việc của bữa trên MỘT hàng ghim ở đáy (Kiệt 11/12): nhãn ngắn, tên đầy đủ cho VoiceOver.
  private var sheetActions: [DetailSheetAction] {
    var out = [
      DetailSheetAction(
        title: String(localized: "plans.addFood"), symbol: "plus", a11y: String(localized: "diary.meal.addAction"),
        run: { after(onAddTo) })
    ]
    if let onShare {
      out.append(DetailSheetAction(
        title: String(localized: "community.share.action"), symbol: "square.and.arrow.up",
        a11y: String(localized: "diary.meal.share"), run: { after(onShare) }))
    }
    out.append(DetailSheetAction(
      title: String(localized: "diary.meal.deleteAction"), symbol: "trash", destructive: true, disabled: busy,
      run: { after(onDeleteGroup) }))
    return out
  }

  private var content: some View {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
       HStack(spacing: 12) {
        if plain {
          if let onUndo {
            Button(action: onUndo) {
              MealSlotGlyph(type: group.type, filled: true, flash: flash, count: group.entries)
                // Vùng chạm 44pt mà vòng vẫn 34pt, hàng không xê dịch.
                .padding(5).contentShape(Circle()).padding(-5)
            }
            .buttonStyle(TodayPressStyle(scale: 0.9))
            .disabled(busy || undoing)
            .accessibilityLabel(Text(String(localized: "nc.slot.undo.a11y \(name)")))
          } else {
            MealSlotGlyph(type: group.type, filled: true, flash: flash, count: group.entries)
          }
        }
        Button {
          open = true
        } label: {
          HStack(alignment: plain ? .center : .firstTextBaseline, spacing: plain ? 12 : 8) {
            AdaptiveRow(alignment: plain ? .center : .firstTextBaseline, spacing: plain ? 12 : 8) {
            VStack(alignment: .leading, spacing: 2) {
              HStack(spacing: 6) {
                Text(verbatim: name).font(plain ? DS.TextStyle.sized(17, .semibold) : DS.TextStyle.headline)
                if fromPlan { PlanTag() }
              }
              // Khung bữa: tên món ở dòng phụ, kcal là số riêng bên phải như hàng Ghi nhanh (Kiệt 11/12:
              // "số bị khó đọc quá" — số trong dòng phụ cỡ nhỏ nhất khó đọc).
              Text(verbatim: plain ? itemNames : sub)
                .font((plain ? DS.TextStyle.footnote : DS.TextStyle.caption).monospacedDigit())
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .lineLimit(plain ? 1 : nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "\(DiaryView.whole(group.kcal)) kcal")
              .font(plain ? DS.TextStyle.sized(15, .semibold).monospacedDigit() : DS.TextStyle.headline.monospacedDigit())
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .lineLimit(1)
              .fixedSize()
            }
            Image(systemName: "chevron.right")
              .font(plain ? .caption.weight(.semibold) : .body)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .accessibilityHidden(true)
          }
          .frame(minHeight: plain ? 36 : 44)
          .contentShape(Rectangle())
        }
        .buttonStyle(TodayPressStyle(scale: plain ? 0.98 : 1))
        .dsHaptic(.selection, trigger: open)
        .accessibilityValue(Text(verbatim: (plain ? "\(DiaryView.whole(group.kcal)) kcal, " : "")
          + sub))
        .accessibilityAction(named: Text(String(localized: "diary.meal.addAction"))) { onAddTo() }
        .accessibilityAction(named: Text(String(localized: "diary.meal.deleteAction"))) { onDeleteGroup() }
        .accessibilityActions {
          if let onShare { Button(String(localized: "diary.meal.share"), action: onShare) }
        }
       }

      }
  }

}

/// Sheet sửa khẩu phần: 0,5…20 bước 0,5, xem trước kcal / macro theo tỉ lệ.
private struct ServingsSheet: View {
  let item: MealDiary.Item
  let busy: Bool
  let onSave: (Double) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var servings: Double

  init(item: MealDiary.Item, busy: Bool, onSave: @escaping (Double) -> Void) {
    self.item = item
    self.busy = busy
    self.onSave = onSave
    _servings = State(initialValue: MealDiary.servingsRange.contains(item.servings) ? item.servings : 1)
  }

  var body: some View {
    let preview = MealDiary.scaled(item, to: servings)
    VStack(spacing: DS.Spacing.md) {
      Text(verbatim: item.foodName)
        .font(DS.TextStyle.headline)
        .lineLimit(2)
        .multilineTextAlignment(.center)
      Text(String(localized: "diary.servings"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      HStack(spacing: DS.Spacing.lg) {
        stepButton("minus", label: String(localized: "diary.servings.less"), by: -1)
        Text(verbatim: MealDiary.servingsText(servings))
          .font(DS.TextStyle.title.monospacedDigit())
          .frame(minWidth: 64)
        stepButton("plus", label: String(localized: "diary.servings.more"), by: 1)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(String(localized: "diary.servings")))
      .accessibilityValue(Text(verbatim: MealDiary.servingsText(servings)))
      .accessibilityAdjustableAction { dir in
        servings = MealDiary.step(servings, by: dir == .increment ? 1 : -1)
      }
      Text(verbatim: "\(DiaryView.whole(preview.kcal)) kcal · "
        + DiaryView.macros(preview.protein, preview.carbs, preview.fat))
        .font(DS.TextStyle.footnote.monospacedDigit())
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      HStack(spacing: DS.Spacing.sm) {
        Button(String(localized: "common.cancel")) { dismiss() }
          .buttonStyle(TapTargetStyle(wide: true))
        DSButton(String(localized: "common.save")) { onSave(servings) }
          .disabled(busy)
      }
    }
    .padding(DS.Spacing.lg)
    // Trong `body` (không ở chỗ mở sheet): `servings` nằm ngoài `ViewThatFits` của `mediumSheet`.
    .mediumSheet()
  }

  private func stepButton(_ icon: String, label: String, by dir: Int) -> some View {
    let next = MealDiary.step(servings, by: dir)
    return Button {
      servings = next
    } label: {
      Image(systemName: icon)
        .font(.body.weight(.semibold))
        .frame(width: 44, height: 44)
        .background(DS.Color.muted.swiftUI, in: Circle())
    }
    .buttonStyle(.plain)
    .disabled(next == servings)
    .accessibilityLabel(Text(verbatim: label))
    .dsHaptic(.selection, trigger: servings)
  }
}

/// Mở màn ghi bữa từ nhật ký; `mealType` khi vào từ một thẻ bữa.
struct ShareMealRequest: Identifiable {
  let id = UUID()
  /// `nil` = mở danh sách chọn bữa.
  let mealId: String?
}

struct LogMealRequest: Identifiable {
  let id = UUID()
  let mealType: String?
}

/// Vòng biểu tượng của một khung bữa (32pt, như hàng "Your day" của Hôm nay):
/// màu bữa khi đã có món, xám khi trống.
struct MealSlotGlyph: View {
  let type: String
  let filled: Bool

  static func symbol(_ type: String) -> String {
    switch type {
    case "breakfast": "sunrise"
    case "lunch": "sun.max"
    case "dinner": "moon.stars"
    case "snack": "carrot"
    case "preworkout": "bolt"
    case "postworkout": "figure.cooldown"
    default: "fork.knife"
    }
  }

  /// ✓ xanh khi một bữa vừa vào khung.
  var flash = false
  /// Số lần khung đã ghi (số nhỏ ở góc khi ≥ 2).
  var count = 0

  /// Cùng vòng với "Ghi nhanh bữa quen" (Kiệt 11/12): đã ăn = vòng cam đặc có quầng, biểu tượng
  /// trắng; chưa = nền cam nhạt (thay viền nét đứt xám của 14/10).
  var body: some View {
    QuickLogGlyph(symbol: Self.symbol(type), done: filled, flash: flash, count: count)
  }
}

/// Khung bữa chưa có món: tên, "Chưa ghi"; chạm cả hàng mở màn ghi đúng khung này.
private struct EmptySlotRow: View {
  let type: String
  let onLog: () -> Void

  var body: some View {
    Button(action: onLog) {
      HStack(spacing: 12) {
        MealSlotGlyph(type: type, filled: false)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: DiaryView.mealName(type))
            .font(DS.TextStyle.sized(17, .semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Text(String(localized: "nc.slot.empty"))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        // Không nút + riêng (Kiệt 04/12: "nhiều nút quá nhìn sợ"): chạm cả hàng để ghi.
        Spacer(minLength: 0)
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, 10)
      .frame(minHeight: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: DiaryView.mealName(type)))
    .accessibilityValue(Text(String(localized: "nc.slot.empty")))
    .accessibilityHint(Text(String(localized: "nc.slot.hint")))
    .accessibilityAddTraits(.isButton)
  }
}

/// Khung bữa còn trống mà kế hoạch ăn hôm nay có món (19/10): hiện món dự kiến;
/// ✓ ghi đúng kế hoạch một chạm, + để ghi bữa khác.
private struct PlannedSlotRow: View {
  let type: String
  let items: [MealPlans.Item]
  let busy: Bool
  let onEat: () -> Void
  let onLog: () -> Void

  private var names: String { items.map(\.name).formatted(.list(type: .and).locale(.app)) }
  private var kcal: Double { items.reduce(0) { $0 + $1.kcal } }

  /// Như hàng "Ghi nhanh bữa quen" (Kiệt 11/12): chạm cả hàng để ghi đúng kế hoạch, không nút ✓
  /// riêng; đang ghi thì vòng hiện ✓ xanh. Ghi bữa khác: nhấn giữ (menu) hay thao tác trợ năng.
  var body: some View {
    Button(action: onEat) {
      HStack(spacing: 12) {
        MealSlotGlyph(type: type, filled: false, flash: busy)
        AdaptiveRow(spacing: 12, stackedSpacing: 2) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text(verbatim: DiaryView.mealName(type)).font(DS.TextStyle.sized(17, .semibold))
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .lineLimit(1)
            PlanTag()
          }
          Text(verbatim: "\(String(localized: "nc.slot.empty")) · \(names)")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Text(verbatim: "\(DiaryView.whole(kcal)) kcal")
          .font(DS.TextStyle.sized(15, .semibold).monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
          .fixedSize()
        }
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .disabled(busy)
    .contextMenu {
      Button(action: onLog) { Label(String(localized: "diary.addMeal"), systemImage: "plus") }
    }
    .accessibilityLabel(Text(String(localized: "plan.eat.a11y \(DiaryView.mealName(type))")))
    .accessibilityValue(Text(verbatim: "\(names) · \(DiaryView.whole(kcal)) kcal"))
    .accessibilityAction(named: Text(String(localized: "diary.addMeal"))) { onLog() }
  }
}

/// Empty meal slot with no plan for today, showing the user's usual meal for that slot (the most
/// recent one): one tap logs it again; long-press logs something else.
///
/// Khung còn trống, không có kế hoạch, nhưng có bữa quen của khung (Kiệt 13/12: gộp "Ghi nhanh bữa
/// quen" vào "Bữa ăn hôm nay"): hiện bữa ấy, chạm cả hàng để ghi lại. Ghi bữa khác: nhấn giữ.
/// 22/12: dòng phụ mở đầu bằng "Chưa ghi", vì trước đó hàng này trông y hệt bữa đã ăn.
private struct UsualSlotRow: View {
  let type: String
  let meal: MealLog.RecentMeal
  let busy: Bool
  let onEat: () -> Void
  let onLog: () -> Void

  private var names: String { meal.foods.map { $0.food.name }.formatted(.list(type: .and).locale(.app)) }

  var body: some View {
    Button(action: onEat) {
      HStack(spacing: 12) {
        MealSlotGlyph(type: type, filled: false, flash: busy)
        AdaptiveRow(spacing: 12, stackedSpacing: 2) {
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: DiaryView.mealName(type)).font(DS.TextStyle.sized(17, .semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(1)
          Text(verbatim: "\(String(localized: "nc.slot.empty")) · \(names)")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Text(verbatim: "\(DiaryView.whole(meal.kcal)) kcal")
          .font(DS.TextStyle.sized(15, .semibold).monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .lineLimit(1)
          .fixedSize()
        }
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .disabled(busy)
    .contextMenu {
      Button(action: onLog) { Label(String(localized: "diary.addMeal"), systemImage: "plus") }
    }
    .accessibilityIdentifier("nutrition.usual.\(type)")
    .accessibilityLabel(Text("quicklog.again.a11y \(DiaryView.mealName(type)) \(DiaryView.whole(meal.kcal))"))
    .accessibilityValue(Text(verbatim: names))
    .accessibilityAction(named: Text(String(localized: "diary.addMeal"))) { onLog() }
  }
}

/// Nhãn "Kế hoạch" nhỏ: bữa này đến từ / khớp kế hoạch ăn hôm nay.
private struct PlanTag: View {
  var body: some View {
    Text("plan.tag")
      .font(.system(size: 10, weight: .bold))
      .foregroundStyle(DS.Color.metricOrangeGraphic.swiftUI)
      .padding(.horizontal, 6).padding(.vertical, 2)
      .background(DS.Color.metricOrangeGraphic.swiftUI.opacity(0.12), in: Capsule())
  }
}

/// A transient "Deleted · Undo" message that a nested view raises and the screen draws as a
/// floating pop-up with a countdown bar; it closes itself when the countdown ends.
///
/// Popup "Đã xoá · Hoàn tác" (Kiệt 13/12: "thẻ undo này phải là thẻ pop up và có cool down"): khung
/// bữa nằm trong cuộn của màn, nên nó chỉ báo lên (`UndoToastKey`), màn chứa vẽ popup ở đáy.
struct UndoToast: Equatable {
  let id: UUID
  let text: String
  /// `nil` = chỉ báo, không có nút Hoàn tác.
  let undo: (@MainActor () -> Void)?
  /// Hết giờ (hay đã bấm Hoàn tác): bên báo xoá lời báo.
  let expire: @MainActor () -> Void

  static func == (a: UndoToast, b: UndoToast) -> Bool { a.id == b.id && a.text == b.text && (a.undo == nil) == (b.undo == nil) }
}

struct UndoToastKey: PreferenceKey {
  static var defaultValue: UndoToast? { nil }
  static func reduce(value: inout UndoToast?, nextValue: () -> UndoToast?) { value = value ?? nextValue() }
}

extension View {
  /// Vẽ popup "Hoàn tác" mà nội dung bên trong báo lên, nổi ở đáy màn (trên thanh tab).
  func undoToastHost(bottom: CGFloat = 96) -> some View {
    overlayPreferenceValue(UndoToastKey.self, alignment: .bottom) { toast in
      if let toast {
        UndoToastView(toast: toast)
          .id(toast.id)
          .padding(.horizontal, DS.Spacing.md)
          .padding(.bottom, bottom)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
  }
}

private struct UndoToastView: View {
  let toast: UndoToast
  /// Popup tự đóng sau bấy nhiêu giây.
  static let lifetime: Double = 5
  @State private var left: CGFloat = 1
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// VoiceOver: cần thêm thời gian để tới nút Hoàn tác.
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  private var lifetime: Double { voiceOver ? Self.lifetime * 3 : Self.lifetime }

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      Text(verbatim: toast.text)
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
      Spacer(minLength: 0)
      if let undo = toast.undo {
        Button {
          undo()
        } label: {
          Text(String(localized: "diary.undo"))
            .font(DS.TextStyle.footnote.weight(.bold))
            .foregroundStyle(MascotRoomView.signalColor(.meal))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.horizontal, DS.Spacing.md)
    .frame(minHeight: 52)
    // Thanh đếm ngược ở đáy popup: co dần về trái tới lúc tự đóng.
    .overlay(alignment: .bottomLeading) {
      GeometryReader { g in
        Capsule().fill(MascotRoomView.signalColor(.meal))
          .frame(width: g.size.width * left, height: 3)
          .frame(maxHeight: .infinity, alignment: .bottom)
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.bottom, 4)
      .accessibilityHidden(true)
    }
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
      .strokeBorder(DS.Color.foreground.swiftUI.opacity(0.1), lineWidth: 0.75))
    .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    .accessibilityElement(children: .contain)
    .onAppear {
      left = 1
      withAnimation(reduceMotion ? nil : .linear(duration: lifetime)) { left = 0 }
    }
    .task(id: toast.id) {
      try? await Task.sleep(for: .seconds(lifetime))
      guard !Task.isCancelled else { return }
      toast.expire()
    }
  }
}

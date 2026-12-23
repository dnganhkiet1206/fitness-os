import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Tab Dinh dưỡng (#527 Phase 3) — `(tabs)/nutrition.tsx`, đúng thứ tự khối
/// của RN:
/// - "Hôm nay": thẻ calo + macro (`NutritionCard`) với lối xu hướng 7 ngày
///   ngay dưới, "Ghi bữa" (`MealLogActions`: Tìm món / Nhập tay — ảnh và mã
///   vạch chưa port), Nước (`WaterWidget`), Thực phẩm bổ sung, "Bữa ăn hôm
///   nay" với lối "Ngày khác";
/// - ~~"Kế hoạch ăn" (phân đoạn thứ hai)~~ — GĐ3 (Kiệt duyệt 21/10, mock
///   `gd3-four-areas.html`; QĐ 4): bỏ bộ chọn; kế hoạch ăn, đi chợ, thực phẩm của
///   tôi và thực phẩm bổ sung xuống mục "Thêm" cuối trang. Không xoá màn nào.
///
/// Chất liệu chung với Hôm nay: kính trên nền giấy, một vầng sáng rất nhạt
/// màu bữa ăn ở đầu trang.
///
/// Sổ thuộc PHIÊN (`NutritionBooks`, dựng và đóng ở `SignedInScope`): thẻ, màn
/// và kế hoạch nhắc nhở cùng đọc một bản.
struct NutritionTab: View {
  /// Sổ của phiên (`SignedInScope`) — cùng sổ mà kế hoạch nhắc nhở đọc.
  @Environment(NutritionBooks.self) private var books: NutritionBooks?
  @Environment(AppServices.self) private var services: AppServices?
  /// Số hôm nay của thẻ calo; dựng khi biết người dùng, đọc lại mỗi lần tab hiện.
  @State private var today: NutritionTodayBook?
  /// Bữa của hôm nay (`DayMeals` của RN) — cùng sổ / cùng thẻ với màn Nhật ký.
  @State private var meals: MealDiaryBook?
  /// Kế hoạch ăn của mục "Thêm" (GĐ3).
  @State private var plans: MealPlansBook?
  /// Danh sách đi chợ của mục "Thêm" (#527, N1).
  @State private var grocery: GroceryBook?
  /// Gợi ý chỉnh calo (09/11) — cùng sổ với màn Hiệu chỉnh mục tiêu.
  @State private var calorieGoals: SmartGoalsBook?
  /// Calo theo ngày cho chấm "đã ghi" của dải ngày (13/11, dải ngày chung).
  @State private var week: NutritionInsightsBook?
  /// Chữ lớn (AX): tiêu đề "Bữa ăn hôm nay" và nút "Ăn như hôm qua" xếp hai dòng.
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) private var scenePhase
  /// Trang này đang hiện trong Performance: chuyển từ Tập luyện sang thì đọc lại như lúc đổi tab.
  @Environment(\.performanceShown) private var shown
  @Environment(PerformanceNav.self) private var performanceNav: PerformanceNav?
  /// Chuyển cảnh zoom của trang (Kiệt 03/12: chỗ nào liên kết thì liền mạch như một khối).
  @Namespace private var zoom
  /// Chiều cao hàng tiêu đề, cho chỗ ghim của hàng nút (`performanceScrollSync`).
  @State private var titleHeight: CGFloat = 0

  var body: some View {
    NavigationStack {
      ScrollView {
        // Hàng nút Performance ghim ở đầu khi cuộn (Kiệt 03/12: đổi trang không phải cuộn ngược lên).
        LazyVStack(spacing: DS.Spacing.md, pinnedViews: [.sectionHeaders]) {
          header.performanceHeader()
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { titleHeight = $0 }
          Section {
            // Màn rộng (iPad, iPhone Duo mở): số của hôm nay và ô ghi bên trái, các bữa bên phải (22/12).
            PageColumns {
              todaySegment
            } trailing: {
              mealsSegment
              moreSection
            }
          } header: {
            PerformanceSwitcher().performanceSwitcherVisibility()
          }
        }
        .padding(DS.Spacing.md)
        .padding(.bottom, DS.Spacing.lg)
      }
      // Kéo để làm mới (Kiệt 26/10: mọi trang có dữ liệu đổi được thì được kéo;
      // trước đây 13/10 chỉ Hôm nay có). Tab vẫn tự đọc lại mỗi lần hiện và sau
      // mỗi lần ghi.
      // Độ cuộn mà hàng nút bắt đầu ghim: lề trên + tiêu đề + khoảng cách.
      .mainPage()
      .performanceScrollSync(pin: titleHeight > 0 ? DS.Spacing.md * 2 + titleHeight : 0)
      // Popup "Đã xoá · Hoàn tác" có đếm ngược (Kiệt 13/12) nổi trên thanh tab, không nằm giữa trang.
      .undoToastHost()
      .refreshable { await refreshAll() }
      // Gốc của stack: chạy cả khi quay lại từ Nhật ký / Ghi bữa, không chỉ khi
      // đổi tab — số của hôm nay đổi ở những màn ấy.
      .onAppear { Task { await reload() } }
      .navigationTitle(Text("tab.nutrition"))
      // Đầu trang nằm trong nội dung như Hôm nay: thanh điều hướng của trang
      // gốc để lại một hàng trống ~60pt dưới Dynamic Island (chủ dự án báo,
      // 13/10). Màn con vẫn có thanh của chúng.
      .toolbar(.hidden, for: .navigationBar)
      .statusBarScrim()
      .scrollContentBackground(.hidden)
      // Trong Performance nền giấy chung nằm ở `PerformanceTab` (hai trang một khối).
      .background { if performanceNav == nil { TodayAmbient(accent: .meal) } }
      .performanceStackBackground()
      // iOS 26: sau một lần zoom, vuốt-về ở trang gốc làm cả trang co lại (#636) — khoá ở gốc.
      .background { RootSwipeGuard() }
      .navigationDestination(for: WaterRoute.self) { route in
        if let water = books?.water { WaterView(book: water).todayZoom(ifFrom: route.zoom, in: zoom) }
      }
      .navigationDestination(for: SupplementsRoute.self) { _ in
        if let supplements = books?.supplements { SupplementsView(book: supplements) }
      }
      .navigationDestination(for: DiaryRoute.self) { route in
        DiaryScreen(userId: route.userId, date: route.date).todayZoom(ifFrom: route.zoom, in: zoom)
      }
      .navigationDestination(for: FoodsRoute.self) { route in
        FoodsScreen(userId: route.userId, recent: route.recent)
      }
      .navigationDestination(for: InsightsRoute.self) { route in
        InsightsScreen(userId: route.userId).todayZoom(ifFrom: route.zoom, in: zoom)
      }
      .navigationDestination(for: MealPlansRoute.self) { route in
        MealPlansScreen(userId: route.userId)
      }
      .navigationDestination(for: MealPlanRoute.self) { route in MealPlanScreen(route: route) }
      .navigationDestination(for: GroceryRoute.self) { _ in
        if let grocery { GroceryView(book: grocery) }
      }
    }
    .loadTask { await books?.loadOnce() }
    .loadTask(id: userId) {
      guard let userId else { return }
      if today?.userId != userId {
        today?.close()
        today = services?.makeNutritionToday(userId: userId)
        meals?.close()
        meals = services?.makeMealDiary(userId: userId)
        plans = nil
        grocery?.close()
        grocery = nil
        calorieGoals?.close()
        calorieGoals = nil
        week?.close()
        week = services?.makeNutritionInsights(userId: userId)
        await week?.load()
      }
      if calorieGoals == nil {
        calorieGoals = services?.makeSmartGoals(userId: userId, today: LocalDate(SystemWallClock().nowMillis(), in: .current))
        await calorieGoals?.load()
      }
      if plans == nil {
        plans = services?.makeMealPlans(userId: userId)
        // Dấu "có kế hoạch" của dải tuần và đích của lối kế hoạch ăn (04/12): đọc ngay, không đợi lần hiện sau.
        await plans?.load()
      }
      if grocery == nil { grocery = services?.makeGrocery(userId: userId) }
    }
    .onChange(of: today?.userId) { Task { await reload() } }
    // Bữa sửa / xoá ở Nhật ký (màn riêng, sổ riêng) hay ghi ở chỗ khác (Ghi nhanh, widget) đã lên
    // server: thẻ calo và các khung bữa của tab đọc lại — trước đây giữ số cũ tới lần đổi tài khoản
    // hay ra tiền cảnh (12/11, rà cùng lỗi "đổi rồi mà ngoài không đổi" của Tập luyện).
    .onChange(of: services?.mealDiaryRebuilt) { _, pulse in
      if pulse != nil { Task { await reload() } }
    }
    .onChange(of: services?.sync.pendingCount) { old, new in
      // Đợi hết lượt gửi: bản ghi rời hàng đợi NGAY khi server nhận, còn `daily_logs` chỉ dựng lại
      // cuối lượt — đọc ngay thì rơi vào khe "đã gửi, chưa dựng", vòng calo tụt rồi nhảy lại (Kiệt 13/12).
      if let old, let new, new < old {
        Task {
          await services?.sync.settle(atMost: .seconds(5))
          await reload()
        }
      }
    }
    // Ra tiền cảnh, hay để app mở qua nửa đêm: thẻ calo và các bữa sang ngày
    // mới (trước 24/10 thì giữ số của hôm qua tới khi đổi tài khoản).
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { rollDay() }
    }
    .onNewDay { rollDay() }
    // Chuyển từ Tập luyện sang: đọc lại SAU khi trượt trang xong (≈ 0,5 s), và chỉ khi lần đọc trước
    // đã cũ. Đọc 5 nguồn ngay lúc trượt làm cả trang dựng lại giữa hoạt ảnh — rớt khung hình khi đổi
    // Dinh dưỡng ↔ Tập luyện (Kiệt 11/12: "drop fps hoặc kiểu k mượt"). Ghi ở chỗ khác vẫn đọc lại
    // ngay qua `pendingCount` / `mealDiaryRebuilt` ở trên. Rời trang trước khi hết chờ thì huỷ.
    .task(id: shown) {
      guard shown else { return }
      try? await Task.sleep(for: .milliseconds(600))
      guard !Task.isCancelled, shown, Date().timeIntervalSince(lastReload) > Self.reloadAfter else { return }
      await reload()
    }
  }

  private static func hasMeals(_ book: MealDiaryBook) -> Bool {
    if case .ready(let list) = book.phase { return !list.isEmpty }
    return false
  }

  private func rollDay() {
    meals?.followToday()
    Task { await reload() }
  }

  /// Phân đoạn "Hôm nay" (thiết kế lại 13/10, `docs/design/nutrition/REDESIGN.md`):
  /// thẻ ngân sách (còn lại + macro + "7 ngày"), ô ghi bữa, các khung bữa của
  /// hôm nay, rồi Nước + Thực phẩm bổ sung trong một thẻ danh sách.
  @ViewBuilder private var todaySegment: some View {
    // Dải ngày DƯỚI thanh phân đoạn (15/10, chủ dự án): trên thanh thì đổi
    // sang Kế hoạch ăn làm thanh nhảy lên / xuống — như dải tuần của Tập luyện.
    // Cùng khoảng trên như dải tuần của Tập luyện: hai trang của Performance khớp nhau khi đổi
    // trang, không bên cao bên thấp (Kiệt 03/12).
    // Dải + chú giải + dòng gợi ý gộp một nhóm sát nhau (Kiệt 10/12: "khoảng trống khá rộng").
    if let userId { VStack(spacing: 6) { dayStrip(userId) } }
    if let today { NutritionTodayCard(book: today) }
    // Gợi ý chỉnh calo ở ngay chỗ mục tiêu hiện (09/11, mock ①): chỉ khi ăn sát
    // mục tiêu mà cân vẫn lệch, và chưa "Để sau".
    if let calorieGoals {
      LowIntakeRow(book: calorieGoals)
      CalorieHintRow(book: calorieGoals)
    }
    if let userId {
      MealLogBar(userId: userId) { Task { await reload() } }
    }
    // Hai chỗ ghi, không trùng (Kiệt 13/12: "có tới 3 chỗ log và 2 chỗ log trùng nhau"): ô "Bạn vừa ăn
    // gì?" ở trên để ghi món mới; "Bữa ăn hôm nay" mỗi khung một chạm — theo kế hoạch, hay bữa quen
    // của khung ấy khi chưa có kế hoạch. Danh sách "Ghi nhanh bữa quen" riêng đã bỏ; "Ăn như hôm qua"
    // thành nút nhỏ cạnh tiêu đề.
  }

  /// Các bữa của hôm nay, rồi Nước.
  @ViewBuilder private var mealsSegment: some View {
    if let meals {
      // Chữ lớn (AX): tiêu đề + nút "Ăn như hôm qua" xếp hai dòng — cùng hàng thì nút bị cắt "Ăn như hô…".
      let header = typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Spacing.xs))
        : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: DS.Spacing.sm))
      header {
        sectionTitle(String(localized: "nc.meals"))
        if let userId { EatLikeYesterdayButton(userId: userId, todayHasMeals: Self.hasMeals(meals)) { Task { await reload() } } }
      }
      DayMealsSection(book: meals, slots: true) { Task { await today?.load() } }
    }
    if books?.water != nil {
      sectionTitle(String(localized: "nc.inDay"))
      // GĐ3: thực phẩm bổ sung xuống "Thêm"; ở đây chỉ còn Nước.
      DayExtrasList(water: books?.water, supplements: nil, zoom: zoom)
    }
  }

  /// "Thêm" (GĐ3, QĐ 4 — dinh dưỡng hỗ trợ tập luyện): kế hoạch ăn, rồi một thẻ
  /// danh sách lối tắt (đi chợ, thực phẩm của tôi, thực phẩm bổ sung). Thư viện
  /// đầy đủ — ô tìm, Của tôi / Gần đây — ở màn Thực phẩm, một chạm.
  @ViewBuilder private var moreSection: some View {
    sectionTitle(String(localized: "progress.more"))
    // Khối kế hoạch ăn đã lên dải tuần (Kiệt 04/12: bỏ khối, lối ở dải tuần như Tập luyện).
    if let userId {
      PlanShortcuts(userId: userId, grocery: grocery, supplements: books?.supplements)
    }
  }

  /// Đầu trang trong nội dung (thiết kế lại 14/10, cùng kiểu Tập luyện /
  /// Cộng đồng): tiêu đề lớn + nút tròn Nhật ký (lịch) và 7 ngày (thống kê);
  /// dưới là dải 7 ngày gần nhất — chạm một ngày đã qua mở Nhật ký ngày ấy.
  private var header: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(alignment: .center, spacing: DS.Spacing.sm) {
        // Trong tab Performance (Kiệt 03/12) tiêu đề là "Performance", hàng nút nằm ngay dưới.
        PerformanceTitle(fallback: "tab.nutrition")
        Spacer(minLength: 0)
        if let userId {
          // Nhật ký bữa ăn: hình cuốn sổ, không phải lịch (19/10, chủ dự án: "icon
          // nhật ký bữa ăn đang để thành lịch dễ bị nhầm lẫn").
          NavigationLink(value: DiaryRoute(userId: userId, zoom: "round.diary")) { roundIcon("book.pages") }
            .buttonStyle(TodayPressStyle())
            .matchedTransitionSource(id: "round.diary", in: zoom)
            .accessibilityLabel(Text(String(localized: "diary.title")))
          NavigationLink(value: InsightsRoute(userId: userId, zoom: "round.insights")) { roundIcon("chart.bar.xaxis") }
            .buttonStyle(TodayPressStyle())
            .matchedTransitionSource(id: "round.insights", in: zoom)
            .accessibilityLabel(Text(String(localized: "nc.week")))
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func roundIcon(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(.body.weight(.semibold))
      // Vòng 40 pt cố định: chặn cỡ biểu tượng, kẻo tràn vòng ở cỡ chữ trợ năng (soát AX3 03/12).
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .frame(width: 40, height: 40)
      .background(Circle().fill(.thinMaterial))
      .overlay(Circle().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.12), lineWidth: 0.75))
      .frame(minWidth: 44, minHeight: 44)
      .contentShape(Rectangle())
  }

  /// Dải ngày chung (13/11): tuần T2→CN, hôm nay tô màu Bữa ăn. Từ 04/12 (Kiệt: "phần kế hoạch ăn
  /// cũng làm tương tự như bên tập luyện để 2 bên trùng nhau") dải tuần làm như Tập luyện: cùng bộ dấu
  /// (`weekDayPlanMarks`) có chú giải, chạm dải hay dòng gợi ý bên dưới mở kế hoạch ăn đang dùng (chưa có
  /// thì danh sách kế hoạch, nơi tạo mới). Nhật ký ngày cũ mở bằng nút sổ tròn ở đầu trang.
  @ViewBuilder private func dayStrip(_ userId: String) -> some View {
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    let dates = WeekDay.week(of: today)
    let marks = Self.marks(dates: dates, today: today, logged: loggedDays(today), planned: plannedDays)
    let accent = MascotRoomView.signalColor(.meal)
    let days = zip(dates, marks).map { WeekDay(date: $0, mark: $1) }
    planLink(userId) {
      WeekDayStrip(
        days: days, today: today, selected: today, accent: accent
      )
      .environment(\.weekDayPlanMarks, true)
      .contentShape(Rectangle())
      // Lề trên chỉ của dải (không phải của cả nhóm: chú giải và dòng gợi ý lệch xuống so với Tập luyện).
      .padding(.top, DS.Spacing.sm)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text("logday.plan.title"))
      .accessibilityValue(Text(verbatim: WeekDay.spoken(days)))
    }
    .buttonStyle(.plain)
    .accessibilityHint(Text("nutrition.plan.open"))
    .accessibilityIdentifier("nutrition.week")
    // ~~Chú giải bộ dấu (04/12)~~ bỏ 17/12 (Kiệt, gọn màn): dòng gợi ý ngay dưới đã mở kế hoạch ăn; chú giải
    // đầy đủ ở Kế hoạch tuần.
    // Gợi ý dải tuần bấm được, như dòng "Chạm vào tuần để mở kế hoạch tuần" của Tập luyện.
    planLink(userId) {
      HStack(spacing: 3) {
        Text("nutrition.plan.hint")
        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
      }
      .font(DS.TextStyle.caption)
      .foregroundStyle(accent)
      .frame(maxWidth: .infinity)
      .frame(minHeight: 32)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.top, -DS.Spacing.xs)
    .accessibilityIdentifier("nutrition.plan.hint")
  }

  /// Ngày đã ghi bữa trong tuần.
  private func loggedDays(_ today: LocalDate) -> Set<LocalDate> {
    var logged: Set<LocalDate> = []
    if case .ready(let rows)? = week?.phase { for r in rows { logged.insert(r.date) } }
    // hôm nay: theo bữa đã có ở danh sách của tab (kể cả bữa đang chờ gửi), không đợi `daily_logs`
    if case .ready(let list)? = meals?.phase, !list.isEmpty { logged.insert(today) }
    return logged
  }

  /// Ngày trong tuần (0 = thứ Hai, như `MealPlans.dayIndex`) có món trong một kế hoạch ăn.
  private var plannedDays: Set<Int> {
    guard let plans, case .ready(let list) = plans.phase else { return [] }
    return Set((0..<7).filter { MealPlans.activePlan(list, fill: plans.fill, day: $0) != nil })
  }

  /// Dấu từng ngày: đã ghi → đặc; ngày đã qua chưa ghi → nét đứt; hôm nay / sắp tới có món theo kế
  /// hoạch → vòng; còn lại không dấu.
  static func marks(dates: [LocalDate], today: LocalDate, logged: Set<LocalDate>, planned: Set<Int>) -> [WeekDay.Mark] {
    dates.enumerated().map { i, d in
      if logged.contains(d) { return .done }
      if d.daysSinceEpoch < today.daysSinceEpoch { return .missed }
      return planned.contains(i) ? .planned : .none
    }
  }

  /// Lối mở kế hoạch ăn có món cho hôm nay (như Kế hoạch tuần của Tập luyện); chưa có thì danh sách
  /// kế hoạch (tạo mới ở đó).
  @ViewBuilder private func planLink<Label: View>(_ userId: String, @ViewBuilder label: () -> Label) -> some View {
    if let plans, case .ready(let list) = plans.phase,
      let p = MealPlans.activePlan(list, fill: plans.fill, day: MealPlans.dayIndex(Date()))
    {
      NavigationLink(value: MealPlanRoute(userId: userId, planId: p.id, plan: p), label: label)
    } else {
      NavigationLink(value: MealPlansRoute(userId: userId), label: label)
    }
  }

  private func sectionTitle(_ text: String) -> some View {
    Text(verbatim: text)
      .font(DS.TextStyle.title)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .accessibilityAddTraits(.isHeader)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 4)
      .padding(.top, DS.Spacing.sm)
  }

  private var userId: String? { books?.water?.userId ?? books?.supplements?.userId }

  /// Thẻ calo và các bữa của hôm nay cùng đọc lại (song song).
  /// Lần đọc lại gần nhất — đổi trang trong khoảng này không đọc lại.
  @State private var lastReload = Date.distantPast
  private static let reloadAfter: TimeInterval = 20

  private func reload() async {
    lastReload = Date()
    async let card: Void = loadToday()
    async let goals: Void? = calorieGoals?.load()
    async let days: Void? = week?.load()
    async let planList: Void? = plans?.load()
    await meals?.load()
    await card
    _ = await (goals, days, planList)
  }

  private func loadToday() async { await today?.load() }

  /// Kéo để làm mới: mọi thứ tab hiện, kể cả nước / bổ sung / kế hoạch / đi chợ.
  private func refreshAll() async {
    async let day: Void = reload()
    async let water: Void? = books?.water?.refresh()
    async let supplements: Void? = books?.supplements?.refresh()
    async let plans: Void? = plans?.load()
    async let grocery: Void? = grocery?.refresh()
    _ = await (day, water, supplements, plans, grocery)
  }
}

/// Đích điều hướng của thẻ → màn Nước.
struct WaterRoute: Hashable {
  /// Zoom source id when opened from the water card (the card grows into the page); `nil` = push.
  var zoom: String? = nil
}

/// Đích điều hướng của hàng → màn Thực phẩm bổ sung.
struct SupplementsRoute: Hashable {}

/// Đích điều hướng của hàng → màn Nhật ký bữa ăn (của đúng người đang đăng nhập).
struct DiaryRoute: Hashable {
  let userId: String
  /// Ngày mở (dải ngày đầu tab, 14/10). `nil` = hôm nay.
  var date: LocalDate? = nil
  /// Id nguồn zoom khi mở từ nút tròn (nút phóng thành trang, 03/12); `nil` = đẩy thường.
  var zoom: String? = nil
}

/// Đích điều hướng của hàng → màn Thực phẩm (của đúng người đang đăng nhập).
struct FoodsRoute: Hashable {
  let userId: String
  /// Mở thẳng đoạn "Gần đây" ("Xem thêm" dưới Gần đây của tab).
  var recent = false
}

/// Sổ thư viện thuộc MÀN: rời màn / đổi tài khoản thì đóng.
struct FoodsScreen: View {
  let userId: String
  var recent = false
  @Environment(AppServices.self) private var services
  @State private var book: FoodLibraryBook?

  var body: some View {
    Group {
      if let book {
        FoodListView(book: book, segment: recent ? .recent : .mine)
      } else {
        DSLoadingView()
      }
    }
    // tiêu đề lớn đặt ở lớp bọc (Kiệt 12/11): lúc đang tải chưa có ScrollView, đặt ở màn con
    // thì tiêu đề lớn bị thu lại và không hiện
    .navigationTitle(String(localized: "foods.title"))
    .navigationBarTitleDisplayMode(.large)
    .task {
      if book == nil { book = services.makeFoodLibrary(userId: userId) }
    }
    // Không đóng sổ ở `onDisappear` (22/12): đổi tab cũng gọi nó. Quay lại thì trang còn đó mà sổ đã đóng: sửa món,
    // gắn sao, kéo để làm mới đều báo hỏng tới khi mở lại trang.
  }
}

/// Ô ghi bữa (thiết kế lại 13/10) — `MealLogActions` của RN thu về MỘT viên
/// như ô tìm, vì tìm là cách chính: chạm → màn ghi với con trỏ trong ô tìm.
/// Kiệt 20/12 (một chạm là vào): camera → thẳng Chụp ảnh món (AI); mã vạch → thẳng máy quét;
/// bút → màn ghi với con trỏ trong ô tìm; món không có thì "Không thấy đúng món?" cuối kết quả
/// mở tấm tự nhập (AI điền sẵn số).
struct MealLogBar: View {
  /// Edge function AI đã deploy chưa — nút chụp ảnh món chỉ hiện khi có (15/10).
  @Environment(AppServices.self) private var services: AppServices?
  let userId: String
  /// Sheet ghi bữa đóng lại — thẻ ngân sách đọc lại số của hôm nay.
  var onClose: () -> Void = {}
  @State private var open: LogMealView.Start?
  /// Chụp / Mã vạch mở THẲNG camera (Kiệt 20/12: "chỉ một nhấn là vào luôn"), như ở Hôm nay;
  /// có món rồi mới mở màn ghi bữa với món điền sẵn.
  @State private var photographing = false
  @State private var scanning = false
  @State private var scanned = ScannedFoods()

  var body: some View {
    let meal = MascotRoomView.signalColor(.meal)
    HStack(spacing: 0) {
      Button { open = .search } label: {
        HStack(spacing: 10) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(meal)
          Text(String(localized: "nc.log.prompt"))
            .font(.system(size: 17))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        .padding(.leading, 18)
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "nc.way.search.a11y")))
      .accessibilityIdentifier("nutrition.search")
      Divider().frame(height: 24).opacity(0.6)
      // Chụp ảnh món cần edge function AI — ẩn khi chưa deploy (`AppServices.probeAI`).
      if services?.isAIDeployed(.scanFood) == true {
        Button { photographing = true } label: {
          Image(systemName: "camera")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(width: 46, height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "sf.a11y")))
      }
      Button { scanning = true } label: {
        Image(systemName: "barcode.viewfinder")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(width: 46, height: 52)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "scan.a11y")))
      Button { open = .search } label: {
        Image(systemName: "square.and.pencil")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(width: 52, height: 52)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "nc.way.manual.a11y")))
    }
    .background(Capsule().fill(.regularMaterial))
    .overlay(Capsule().strokeBorder(meal.opacity(0.55), lineWidth: 1.5))
    // Bóng từ hình, không từ nội dung (05/12, "tụt fps") — xem `DSOuterShadow`.
    .background { DSOuterShadow(shape: Capsule(), color: meal.opacity(0.12), radius: 10, y: 4) }
    .dsHaptic(.selection, trigger: open)
    .sheet(item: $open, onDismiss: onClose) { start in
      LogMealView(userId: userId, start: start)
    }
    .fullScreenCover(isPresented: $photographing, onDismiss: openScanned) {
      // Chụp xong "Thêm vào bữa" là lưu luôn (Kiệt 11/12).
      ScanFoodView { foods in scanned = ScannedFoods(foods: foods, saveAtOnce: true) }
    }
    .fullScreenCover(isPresented: $scanning, onDismiss: openScanned) {
      // Mã vạch: món vào khay để xem lại rồi Lưu (xác nhận nhãn, #1146).
      ScanBarcodeView { food in
        scanned = ScannedFoods(foods: [food.mealFood(id: UUID().uuidString.lowercased())], saveAtOnce: false)
      }
    }
    .sheet(isPresented: $scanned.showsLog, onDismiss: {
      scanned = ScannedFoods()
      onClose()
    }) {
      LogMealView(userId: userId, prefill: scanned.foods, saveAtOnce: scanned.saveAtOnce)
    }
  }

  /// Camera đã đóng: có món thì mở màn ghi bữa với món ấy; Huỷ thì thôi.
  private func openScanned() {
    guard !scanned.foods.isEmpty else { return }
    scanned.showsLog = true
  }

  struct ScannedFoods {
    var foods: [MealLog.Food] = []
    var saveAtOnce = false
    var showsLog = false
  }
}

extension LogMealView.Start: Identifiable {
  var id: Self { self }
}

/// Màn "Nhật ký bữa ăn" (Kiệt 14/12): không có ngày → sổ lịch sử 30 ngày; có ngày (deep link
/// `diary?date=`) → thẳng màn sửa ngày ấy.
struct DiaryScreen: View {
  let userId: String
  var date: LocalDate?

  var body: some View {
    if let date {
      DiaryDayScreen(userId: userId, date: date)
    } else {
      MealHistoryScreen(userId: userId)
    }
  }
}

/// Đích "sửa một ngày" từ sổ lịch sử.
struct DiaryDayRoute: Hashable {
  let userId: String
  let date: LocalDate
}

/// Sửa bữa của MỘT ngày (đổi khẩu phần, xoá, ghi thêm). Sổ thuộc MÀN: mở là một sổ mới, rời màn
/// thì đóng — lượt đọc về muộn không đổi gì nữa.
struct DiaryDayScreen: View {
  let userId: String
  var date: LocalDate?
  @Environment(AppServices.self) private var services
  @State private var book: MealDiaryBook?
  @State private var week: NutritionInsightsBook?

  var body: some View {
    Group {
      if let book {
        DiaryView(book: book, week: week, suggest: false)
      } else {
        DSLoadingView()
      }
    }
    .navigationTitle(String(localized: "diary.day.title"))
    .navigationBarTitleDisplayMode(.inline)
    .task {
      if book == nil { book = services.makeMealDiary(userId: userId, date: date) }
      if week == nil { week = services.makeNutritionInsights(userId: userId, back: MealHistory.windowDays) }
    }
    // Không đóng sổ ở `onDisappear`: như `FoodsScreen`.
  }
}

/// "Trong ngày": Nước và Thực phẩm bổ sung trong MỘT thẻ danh sách, hàng kiểu
/// "Your day" của Hôm nay (thiết kế lại 13/10). Nước: một chạm thêm mức nhanh
/// đầu tiên ("+250 ml" / "+8 oz") — các mức khác và nút bớt ở màn Nước. Lần
/// đọc đầu hỏng / đang tải thì hàng không có số — không bao giờ "0" giả.
struct DayExtrasList: View {
  let water: WaterBook?
  let supplements: SupplementBook?
  /// Không gian zoom của trang chứa: thẻ Nước phóng thành trang Nước (03/12).
  var zoom: Namespace.ID?
  @Environment(AppServices.self) private var services
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  @State private var feedback = WaterFeedback()
  @State private var taps = 0

  private var unit: Water.Unit { services.preferences.volumeUnit }

  /// Hai ô cạnh nhau (thiết kế lại 14/10): tên + số lớn Menlo; Nước có nút
  /// thêm nhanh ở đáy ô. Chạm phần trên mở màn chi tiết.
  var body: some View {
    VStack(spacing: DS.Spacing.xs) {
      HStack(alignment: .top, spacing: DS.Spacing.sm) {
        if let water { waterTile(water) }
        if let supplements { supplementsTile(supplements) }
      }
      WaterFeedbackLine(feedback: feedback)
    }
    .dsHaptic(.button, trigger: taps)
  }

  private func tileHead(_ symbol: String, tint: Color, filled: Bool, title: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        glyph(symbol, tint: tint, filled: filled)
        Spacer(minLength: 0)
        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
      Text(verbatim: title)
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .lineLimit(1)
      Text(verbatim: value)
        .font(DS.TextStyle.number(20, .title3).weight(.bold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
  }

  private func waterTile(_ book: WaterBook) -> some View {
    let tint = MascotRoomView.signalColor(.water)
    let target = Water.target(profile?.profile?.waterTargetMl)
    let step = Water.quickAmounts(unit).first ?? 250
    let value = book.loaded ? Water.progressLabel(ml: Double(book.totalMl), targetMl: target, unit, locale: .app) : "—"
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      NavigationLink(value: WaterRoute(zoom: zoom == nil ? nil : "water")) {
        tileHead("drop.fill", tint: tint, filled: book.loaded && book.totalMl > 0,
                 title: String(localized: "water.card.title"), value: value)
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(String(localized: "water.card.title")))
      .accessibilityValue(Text(verbatim: book.loaded
        ? WaterView.summaryValue(book.totalMl, target: target,
            pct: Water.percent(totalMl: book.totalMl, targetMl: target), unit: unit) : ""))
      .accessibilityAddTraits(.isButton)
      if book.loaded {
        Button {
          taps += 1
          Task { await feedback.add(Water.toMl(Double(step), unit), to: book, online: services.sync.online) }
        } label: {
          Text(verbatim: "+\(step) \(Water.unitLabel(unit))")
            .font(.system(size: 14, weight: .semibold).monospacedDigit())
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(Capsule().fill(tint.opacity(0.14)))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(TodayPressStyle())
        .accessibilityLabel(Text(String(localized: "water.a11y.add \(String(step)) \(Water.unitLabel(unit))")))
      }
    }
    .padding(DS.Spacing.md)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .todayCard()
    .modifier(ZoomSource(id: "water", space: zoom))
  }

  private func supplementsTile(_ book: SupplementBook) -> some View {
    let tint = MascotRoomView.signalColor(.steps)
    let done = !book.items.isEmpty && book.takenCount >= book.items.count
    return NavigationLink(value: SupplementsRoute()) {
      tileHead("pills.fill", tint: tint, filled: done, title: String(localized: "supplements.title"),
               value: book.items.isEmpty ? "—" : "\(book.takenCount)/\(book.items.count)")
        .padding(DS.Spacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .todayCard()
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(String(localized: "supplements.title")))
    .accessibilityValue(Text(book.items.isEmpty ? "" : String(localized: "supplements.row.value \(book.takenCount) \(book.items.count)")))
    .accessibilityAddTraits(.isButton)
  }

  private func glyph(_ symbol: String, tint: Color, filled: Bool) -> some View {
    Image(systemName: symbol)
      .font(.system(size: 14, weight: .semibold))
      .foregroundStyle(tint)
      .frame(width: 34, height: 34)
      .background(Circle().fill(tint.opacity(filled ? 0.2 : 0.1)))
      .accessibilityHidden(true)
  }
}

/// Lối tắt của phân đoạn Kế hoạch ăn: đi chợ ("còn N món") và thư viện thực
/// phẩm — một thẻ danh sách (thiết kế lại 13/10; RN đặt cả thư viện trong tab).
struct PlanShortcuts: View {
  let userId: String
  let grocery: GroceryBook?
  /// GĐ3: thực phẩm bổ sung ở đây (bỏ khỏi Hôm nay và khỏi "Trong ngày").
  var supplements: SupplementBook? = nil
  @Environment(AppServices.self) private var services

  var body: some View {
    VStack(spacing: 0) {
      if let grocery {
        GroceryRow(book: grocery, plain: true)
        Divider().padding(.leading, 58).opacity(0.6)
      }
      NavigationLink(value: FoodsRoute(userId: userId)) {
        HStack(spacing: 12) {
          Image(systemName: "carrot.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(MascotRoomView.signalColor(.steps))
            .frame(width: 34, height: 34)
            .background(Circle().fill(MascotRoomView.signalColor(.steps).opacity(0.12)))
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "nc.myFoods"))
              .font(.system(size: 17, weight: .semibold))
              .foregroundStyle(DS.Color.foreground.swiftUI)
            Text(String(localized: "nc.myFoods.sub"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle(scale: 0.98))
      if let supplements {
        Divider().padding(.leading, 58).opacity(0.6)
        NavigationLink(value: SupplementsRoute()) {
          shortcut(
            "pills.fill", tint: DS.Color.metricPurple.swiftUI, title: String(localized: "supplements.title"),
            // Chưa có món nào: "Đã uống 0/0" khó hiểu (audit UI 18/12) — nói thẳng là chưa thêm.
            sub: supplements.items.isEmpty
              ? String(localized: "nc.supplements.empty")
              : String(localized: "nc.supplements.today \(supplements.shownTakenCount(writer: services.stateWriter)) \(supplements.items.count)"))
        }
        .buttonStyle(TodayPressStyle(scale: 0.98))
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    .todayCard()
  }

  private func shortcut(_ symbol: String, tint: Color, title: String, sub: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 34, height: 34)
        .background(Circle().fill(tint.opacity(0.12)))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title)
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Text(verbatim: sub)
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right")
        .font(.caption.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 8)
    .frame(minHeight: 60)
    .contentShape(Rectangle())
  }
}


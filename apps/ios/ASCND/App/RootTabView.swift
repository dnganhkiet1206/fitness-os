import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Bốn khu vực (GĐ3, Kiệt duyệt 21/10, mock `gd3-four-areas.html`; PRODUCT_DECISION_V1):
/// Hôm nay · Tập luyện · Dinh dưỡng · Tiến bộ — theo vòng lõi, khác 5 tab của RN
/// (`app-tabs.tsx`). Cộng đồng bỏ khỏi thanh tab (mở từ Tiến bộ); vòng "Trợ lý"
/// (vai `.search`) gộp vào Tiến bộ.
///
/// `progress` giữ giá trị `"assistant"` (link / dữ liệu cũ).
///
/// Kiệt 03/12: Tập luyện và Dinh dưỡng gộp thành một tab **Performance** (hai trang giữ nguyên,
/// chọn bằng hàng nút ở đầu trang — `PerformanceTab`); Tổng kết tuần chuyển từ Tiến bộ sang đó.
/// Thanh tab còn ba mục.
enum AppTab: String, Hashable {
  case today, performance
  case progress = "assistant"
}

struct RootTabView: View {
  /// Mở app luôn ở Hôm nay (Kiệt 22/10: "app vừa mở tự chạy sang tab Tiến bộ" là lỗi) —
  /// không còn nhớ tab cuối qua các lần mở (`@SceneStorage`).
  @State private var selection: AppTab = .today
  @Environment(AppServices.self) private var services
  /// Link `ascnd://` chờ mở (#527 deep link lát 2).
  @Environment(DeepLinkInbox.self) private var links: DeepLinkInbox?
  @State private var linked: DeepLink.Screen?
  @State private var opening: Task<Void, Never>?
  /// "Bắt đầu" ở Hôm nay → tab Tập luyện mở thẳng màn tập.
  @State private var launchWorkout = false
  /// "Hỏi Koa" (thẻ ở Hôm nay, thông báo) → tab Tiến bộ mở thẳng màn chat.
  @State private var openCoach = false
  @State private var openCommunity = false
  /// Tab đã mở Koa Coach (Hôm nay, Dinh dưỡng…): đóng chat thì về lại đó, không
  /// đứng ở Tiến bộ (Kiệt 21/10). `nil` khi chat mở từ chính Tiến bộ.
  @State private var coachReturn: AppTab?
  /// Trang đang xem / thứ tự hai trang của Performance.
  @State private var performance = PerformanceNav()

  /// Tên màn cho góp ý: tab, và trang của Performance.
  private var feedbackScreen: String {
    selection == .performance ? "performance.\(performance.page.rawValue)" : selection.rawValue
  }

  var body: some View {
    TabView(selection: $selection) {
      Tab(value: AppTab.today) {
        TodayTab(
          onStartWorkout: { openTodaysSession() },
          onLogWorkout: { logWorkoutInTraining() })
      } label: {
        tabLabel("tab.today", symbol: "house", tab: .today)
      }
      .accessibilityHint(Text(String(localized: "tab.today.hint")))
      Tab(value: AppTab.performance) {
        PerformanceTab(nav: performance) {
          #if DEBUG
            // Bản Debug: màn thật + các màn thử (Lab) cho Kiệt kiểm trên máy.
            DebugWorkoutsTab(launch: $launchWorkout) { selection = .today }
          #else
            WorkoutsTab(launch: $launchWorkout) { selection = .today }
          #endif
        } nutrition: {
          NutritionTab()
        }
      } label: {
        tabLabel("tab.performance", symbol: "bolt.heart", tab: .performance)
      }
      .accessibilityHint(Text(String(localized: "tab.performance.hint")))
      Tab(value: AppTab.progress) {
        // Tiến bộ = Trợ lý cũ + Koa / Gains + Cơ thể + huy chương (GĐ3).
        AssistantTab(openCoach: $openCoach, openCommunity: $openCommunity) {
          guard let back = coachReturn else { return }
          coachReturn = nil
          selection = back
        }
      } label: {
        tabLabel("tab.progress", symbol: "chart.line.uptrend.xyaxis", tab: .progress)
      }
      .accessibilityHint(Text(String(localized: "tab.progress.hint")))
    }
    // ~~Thanh "đang tập" trên thanh tab (17/12)~~ gỡ 18/12 (Kiệt, ảnh IMG_5173): thanh tab về như cũ;
    // về lại buổi đang tập bằng "Tiếp tục buổi tập" ở thẻ Hôm nay.
    // Dải "Ghi nhanh" trên thanh tab (15/10) đã gỡ — Kiệt 03/12: "giờ không còn cần thiết".
    // Mọi việc của nó đã có chỗ khác: thẻ "Hôm nay của bạn" (bữa, nước, ngủ, tập), "Hỏi Koa"
    // và "Kể cho Koa" ở Hôm nay, trang Dinh dưỡng ("Ăn như hôm qua", ô tìm món), Tiến bộ ›
    // Cơ thể (cân nặng). Thanh tab KHÔNG thu nhỏ khi cuộn nữa: thiếu dải phụ, `tabBarMinimizeBehavior`
    // làm Hôm nay tự cuộn lên xuống liên tục (thu nhỏ → đổi vùng an toàn → trang tự cuộn → bung ra…)
    // và dải thẻ "Hôm nay của bạn" đè lên ô "Kể cho Koa" (Kiệt báo 03/12, simulator xác nhận).
    .background(TabBarIcons(symbols: ["house", "bolt.heart", "chart.line.uptrend.xyaxis"], selection: selection))
    .onChange(of: services.sessionRequest) { _, _ in openTodaysSession() }
    // "Ghi món khác" trên thông báo nhắc bữa (Kiệt 01/11): mở màn ghi bữa như Ghi nhanh.
    .onChange(of: services.mealLogRequest) { _, _ in show(.logMeal(date: nil, meal: nil)) }
    // D6 (04/12): trò chuyện chung với Koa đã ngừng — `coachRequest` không còn ai tăng, không mở chat nữa.
    // `openCoachFromHere` / route `.chat` giữ code (không gọi) tới khi gỡ hẳn ở bước sau.
    // Tự đổi tab khi chat đang mở → không còn "về lại" nữa.
    .onChange(of: selection) { _, tab in
      if tab != .progress { coachReturn = nil }
    }
    // Góp ý (Kiệt 13/12): tên màn đang mở đi kèm; lắc máy mở form với ảnh của màn này.
    .onChange(of: feedbackScreen, initial: true) { _, screen in services.feedback.screen = screen }
    .onReceive(NotificationCenter.default.publisher(for: .ascndDeviceShake)) { _ in
      services.feedback.deviceShook(services: services)
    }
    // Ăn mừng huy chương / thử thách (#527, `CelebrationHost` ở layout gốc của
    // RN): trên mọi tab, phủ cả thanh tab.
    .overlay { CelebrationHost(queue: services.celebrations, waiting: services.workoutOnScreen) }
    // Koa ló lên ở mọi tab khi xu của việc vừa xong tự về (đợt 2A).
    .overlay { KoaPeekHost(tab: selection) }
    // Link tới một màn: mở tab của nó, rồi màn ấy thành sheet. `initial`: link
    // đến lúc chưa đăng nhập được mở ngay khi cây của phiên dựng xong.
    .onChange(of: links?.pending, initial: true) { _, _ in
      guard let target = links?.take() else { return }
      // Đang tập: màn của link hiện trên màn tập; link chỉ mở một tab (widget Koa) thì ở lại buổi tập.
      if services.workoutOnScreen {
        if case .screen(let screen) = target, screen != .koaRoom { show(screen) }
        return
      }
      selection = AppTab(target.tab)
      if let page = PerformancePage(target.tab) { performance.select(page) }
      // Phòng Koa là một trang của Hôm nay, không phải sheet.
      if case .screen(let screen) = target, screen != .koaRoom {
        show(screen)
      } else {
        // Link tới một tab: tấm phủ của link trước che mất tab ấy (22/12, thử thật). Màn đang ghi dở thì giữ,
        // vì đóng nó là mất thứ người dùng vừa gõ.
        if let linked, !linked.isLogging { self.linked = nil }
        if target == .screen(.koaRoom) { services.koaRoomRequested = true }
      }
      if target.tab == .community { openCommunity = true }
    }
    .sheet(
      isPresented: Binding(get: { linked != nil }, set: { if !$0 { linked = nil } }),
      onDismiss: { services.noteLinkClosed() }
    ) {
      if let linked { DeepLinkScreen(screen: linked) }
    }
  }

  /// Opens a linked screen as a sheet once whatever is on screen has finished closing.
  ///
  /// 22/12 (thử thật): lệnh mở sheet rơi đúng lúc màn khác đang đóng thì SwiftUI bỏ, mà `linked` vẫn khác `nil`, nên
  /// các lần bấm sau cũng không mở gì. Chờ màn cũ đóng hẳn rồi mới đặt. Tấm phủ không tự đóng (sheet của chính trang
  /// ấy) thì đặt luôn: SwiftUI tự thay. Đang tập thì mở trên màn tập (`linksOverWorkout`).
  private func show(_ screen: DeepLink.Screen) {
    if services.workoutOnScreen {
      services.linkOverWorkout = screen
      return
    }
    guard linked != screen || Self.presented == nil else { return }
    linked = nil
    opening?.cancel()
    opening = Task { @MainActor in
      var still = 0
      for _ in 0..<60 {
        try? await Task.sleep(for: .milliseconds(50))
        if Task.isCancelled { return }
        guard let over = Self.presented else { break }
        still = over.isBeingDismissed ? 0 : still + 1
        if still >= 8 { break }
      }
      linked = screen
    }
  }

  /// Màn đang phủ lên cây tab, `nil` khi không có gì phủ.
  private static var presented: UIViewController? {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController?.presentedViewController
  }

  /// On an iPad the system draws the tabs as a bar of names at the top of the screen (iPadOS 18 and later), so there an
  /// icon-only label would be an empty button. The iPhone keeps icons only.
  ///
  /// iPad: hệ thống vẽ thanh tab ở TRÊN màn, chỉ hiện tên; để mỗi hình thì nút trống trơn. iPhone vẫn chỉ hình.
  private static let namesTabs = UIDevice.current.userInterfaceIdiom == .pad

  /// Nhãn một tab — chỉ icon, không chữ (Kiệt 10/12: "chỉ cần icon, về trong trang có sẵn rồi");
  /// tên tab vẫn đọc cho VoiceOver / UI test. Tab đang chọn: icon mẫu, hệ thống tô màu mực.
  /// Tab khác: icon đã tô sẵn mực mờ và vẽ "nguyên bản" — thanh Liquid Glass iOS 26 bỏ qua màu
  /// "không chọn" của `UITabBarAppearance` / `unselectedItemTintColor` nhưng không tô lại ảnh gốc.
  ///
  /// 21/12 (Kiệt, ảnh: icon Performance sáng dù đang ở Hôm nay): SwiftUI có lúc không đẩy nhãn mới xuống
  /// thanh tab, tab vừa rời giữ icon mẫu và sáng như đang chọn. `TabBarIcons` đặt lại hai ảnh của mỗi mục
  /// (`image` mờ, `selectedImage` mẫu) sau mỗi lần đổi tab, để UIKit tự đổi. Nhãn vẫn theo tab đang chọn vì
  /// SwiftUI ghi đè ảnh của mục mỗi lần dựng lại; hai lớp cùng đúng thì bên nào ghi sau cũng đúng.
  @ViewBuilder private func tabLabel(_ key: String.LocalizationValue, symbol: String, tab: AppTab) -> some View {
    if Self.namesTabs {
      tabContent(key, symbol: symbol, tab: tab).labelStyle(.titleAndIcon)
    } else {
      tabContent(key, symbol: symbol, tab: tab).labelStyle(.iconOnly)
    }
  }

  private func tabContent(_ key: String.LocalizationValue, symbol: String, tab: AppTab) -> some View {
    Label {
      Text(String(localized: key))
    } icon: {
      if selection == tab {
        Image(systemName: symbol)
      } else {
        Image(uiImage: TabBarIcons.dimmed(symbol))
      }
    }
  }

  /// Buổi theo lịch hôm nay: sang Tập luyện, mở buổi nếu hôm nay có (không có thì
  /// chỉ mở tab) — cùng đường với "Bắt đầu" ở Hôm nay.
  private func openTodaysSession() {
    selection = .performance
    performance.select(.workouts)
    launchWorkout = true
  }

  /// Buổi phát sinh ngoài lịch: ghi tay, chỉ trong tab Tập luyện (Kiệt 22/10).
  /// Mở Koa Coach (ở tab Tiến bộ) và nhớ tab đang đứng để đóng chat là về lại.
  private func openCoachFromHere() {
    coachReturn = selection == .progress ? nil : selection
    selection = .progress
    openCoach = true
  }

  private func logWorkoutInTraining() {
    selection = .performance
    performance.select(.workouts)
    show(.logWorkout)
  }
}

#if DEBUG
  /// Tab Tập luyện của bản Debug: màn thật (như Release) hoặc Lab. Nhớ lựa
  /// chọn qua các lần mở app.
  private struct DebugWorkoutsTab: View {
    @Binding var launch: Bool
    let onBackToToday: () -> Void
    @AppStorage("lab.showsLab") private var showsLab = false

    /// Công tắc App / Lab là một nút nhỏ ở góc (14/10): dải chọn trên cùng che
    /// mất đầu trang của tab khi soát giao diện.
    var body: some View {
      Group {
        if showsLab { LabsView() } else { WorkoutsTab(launch: $launch, onBackToToday: onBackToToday) }
      }
      .overlay(alignment: .bottomTrailing) {
        Button {
          showsLab.toggle()
        } label: {
          Text(verbatim: showsLab ? "App" : "Lab")
            .font(.caption2.weight(.bold).monospaced())
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .opacity(0.7)
        .padding(.trailing, 12)
        .padding(.bottom, 92)
      }
    }
  }

  /// Chọn giữa các màn thử (chỉ bản Debug). Nhớ lựa chọn qua các lần mở app.
  private struct LabsView: View {
    @AppStorage("lab.which") private var which = 0

    var body: some View {
      VStack(spacing: 0) {
        Picker(selection: $which) {
          Text(verbatim: "Workout").tag(0)
          Text(verbatim: "Rest").tag(1)
          Text(verbatim: "3D").tag(2)
        } label: {
          Text(verbatim: "Lab")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.top, 8)
        switch which {
        case 0: WorkoutLabView()
        case 1: RestLabView()
        default: Demo3DLabView()
        }
      }
    }
  }
#endif

/// Gives each tab-bar item a dimmed `image` and a template `selectedImage`, so UIKit itself swaps them when the
/// selection changes. The iOS 26 Liquid Glass bar ignores the unselected tint, and a SwiftUI label that depends
/// on the selection can be left stale (the old tab then stays lit). Re-applied whenever the selection changes,
/// in case SwiftUI rewrote the items.
///
/// Đặt hai ảnh cho mỗi mục thanh tab: mờ khi không chọn, mẫu khi chọn — UIKit tự đổi.
struct TabBarIcons: UIViewControllerRepresentable {
  let symbols: [String]
  let selection: AppTab

  /// Màu mực mờ cho tab không chọn, đổi theo sáng / tối.
  private static let dimInk = UIColor { traits in
    ASCNDApp.ink.resolvedColor(with: traits).withAlphaComponent(0.35)
  }

  static func dimmed(_ name: String) -> UIImage {
    (UIImage(systemName: name) ?? UIImage()).withTintColor(dimInk, renderingMode: .alwaysOriginal)
  }

  func makeUIViewController(context: Context) -> Probe { Probe(symbols: symbols) }
  func updateUIViewController(_ probe: Probe, context: Context) { probe.apply() }

  final class Probe: UIViewController {
    let symbols: [String]
    init(symbols: [String]) {
      self.symbols = symbols
      super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      apply()
    }

    func apply() {
      // chờ một nhịp: SwiftUI đặt mục của thanh tab sau khi cập nhật cây
      DispatchQueue.main.async { [weak self] in
        guard let self, let bar = Self.tabBarController(from: self) else { return }
        for (item, name) in zip(bar.tabBar.items ?? [], symbols) {
          item.image = TabBarIcons.dimmed(name)
          // như SwiftUI vẽ tab đang chọn: bản đặc nếu có
          item.selectedImage = (UIImage(systemName: name + ".fill") ?? UIImage(systemName: name))?
            .withRenderingMode(.alwaysTemplate)
        }
      }
    }

    private static func tabBarController(from vc: UIViewController) -> UITabBarController? {
      var p: UIViewController? = vc
      while let c = p {
        if let t = c as? UITabBarController { return t }
        p = c.parent
      }
      func find(_ c: UIViewController?) -> UITabBarController? {
        guard let c else { return nil }
        if let t = c as? UITabBarController { return t }
        for child in c.children { if let t = find(child) { return t } }
        return find(c.presentedViewController)
      }
      return find(vc.view.window?.rootViewController)
    }
  }
}


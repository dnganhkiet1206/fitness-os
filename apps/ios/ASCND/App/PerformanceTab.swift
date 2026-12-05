import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// One of the two pages inside the Performance tab.
///
/// Trang trong tab Performance (Kiệt 03/12): Tập luyện và Dinh dưỡng gộp một tab.
enum PerformancePage: String, Hashable, CaseIterable {
  case workouts, nutrition

  var title: LocalizedStringResource {
    switch self {
    case .workouts: "tab.workouts"
    case .nutrition: "tab.nutrition"
    }
  }

  var symbol: String {
    switch self {
    // Vẽ lại 03/12 (Kiệt: "vẽ lại icon cho đẹp hơn"): tạ đơn `dumbbell.fill` ở cỡ nhỏ thành "ıI-Iı"
    // khó đọc — dùng người nâng tạ; cả hai nằm trong huy hiệu tròn màu trang (`PerformanceSwitcher.badge`).
    case .workouts: "figure.strengthtraining.traditional"
    case .nutrition: "fork.knife"
    }
  }

  @MainActor var tint: Color {
    switch self {
    case .workouts: MascotRoomView.signalColor(.workout)
    case .nutrition: MascotRoomView.signalColor(.meal)
    }
  }

  var other: PerformancePage { self == .workouts ? .nutrition : .workouts }
}

/// Navigation state of the Performance tab: which page is showing, which page comes first
/// (remembered per account on this device), and the weekly review opened from the round button.
///
/// Trang đang xem, trang đứng đầu (nhớ theo tài khoản trên máy, nút ⇄ đổi một chạm — Kiệt 03/12)
/// và Tổng kết tuần của nút tròn.
@MainActor @Observable final class PerformanceNav {
  /// Trang đang hiện.
  private(set) var page: PerformancePage = .workouts
  /// Trang vừa rời: vẫn vẽ đặc NẰM DƯỚI trong lúc trang mới hiện dần đè lên, rồi mới tắt (không
  /// hoạt ảnh). Hai trang cùng mờ chéo thì đầu trang chung nhạt đi giữa chừng (soát 03/12).
  private(set) var leaving: PerformancePage?
  private var leaveTask: Task<Void, Never>?
  /// Trang đứng đầu hàng nút, cũng là trang mở đầu khi vào app.
  private(set) var first: PerformancePage = .workouts
  /// Tổng kết tuần của nút tròn; `nil` khi màn không dựng được (bảng chữ hỏng, chưa có kho).
  var weekly: WeeklyReviewBook?
  /// Trang đang hiện đã cuộn qua tiêu đề (hàng nút đang ghim). Đổi trang khi đang ghim thì trang mới
  /// cũng cuộn tới chỗ ghim, không nhảy về đầu (Kiệt 03/12) — `performanceScrollSync`.
  var collapsed = false
  /// Độ cuộn của trang đang hiện. Đổi trang khi chưa ghim thì trang mới cuộn tới đúng độ này, để
  /// tiêu đề và hàng nút đứng yên (Kiệt 04/12: trang kia giữ chỗ cuộn cũ → mất tiêu đề, hàng nút nhảy).
  var offset: CGFloat = 0
  private var userId: String?

  var order: [PerformancePage] { [first, first.other] }

  /// Đọc thứ tự đã lưu của tài khoản và mở trang đứng đầu.
  func load(userId: String) {
    guard self.userId != userId else { return }
    self.userId = userId
    first = UserDefaults.standard.string(forKey: Self.key(userId)).flatMap(PerformancePage.init(rawValue:)) ?? .workouts
    page = first
  }

  /// Mở một trang. Trang vừa rời được giữ lại một lúc (`leaving`) để nội dung của nó trượt ra.
  /// (Không dùng `didSet`: thuộc tính của lớp `@Observable` không gọi `didSet` — soát 03/12.)
  func select(_ p: PerformancePage) {
    guard p != page else { return }
    hold(page)
    page = p
  }

  /// Nút ⇄: đổi chỗ hai nút, lần sau vào app mở trang mới đứng đầu. Không đổi trang đang xem.
  func swap() {
    first = first.other
    if let userId { UserDefaults.standard.set(first.rawValue, forKey: Self.key(userId)) }
  }

  private func hold(_ old: PerformancePage) {
    leaving = old
    leaveTask?.cancel()
    leaveTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(650))
      guard !Task.isCancelled else { return }
      var t = Transaction()
      t.disablesAnimations = true
      withTransaction(t) { self?.leaving = nil }
    }
  }

  private static func key(_ userId: String) -> String { "performance.first.\(userId)" }
}

/// Tab Performance (Kiệt 03/12): Tập luyện và Dinh dưỡng giữ nguyên, chỉ chung một tab — còn chỗ
/// cho tính năng sau này. Hai trang cùng sống (mỗi trang giữ vị trí cuộn và màn con đang mở); trang
/// ẩn không nhận chạm và VoiceOver. Hàng nút (`PerformanceSwitcher`) nằm ở đầu trang của mỗi trang.
struct PerformanceTab<Workouts: View, Nutrition: View>: View {
  let nav: PerformanceNav
  @ViewBuilder var workouts: Workouts
  @ViewBuilder var nutrition: Nutrition
  @Environment(WorkoutFlow.self) private var flow
  @Environment(AppServices.self) private var services

  var body: some View {
    ZStack {
      page(.workouts) { workouts }
      page(.nutrition) { nutrition }
    }
    // Một nền giấy chung cho cả hai trang (nền riêng của trang tắt khi nằm trong Performance): hai
    // trang là một khối, nội dung trượt ngang trên cùng một mặt giấy (Kiệt 03/12: "liền mạch như
    // một khối thống nhất").
    .background { TodayAmbient(accent: nil) }
    .environment(nav)
    // Chạm nhẹ khi đổi trang (một lần, ở đây — hàng nút vẽ ở cả hai trang).
    .sensoryFeedback(.selection, trigger: nav.page)
    .task(id: flow.today.userId) {
      let userId = flow.today.userId
      nav.load(userId: userId)
      nav.weekly?.close()
      nav.weekly = services.makeWeeklyReview(userId: userId, today: Self.today())
    }
    .onNewDay { Task { await nav.weekly?.move(to: Self.today()) } }
    .onChange(of: services.session.session?.userId) { _, id in
      if id != flow.today.userId { nav.weekly?.close() }
    }
  }

  private func page<Content: View>(_ p: PerformancePage, @ViewBuilder _ content: () -> Content) -> some View {
    let shown = nav.page == p
    return content()
      .environment(\.performanceShown, shown)
      .environment(\.performanceSide, nav.order.first == p ? -1 : 1)
      // Đổi trang = một khối trượt: trang vừa rời vẫn vẽ trong lúc nội dung của nó trượt ra
      // (`performanceSlide`), trang mới trượt vào từ phía nút vừa chọn; xong thì trang cũ tắt.
      // Bật / tắt tức thì — chỉ riêng độ mờ của trang, không theo lò xo của hàng nút (mờ cả trang
      // làm đầu trang nhạt); nền chọn của hàng nút vẫn bay.
      .animation(nil) { $0.opacity(shown || nav.leaving == p ? 1 : 0) }
      .allowsHitTesting(shown)
      .accessibilityHidden(!shown)
      .zIndex(shown ? 2 : nav.leaving == p ? 1 : 0)
  }

  private static func today() -> LocalDate { LocalDate(SystemWallClock().nowMillis(), in: .current) }
}

extension EnvironmentValues {
  /// Trang này đang hiện trong tab Performance (trang kia vẫn sống nhưng ẩn). Ngoài Performance: `true`.
  @Entry var performanceShown = true
  /// Phía của trang trong hàng nút: −1 trang bên trái, +1 bên phải; 0 ngoài Performance.
  @Entry var performanceSide: CGFloat = 0
}

extension View {
  /// Nội dung dưới đầu trang của một trang Performance: trượt ngang cả bề rộng khi đổi trang — trang
  /// bên phải vào từ phải, bên trái vào từ trái, như hai nửa của một dải liền. Ngoài Performance và
  /// khi Reduce Motion: không làm gì.
  func performanceSlide() -> some View { modifier(PerformanceSlide()) }

  /// Đầu trang (tiêu đề, hàng nút, nút tròn) của một trang Performance: hiện ngay khi trang được
  /// chọn, mờ dần khi trang rời — đầu trang mới vẽ đè đúng chỗ nên không nhạt, không chồng.
  func performanceHeader() -> some View { modifier(PerformanceHeaderFade(fades: true)) }

  /// Hàng nút ghim của một trang Performance: tắt / bật NGAY khi đổi trang — hai bản (một mỗi trang)
  /// không được mờ chéo, kẻo hai đám kính cùng biến hình chồng lên nhau (soát 03/12: giọt kính mất
  /// chữ, nhoè). Chỉ bản của trang mới chạy hiệu ứng tách / dính.
  func performanceSwitcherVisibility() -> some View { modifier(PerformanceHeaderFade(fades: false)) }

  /// Gốc `NavigationStack` của một trang Performance: nền trong suốt để trang vừa rời còn thấy bên
  /// dưới khi nội dung của nó trượt ra (nền giấy chung ở `PerformanceTab`). Ngoài Performance: giữ nền.
  func performanceStackBackground() -> some View { modifier(PerformanceStackBackground()) }

  /// `ScrollView` của một trang Performance: báo trang đã cuộn qua tiêu đề chưa (`pin` = độ cuộn mà
  /// hàng nút bắt đầu ghim); khi trang được chọn mà trang trước đang ghim, cuộn tới `pin` (nếu chưa
  /// cuộn sâu hơn) để hàng nút đứng yên chỗ cũ; trang trước chưa ghim thì cuộn về đúng độ cuộn của
  /// nó (04/12). Ngoài Performance: không làm gì.
  func performanceScrollSync(pin: CGFloat) -> some View { modifier(PerformanceScrollSync(pin: pin)) }
}

private struct PerformanceScrollSync: ViewModifier {
  let pin: CGFloat
  @Environment(PerformanceNav.self) private var nav: PerformanceNav?
  @Environment(\.performanceShown) private var shown
  @State private var position = ScrollPosition(edge: .top)
  @State private var offset: CGFloat = 0

  func body(content: Content) -> some View {
    if let nav {
      content
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
          offset = y
          let now = pin > 0 && y >= pin - 1
          if shown {
            if nav.collapsed != now { nav.collapsed = now }
            nav.offset = y
          }
        }
        // Trang ẩn cuộn sẵn ngay khi trang đang hiện ghim — lúc được chọn đã đúng chỗ, không chớp
        // tiêu đề ở đỉnh trong vài khung đầu (soát 03/12). Lúc được chọn: kiểm lại lần nữa.
        .onChange(of: nav.collapsed) { _, now in if !shown, now { catchUp() } }
        .onChange(of: shown) { _, now in if now { align(to: nav) } }
    } else {
      content
    }
  }

  /// Lúc trang được chọn: đang ghim thì như `catchUp`; chưa ghim thì cuộn về đúng độ cuộn của trang
  /// vừa rời (thường là đỉnh), kể cả khi trang này đang cuộn sâu hơn từ lần trước.
  private func align(to nav: PerformanceNav) {
    if nav.collapsed { catchUp(); return }
    let target = min(max(nav.offset, 0), max(pin - 1, 0))
    guard abs(offset - target) > 1 else { return }
    var t = Transaction()
    t.disablesAnimations = true
    withTransaction(t) { position.scrollTo(y: target) }
  }

  private func catchUp() {
    guard pin > 0, offset < pin - 1 else { return }
    var t = Transaction()
    t.disablesAnimations = true
    withTransaction(t) { position.scrollTo(y: pin) }
  }
}

private struct PerformanceStackBackground: ViewModifier {
  @Environment(PerformanceNav.self) private var nav: PerformanceNav?

  func body(content: Content) -> some View {
    if nav != nil {
      content.containerBackground(.clear, for: .navigation)
    } else {
      content
    }
  }
}

private struct PerformanceSlide: ViewModifier {
  @Environment(\.performanceShown) private var shown
  @Environment(\.performanceSide) private var side
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let dx: CGFloat = shown || reduceMotion ? 0 : side
    content
      .visualEffect { view, proxy in view.offset(x: dx * (proxy.size.width + DS.Spacing.md * 2)) }
      .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.1), value: shown)
  }
}

private struct PerformanceHeaderFade: ViewModifier {
  let fades: Bool
  @Environment(\.performanceShown) private var shown
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    if fades {
      content
        .opacity(shown ? 1 : 0)
        .animation(shown || reduceMotion ? nil : .easeOut(duration: 0.25), value: shown)
    } else {
      content.animation(nil) { $0.opacity(shown ? 1 : 0) }
    }
  }
}

/// Đầu trang chung của Tập luyện và Dinh dưỡng khi nằm trong Performance: tiêu đề "Performance" và
/// hàng nút. Ngoài Performance (preview, test) chỉ là tiêu đề cũ của trang.
struct PerformanceTitle: View {
  let fallback: LocalizedStringResource
  @Environment(PerformanceNav.self) private var nav: PerformanceNav?

  var body: some View {
    Text(nav == nil ? fallback : "tab.performance")
      .font(.largeTitle.bold())
      .foregroundStyle(DS.Color.foreground.swiftUI)
      // Một dòng, co chữ thay vì ngắt giữa từ ("Performan / ce" ở cỡ AX3 — soát 03/12).
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .accessibilityAddTraits(.isHeader)
  }
}

/// Page switcher of the Performance tab: one glass capsule holding both pages (the selected
/// page sits on a raised highlight that slides between them), a small one-tap swap control in
/// the middle, and the round Weekly Review button on the right.
///
/// Hàng nút (Kiệt 03/12: nút ⇄ ở giữa, chạm một lần là đổi). Soát lại 03/12 theo yêu cầu "gọn,
/// premium": hai nút viên thuốc 56 pt + vòng màu quanh biểu tượng → một viên thuốc kính 48 pt kiểu
/// segmented control của iOS. Sửa cùng lúc: "Dinh dưỡng" bị cắt "Dinh dư…" ở cỡ chữ mặc định, và
/// biểu tượng tràn khỏi vòng 32 pt ở cỡ chữ trợ năng.
struct PerformanceSwitcher: View {
  @Environment(PerformanceNav.self) private var nav: PerformanceNav?
  @Environment(AppServices.self) private var services: AppServices?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Hàng nút vẽ ở CẢ HAI trang (Kiệt 03/12: đổi trang không được nhảy) — hai bản trùng vị trí,
  /// mờ chéo như một. Bản ở trang ẩn: không VoiceOver, không định danh (CI a11y #1064: "Multiple matching elements found").
  @Environment(\.performanceShown) private var shown
  @Namespace private var selection
  /// Hàng nút đang ghim ở đầu màn (đã cuộn qua tiêu đề).
  @State private var pinned = false

  /// Chiều cao hàng; viên thuốc chừa 4 pt mỗi bên cho nền nút đang chọn.
  private let height: CGFloat = 48
  private let inset: CGFloat = 4

  var body: some View {
    if let nav {
      let order = nav.order
      Group {
        if typeSize.isAccessibilitySize {
          // Chữ trợ năng: hai trang xếp dọc trong một khối, ⇄ và Tổng kết tuần nằm dưới.
          VStack(spacing: DS.Spacing.sm) {
            VStack(spacing: 0) {
              segment(order[0], nav)
              segment(order[1], nav)
            }
            .background { highlight(nav) }
            .padding(inset)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .background(glass(RoundedRectangle(cornerRadius: 26, style: .continuous)))
            HStack(spacing: DS.Spacing.sm) {
              swapButton(nav, standalone: true)
              Spacer(minLength: 0)
              weeklyButton(nav, liquid: false)
            }
          }
        } else if #available(iOS 26.0, *) {
          liquidRow(order, nav)
        } else {
          HStack(spacing: DS.Spacing.sm) {
            HStack(spacing: 0) {
              segment(order[0], nav)
              swapButton(nav, standalone: false)
              segment(order[1], nav)
            }
            .background { highlight(nav) }
            .padding(inset)
            .frame(height: height)
            // Nền chọn giãn dài trên đường bay không được tràn sang nút Tổng kết tuần.
            .clipShape(Capsule())
            .background(glass(Capsule()))
            weeklyButton(nav, liquid: false)
          }
        }
      }
      .padding(.top, DS.Spacing.xs)
      // Ghim ở đầu khi cuộn (Kiệt 03/12): khi đã ghim, nền giấy mờ dần sau hàng nút và thanh trạng
      // thái để chữ cuộn bên dưới không lộ qua khe giữa các giọt kính.
      .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < 110 } action: { now in
        withAnimation(DSMotion.animation(DSMotion.scrim, reduceMotion: reduceMotion)) { pinned = now }
      }
      .background {
        if pinned {
          Rectangle()
            .fill(DS.Color.background.swiftUI)
            .mask(LinearGradient(
              stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
              startPoint: .top, endPoint: .bottom))
            .padding(.horizontal, -DS.Spacing.md)
            .padding(.top, -120)
            .padding(.bottom, -18)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        }
      }
      // Gắn thẳng lên hàng nút: `accessibilityHidden` của cả trang có thể không ăn qua
      // `NavigationStack` (CI a11y lần đầu của #1064).
      .accessibilityHidden(!shown)
    }
  }

  // MARK: - Liquid Glass (iOS 26)

  /// Khoảng cách đều giữa mỗi viên trang và khớp ⇄ (Kiệt 03/12: khớp dính lệch vào một bên "kỳ").
  private let gap: CGFloat = 8
  /// Hai mảnh kính gần hơn khoảng này thì hoà làm một — nhỏ hơn `gap` nên ba mảnh luôn đứng riêng.
  private let blend: CGFloat = 4
  /// Khớp ⇄ tròn giữa hai trang.
  private let hinge: CGFloat = 36
  @Namespace private var liquid
  /// Nhịp phồng của cả hàng khi đổi trang: 0 → 1 → 0 (như đảo nhịp trong trình xem 3D).
  @State private var pulse: CGFloat = 0
  /// Số lần bấm ⇄: khớp xoay nửa vòng mỗi lần.
  @State private var turns = 0

  /// Hàng nút bằng Liquid Glass (Kiệt 03/12: "giống Dynamic Island như trong 3D", "dùng liquid glass",
  /// nền chọn "không nên trượt sang", "thiết kế lại nút swap", khớp dính lệch "kỳ"): hai viên kính
  /// trang và khớp ⇄ tròn đứng riêng, cách đều. Trang đang chọn: kính nhuộm màu trang, nảy một nhịp
  /// như đảo nhịp 3D; đổi trang thì màu chảy sang viên kia — không có nền nào trượt ngang. Bấm ⇄:
  /// khớp xoay nửa vòng, chữ hai trang trượt chéo qua nhau, kính đứng yên. KHÔNG đổi nhóm
  /// `glassEffectUnion` / không đổi chỗ viên kính trong cây view: kính tan rồi dựng lại, nhoè, mất chữ.
  @available(iOS 26.0, *)
  private func liquidRow(_ order: [PerformancePage], _ nav: PerformanceNav) -> some View {
    GlassEffectContainer(spacing: blend) {
      HStack(spacing: 0) {
        // Hai CHỖ cố định (trái / phải): đổi thứ tự thì kính đứng yên, chỉ chữ trượt chéo qua khớp —
        // để hai viên đổi chỗ thật thì kính tan rồi dựng lại (soát 03/12).
        liquidSegment(order[0], nav, slot: 0)
        liquidHinge(nav).padding(.horizontal, gap)
        liquidSegment(order[1], nav, slot: 1)
        weeklyButton(nav, liquid: true)
          .padding(.leading, DS.Spacing.md)
      }
      .frame(height: height)
    }
    .scaleEffect(x: 1 + 0.035 * pulse, y: 1 - 0.05 * pulse, anchor: .center)
    .onChange(of: nav.page) { _, _ in
      guard !reduceMotion else { return }
      withAnimation(.spring(response: 0.18, dampingFraction: 0.6)) { pulse = 1 }  // reduce-motion: guard ở trên
      withAnimation(.spring(response: 0.45, dampingFraction: 0.55).delay(0.12)) { pulse = 0 }  // reduce-motion: guard ở trên
    }
  }

  @available(iOS 26.0, *)
  private func liquidHinge(_ nav: PerformanceNav) -> some View {
    Button {
      withAnimation(reduceMotion ? nil : Self.island) {
        turns += 1
        nav.swap()
      }
    } label: {
      Image(systemName: "arrow.left.arrow.right")
        .font(.system(size: 12, weight: .heavy))
        .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.55))
        .rotationEffect(.degrees(Double(turns) * 180))
        .frame(width: hinge, height: hinge)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .glassEffect(.regular.interactive(), in: .circle)
    .glassEffectID("swap", in: liquid)
    .frame(minWidth: 44, minHeight: 44)
    .padding(.horizontal, -4)
    .accessibilityLabel(Text("performance.swap"))
    .accessibilityHint(Text("performance.swap.hint"))
    .accessibilityIdentifier(shown ? "performance.swap" : "")
  }

  @available(iOS 26.0, *)
  private func liquidSegment(_ p: PerformancePage, _ nav: PerformanceNav, slot: Int) -> some View {
    let on = nav.page == p
    let leading = slot == 0
    return Button {
      guard nav.page != p else { return }
      withAnimation(reduceMotion ? nil : Self.island) { nav.select(p) }
    } label: {
      ZStack {
        // Bấm ⇄: chữ mới vào từ phía khớp, chữ cũ đi ra phía ngoài — hai trang như vượt qua nhau.
        segmentLabel(p, on: on)
          .id(p)
          .transition(reduceMotion ? .opacity : .push(from: leading ? .trailing : .leading))
      }
      .padding(.horizontal, 6)
      .frame(maxWidth: .infinity, minHeight: height)
      .clipShape(Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .glassEffect(on ? .regular.tint(p.tint.opacity(0.22)).interactive() : .regular.interactive(), in: .capsule)
    .glassEffectID("slot\(slot)", in: liquid)
    // Viên vừa được chọn nảy một nhịp (co lại rồi bung quá một chút) — như đảo nhịp 3D đổi pha.
    .keyframeAnimator(initialValue: CGFloat(1), trigger: reduceMotion ? false : on) { view, k in
      view.scaleEffect(on ? k : 1)
    } keyframes: { _ in
      SpringKeyframe(0.94, duration: 0.12, spring: .snappy)
      SpringKeyframe(1.05, duration: 0.18, spring: .snappy)
      SpringKeyframe(1, duration: 0.3, spring: .bouncy)
    }
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier(shown ? "performance.page.\(p.rawValue)" : "")
  }

  /// Huy hiệu tròn màu trang + tên trang. Đang chọn: huy hiệu đặc, biểu tượng trắng, chữ đậm.
  private func segmentLabel(_ p: PerformancePage, on: Bool) -> some View {
    HStack(spacing: 7) {
      Self.badge(p, on: on, reduceMotion: reduceMotion)
      Text(p.title)
        .font(.subheadline.weight(on ? .semibold : .medium))
        .foregroundStyle(DS.Color.foreground.swiftUI.opacity(on ? 1 : 0.62))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }
  }

  /// Biểu tượng trang trong vòng 26 pt (vẽ lại 03/12).
  static func badge(_ p: PerformancePage, on: Bool, reduceMotion: Bool) -> some View {
    Image(systemName: p.symbol)
      .font(.system(size: 13, weight: .bold))
      .foregroundStyle(on ? Color.white : p.tint)
      .symbolEffect(.bounce.up.byLayer, options: .speed(1.4), value: reduceMotion ? false : on)
      .frame(width: 26, height: 26)
      .background(Circle().fill(on ? p.tint : p.tint.opacity(0.14)))
      .accessibilityHidden(true)
  }

  /// Lò xo kiểu Dynamic Island: nhanh, nảy rõ một nhịp. Ngoại lệ có chủ đích với token
  /// `DSMotion` (Kiệt 03/12: "chuyển như Dynamic Island", "hiệu ứng vẫn chưa đã").
  static let island: Animation = .spring(duration: 0.55, bounce: 0.38)

  /// Nền nút đang chọn: MỘT viên thuốc duy nhất bay tới khung của nút mới (lò xo `island`), trên
  /// đường bay kéo dài ra rồi co lại, nảy nhẹ — như Dynamic Island đổi hình. Reduce Motion: đổi
  /// chỗ ngay, không giãn.
  private func highlight(_ nav: PerformanceNav) -> some View {
    let tint = nav.page.tint
    return Capsule()
      .fill(.regularMaterial)
      .overlay(Capsule().fill(tint.opacity(0.12)))
      .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 0.75))
      .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
      .keyframeAnimator(initialValue: Morph(), trigger: reduceMotion ? nil : nav.page) { view, m in
        view.scaleEffect(x: m.x, y: m.y)
      } keyframes: { _ in
        KeyframeTrack(\.x) {
          SpringKeyframe(1.4, duration: 0.17, spring: .snappy)
          SpringKeyframe(0.9, duration: 0.17, spring: .snappy)
          SpringKeyframe(1, duration: 0.3, spring: .bouncy)
        }
        KeyframeTrack(\.y) {
          SpringKeyframe(0.74, duration: 0.17, spring: .snappy)
          SpringKeyframe(1.1, duration: 0.17, spring: .snappy)
          SpringKeyframe(1, duration: 0.3, spring: .bouncy)
        }
      }
      .matchedGeometryEffect(id: nav.page, in: selection, isSource: false)
      .accessibilityHidden(true)
  }

  private struct Morph { var x: CGFloat = 1; var y: CGFloat = 1 }

  /// Nền kính chung của khối nút: vật liệu mỏng + viền tóc.
  private func glass<S: InsettableShape>(_ shape: S) -> some View {
    shape.fill(.ultraThinMaterial)
      .overlay(shape.strokeBorder(DS.Color.foreground.swiftUI.opacity(0.08), lineWidth: 0.75))
  }

  private func segment(_ p: PerformancePage, _ nav: PerformanceNav) -> some View {
    let on = nav.page == p
    return Button {
      guard nav.page != p else { return }
      withAnimation(reduceMotion ? nil : Self.island) { nav.select(p) }
    } label: {
      segmentLabel(p, on: on)
      .padding(.horizontal, 10)
      .frame(maxWidth: .infinity, minHeight: height - inset * 2)
      // Khung nguồn cho nền chọn (một nền duy nhất bay giữa hai nút — `highlight`).
      .background { Color.clear.matchedGeometryEffect(id: p, in: selection) }
      .contentShape(Capsule())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier(shown ? "performance.page.\(p.rawValue)" : "")
  }

  /// Nút ⇄: trong viên thuốc là một ký hiệu nhỏ không nền riêng; ở cỡ chữ trợ năng là nút tròn
  /// riêng dưới khối.
  private func swapButton(_ nav: PerformanceNav, standalone: Bool) -> some View {
    Button {
      withAnimation(reduceMotion ? nil : Self.island) { nav.swap() }
    } label: {
      Image(systemName: "arrow.left.arrow.right")
        .font(.system(size: 12, weight: .heavy))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.5))
        .frame(width: standalone ? 44 : 30, height: standalone ? 44 : height - inset * 2)
        .background {
          if standalone { glass(Circle()) }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityLabel(Text("performance.swap"))
    .accessibilityHint(Text("performance.swap.hint"))
    .accessibilityIdentifier(shown ? "performance.swap" : "")
  }

  /// Tổng kết tuần cần function AI (như lối cũ ở Tiến bộ): chưa có thì không hiện nút.
  @ViewBuilder private func weeklyButton(_ nav: PerformanceNav, liquid isLiquid: Bool) -> some View {
    if let weekly = nav.weekly, let services, services.isAIDeployed(.weeklyReview) {
      let link = NavigationLink {
        WeeklyReviewView(book: weekly, lang: services.preferences.lang)
      } label: {
        // Vẽ lại 03/12: lịch có dấu tích (tổng kết tuần); màu đen như các nút tròn khác (Kiệt 03/12).
        Image(systemName: "calendar.badge.checkmark")
          .font(.system(size: 18, weight: .semibold))
          .symbolRenderingMode(.monochrome)
          .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(width: height, height: height)
          .background { if !isLiquid { glass(Circle()) } }
          .contentShape(Circle())
      }
      Group {
        if isLiquid, #available(iOS 26.0, *) {
          link.buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("weekly", in: liquid)
        } else {
          link.buttonStyle(TodayPressStyle())
        }
      }
      .accessibilityLabel(Text("assistant.tool.week"))
      .accessibilityIdentifier(shown ? "performance.weekly" : "")
    }
  }
}

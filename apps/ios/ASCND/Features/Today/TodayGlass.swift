import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

// Chất liệu và chuyển động của tab Hôm nay (#527).
//
// Nền là giấy ấm `WarmPaper` như mọi màn (một quầng cam nhạt cố định, 13/10).
// Kính là của hệ thống (`glassEffect` iOS 26, material ở máy cũ), không tự vẽ.
//
// Trợ năng: Reduce Transparency → thẻ nền đặc.

/// Nền trang của Hôm nay / Dinh dưỡng: GIẤY ẤM `WarmPaper`, giống hệt mọi màn
/// khác (`ascndPage`). Trước đây có một quầng màu đổi theo việc kế tiếp (tím / cam
/// / xanh…) và Dinh dưỡng luôn cam — chủ dự án báo "tone giấy chỗ có chỗ
/// không, lúc hiện lúc không" (13/10, B). Màu tín hiệu chỉ còn ở ống, vòng và
/// nút — nơi nó mang nghĩa. `accent` giữ lại cho nơi gọi, không còn vẽ.
struct TodayAmbient: View {
  let accent: MascotRules.Quest?

  var body: some View { WarmPaper() }
}

/// Việc kế tiếp, từ `TodayExtras` lên `TodayView` (vầng sáng nằm sau cả
/// ScrollView, đứng yên khi cuộn).
struct TodayAccentPreference: PreferenceKey {
  static let defaultValue: MascotRules.Quest? = nil
  static func reduce(value: inout MascotRules.Quest?, nextValue: () -> MascotRules.Quest?) {
    value = value ?? nextValue()
  }
}

extension View {
  /// Thẻ của Today = mặt thẻ chung `dsCard` của Design System (15/10).
  func todayCard(radius: CGFloat = DS.Radius.xl) -> some View {
    dsCard(radius: radius)
  }

  /// Vào trang lần đầu: mờ + nhoè + nhích lên, so le theo `order` (tổng ≤ 200 ms).
  /// Reduce Motion: đổi ngay tức thì (cổng token `DSMotion.animation`).
  func todayEntrance(_ order: Int) -> some View {
    modifier(TodayEntrance(order: order))
  }

  /// Lớp che vùng thanh trạng thái cho trang ẩn thanh điều hướng (Hôm nay, Dinh
  /// dưỡng): không có nó, nội dung cuộn chạy thẳng dưới giờ và Dynamic Island
  /// (chữ đè chữ). Nhoè thuần (không tô màu) tắt dần xuống dưới; Reduce
  /// Transparency → nền đặc.
  func statusBarScrim() -> some View {
    modifier(StatusBarScrim())
  }
}

struct StatusBarScrim: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Chiều cao vùng thanh trạng thái, đọc từ nội dung (một `GeometryReader` đã
  /// bỏ qua vùng an toàn thì đọc ra 0).
  @State private var top: CGFloat = 0
  /// Nội dung đã cuộn lên dưới thanh trạng thái. Ở đầu trang — và khi đang KÉO
  /// XUỐNG để làm mới — dải nhoè tắt: không có gì bên dưới để nhoè, và nó
  /// phủ đúng chỗ hệ thống vẽ vòng xoay làm mới (chủ dự án: "khựng" khi thả).
  @State private var scrolled = false

  func body(content: Content) -> some View {
    content
      .onScrollGeometryChange(for: Bool.self) { g in
        g.contentOffset.y + g.contentInsets.top > 6
      } action: { _, now in
        withAnimation(DSMotion.animation(DSMotion.scrim, reduceMotion: reduceMotion)) { scrolled = now }
      }
      .background {
        GeometryReader { g in
          Color.clear
            .onAppear { top = g.safeAreaInsets.top }
            .onChange(of: g.safeAreaInsets.top) { _, t in top = t }
        }
      }
      .overlay(alignment: .top) {
        // Kiểu mép cuộn của Apple Music (Kiệt 29/11): nhoè TĂNG DẦN về phía trên + nội dung chìm
        // dần vào nền (nay mờ nhẹ, Kiệt 20/12 — xem `StatusScrimFill`). Không dùng `CAFilter`
        // riêng của Apple. (Hiệu ứng `scrollEdgeEffectStyle(.soft)` của iOS 26 không
        // vẽ khi trang ẩn thanh điều hướng — đã thử cả `safeAreaBar` rỗng trên simulator 29/11.)
        StatusScrimFill()
        // Vừa phải (Kiệt 29/11: "bạn làm sâu quá"): chỉ phủ đúng vùng thanh trạng thái.
        .frame(height: top)
        .opacity(scrolled ? 1 : 0)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
  }
}

/// Fill of the status-bar scrim: a light progressive blur plus, in dark mode, a faint fade into
/// the page background. Shared by `statusBarScrim()` and the pinned Performance switcher so every
/// page has the same top overlay. Reduce Transparency → solid background.
///
/// Lớp phủ thanh trạng thái dùng chung (Kiệt 20/12: lớp phủ trên trang Performance phải cùng cỡ
/// với các trang khác).
struct StatusScrimFill: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    Group {
      if reduceTransparency {
        Rectangle().fill(DS.Color.background.swiftUI)
      } else {
        ZStack {
          // Mờ nhẹ (Kiệt 20/12: "thay vì làm một lớp mờ đặc thì làm 1 lớp mờ nhẹ"): một lớp
          // nhoè mỏng tắt dần, thay cho ba lớp chồng nhau.
          PureBlur(scheme: scheme)
            .mask(StatusBarScrim.fade(solidUntil: 0.25, clearAt: 1))
          // Tối: nội dung chìm dần vào nền gần đen ở mép, như Apple Music. Sáng: nhoè thuần, không
          // tô (chủ dự án 13/10: kính / material mang một lớp trắng).
          if scheme == .dark {
            LinearGradient(
              stops: [
                .init(color: DS.Color.background.swiftUI.opacity(0.35), location: 0),
                .init(color: DS.Color.background.swiftUI.opacity(0.12), location: 0.55),
                .init(color: .clear, location: 1),
              ], startPoint: .top, endPoint: .bottom)
          }
        }
      }
    }
  }
}

/// Nhoè của hệ thống KHÔNG có lớp tô: `UIVisualEffectView` giữ lớp nhoè nền
/// (backdrop) và ẩn các lớp tô màu / độ sáng mà mọi kiểu material mang theo.
/// Không gọi API riêng — chỉ ẩn các view con công khai trong cây của nó.
/// Nhoè theo ĐÚNG chế độ màu của app, không theo của UIKit: app chọn sáng / tối riêng
/// (Cài đặt → Giao diện), nên trait của view UIKit có thể vẫn là sáng khi màn đang tối — và
/// bộ lọc của vật liệu sáng làm sáng nền, thành một dải trắng đục trên màn tối (Kiệt 29/11:
/// "màn tối đang lấy phần blur của màn trắng").
extension StatusBarScrim {
  /// Mặt nạ: đặc tới `solidUntil`, tắt dần tới `clearAt` (tỉ lệ chiều cao).
  static func fade(solidUntil: CGFloat, clearAt: CGFloat) -> LinearGradient {
    LinearGradient(
      stops: [.init(color: .black, location: 0), .init(color: .black, location: solidUntil), .init(color: .clear, location: clearAt)],
      startPoint: .top, endPoint: .bottom)
  }
}

private struct PureBlur: UIViewRepresentable {
  let scheme: ColorScheme
  func makeUIView(context: Context) -> UntintedBlurView { UntintedBlurView(dark: scheme == .dark) }
  func updateUIView(_ view: UntintedBlurView, context: Context) { view.setDark(scheme == .dark) }
}

private final class UntintedBlurView: UIVisualEffectView {
  init(dark: Bool) {
    super.init(effect: UIBlurEffect(style: dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight))
    overrideUserInterfaceStyle = dark ? .dark : .light
    isUserInteractionEnabled = false
    // Đổi sáng / tối / tương phản: UIKit dựng lại lớp tô, ẩn lại (thay `traitCollectionDidChange`,
    // khai tử từ iOS 17).
    registerForTraitChanges(UITraitCollection.systemTraitsAffectingColorAppearance) { (view: UntintedBlurView, _) in
      view.stripTint()
    }
  }

  required init?(coder: NSCoder) { nil }

  /// Đổi sáng / tối: đổi hẳn vật liệu (bản sáng làm sáng nền, bản tối làm tối nền).
  func setDark(_ dark: Bool) {
    let style: UIUserInterfaceStyle = dark ? .dark : .light
    guard overrideUserInterfaceStyle != style else { return }
    overrideUserInterfaceStyle = style
    effect = UIBlurEffect(style: dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight)
    stripTint()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    stripTint()
  }

  /// Lớp tô là các `_UIVisualEffectSubview`; lớp nhoè là `_UIVisualEffectBackdropView`.
  private func stripTint() {
    for v in subviews where String(describing: type(of: v)).contains("VisualEffectSubview") {
      v.isHidden = true
    }
  }
}

private struct TodayEntrance: ViewModifier {
  let order: Int
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var shown = false

  func body(content: Content) -> some View {
    content
      .opacity(shown ? 1 : 0)
      .blur(radius: shown || reduceMotion ? 0 : 6)
      .offset(y: shown || reduceMotion ? 0 : 14)
      .onAppear {
        guard !shown else { return }
        // UI test (Maestro, #801): không trượt vào — chạm lúc thẻ còn trượt 14 điểm từng
        // trúng nút khác và làm flow đỏ ngẫu nhiên.
        if AppServices.uiTest {
          shown = true
          return
        }
        // reduce-motion: đổi ngay tức thì — offset và blur ở trên đã tắt,
        // cổng token trả `nil` nên opacity cũng không mờ dần.
        withAnimation(DSMotion.animation(DSMotion.entrance.delay(Double(min(order, 4)) * 0.05), reduceMotion: reduceMotion)) { shown = true }
      }
  }
}

/// Nhấn: thu nhẹ và sáng lại bằng lò xo — phản hồi ngay dưới ngón tay, không
/// đợi màn kế. Reduce Motion: chỉ đổi độ mờ.
/// Chạy trên `DSPressEffect` với đúng tham số cũ (scale 0.97 mặc định,
/// opacity 0.85, lò xo token `press`) — hành vi không đổi; `scale` giữ lại
/// vì 10 chỗ dùng ở Dinh dưỡng truyền 0.94 / 0.98 / 0.99.
struct TodayPressStyle: ButtonStyle {
  var scale: CGFloat = 0.97

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      // Cả khung nhãn nhận chạm, không riêng nét chữ: nhãn 44 pt trong suốt trước đây chỉ ăn khi trúng chữ (22/12).
      .contentShape(Rectangle())
      .modifier(DSPressEffect(isPressed: configuration.isPressed, scale: scale))
  }
}

/// Nút chỉ có chữ, vùng chạm ít nhất 44 × 44 pt. Dùng thay `.frame(minHeight: 44)` đặt NGOÀI `Button`: khung ấy chỉ
/// chừa chỗ, không nới vùng chạm. Màu chữ do nơi gọi đặt (`.foregroundStyle`).
struct TapTargetStyle: ButtonStyle {
  /// Rộng hết chỗ có.
  var wide = false
  /// Chữ ngắn hơn 44 pt đứng ở mép nào của vùng chạm (nút sát lề phải: `.trailing`).
  var alignment = Alignment.center
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .frame(minWidth: 44, maxWidth: wide ? .infinity : nil, minHeight: 44, alignment: alignment)
      .contentShape(Rectangle())
      .opacity(isEnabled ? 1 : 0.4)
      .modifier(DSPressEffect(isPressed: configuration.isPressed, scale: 0.97))
  }
}

/// `matchedTransitionSource` khi có không gian zoom.
struct ZoomSource: ViewModifier {
  let id: String
  let space: Namespace.ID?
  func body(content: Content) -> some View {
    if let space { content.matchedTransitionSource(id: id, in: space) } else { content }
  }
}

extension View {
  /// Màn đích của chuyển cảnh zoom (iOS 18): phóng ra từ đúng chỗ vừa chạm.
  /// Reduce Motion: hệ thống tự đổi zoom thành mờ dần.
  func todayZoom(_ id: String, in space: Namespace.ID) -> some View {
    navigationTransition(.zoom(sourceID: id, in: space))
  }

  /// Zoom only when the screen was opened from its source element; other entry points keep the
  /// default transition (a zoom with no visible source would grow from the screen centre).
  ///
  /// Chỉ zoom khi màn được mở từ đúng nguồn; lối vào khác giữ chuyển cảnh thường.
  @ViewBuilder func todayZoom(ifFrom id: String?, in space: Namespace.ID) -> some View {
    if let id { navigationTransition(.zoom(sourceID: id, in: space)) } else { self }
  }
}

extension View {
  /// For a sheet that opens with a zoom: a sideways swipe no longer closes it, a pull down still does.
  ///
  /// Thẻ (sheet) mở bằng zoom: iOS cho kéo ngang cũng đóng thẻ, nên vuốt hụt cây thước của "Cân hôm nay" là mất số
  /// đang chọn (Kiệt 28/12). Cú kéo ngang bị giữ lại; kéo xuống vẫn đóng, thẻ vẫn phóng ra từ ô vừa chạm.
  func sheetZoom(ifFrom id: String?, in space: Namespace.ID) -> some View {
    gesture(SidewaysHold()).todayZoom(ifFrom: id, in: space)
  }
}

private struct SidewaysHold: UIGestureRecognizerRepresentable {
  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
    let pan = UIPanGestureRecognizer()
    pan.cancelsTouchesInView = false
    pan.delegate = context.coordinator
    return pan
  }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
      guard let pan = g as? UIPanGestureRecognizer else { return false }
      let v = pan.velocity(in: pan.view)
      return abs(v.x) > abs(v.y)
    }

    /// Cú kéo đóng thẻ của hệ thống: nằm ở lớp bọc ngoài nội dung. Thước, dải cuộn và nút bên trong không đụng tới.
    private func closesSheet(_ other: UIGestureRecognizer, _ g: UIGestureRecognizer) -> Bool {
      guard other is UIPanGestureRecognizer, let inside = g.view, let v = other.view, !(v is UIScrollView) else { return false }
      return inside.isDescendant(of: v)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
      !closesSheet(other, g)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
      closesSheet(other, g)
    }
  }
}

/// Khoá cử chỉ "vuốt về" khi Hôm nay đang là trang gốc (#527, 20/10).
///
/// iOS 26: sau một lần mở rồi đóng màn zoom (`todayZoom`), cử chỉ vuốt-về toàn
/// màn hình của `UINavigationController` vẫn nhận cú kéo sang phải ở trang GỐC —
/// cả Hôm nay thu nhỏ, trượt theo ngón tay rồi bật về, dù không có gì để quay
/// lại (chủ dự án quay được). Ngăn xếp lúc ấy chỉ có 1 màn, nên ở gốc ta tắt hai
/// cử chỉ vuốt-về; rời gốc (đã đẩy màn mới) thì bật lại. Không tắt giữa một lần
/// vuốt-về đang chạy: chờ chuyển cảnh xong mới tắt, kẻo huỷ chính cú vuốt ấy.
///
/// Đặt ở mọi trang giấu thanh hệ thống mà có mở trang con (cả trang không phải gốc): iOS 27 làm mất thanh của trang con khi
/// vuốt về nửa chừng rồi thả, xem `restoreChildBar`.
struct RootSwipeGuard: UIViewRepresentable {
  func makeUIView(context: Context) -> GuardView { GuardView() }
  func updateUIView(_ view: GuardView, context: Context) {}

  final class GuardView: UIView {
    private weak var nav: UINavigationController?
    /// Trang chứa view này, để biết trên nó còn trang con không.
    private weak var page: UIViewController?
    /// Trang con vừa mở có thanh hệ thống hay không, đọc lúc nó đã phủ kín trang này.
    private var childShowsBar = false

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil {
        // Chỉ khi trang con thật sự nằm trên: vuốt về bị huỷ cũng đi qua đây, lúc ngăn xếp còn đang tính trang này là trên cùng.
        if let nav, hasChild { childShowsBar = !nav.isNavigationBarHidden }
        setPopEnabled(true)
        return
      }
      guard let nav = findNav() else { return }
      self.nav = nav
      if let coordinator = nav.transitionCoordinator {
        coordinator.animate(alongsideTransition: nil) { [weak self] c in
          if c.isCancelled { self?.restoreChildBar() }
          self?.lockIfRoot()
        }
      } else {
        lockIfRoot()
      }
    }

    /// iOS 27 leaves a pushed page without its navigation bar when a swipe back is started and let go: the page below, which
    /// hides the bar, already asked for that, and nothing asks for the bar again. This does.
    ///
    /// Kiệt quay được 23/12 trên iOS 27.3: vuốt về nửa chừng rồi thả thì nút Quay lại biến mất, kẹt trong trang. iOS 26 tự trả
    /// thanh lại. Tắt rồi bật vì `isNavigationBarHidden` có thể vẫn ghi là đang hiện.
    private func restoreChildBar() {
      guard childShowsBar, let nav, hasChild else { return }
      nav.setNavigationBarHidden(true, animated: false)
      nav.setNavigationBarHidden(false, animated: false)
    }

    private var hasChild: Bool { page != nil && nav?.topViewController !== page }

    private func lockIfRoot() {
      guard window != nil, let nav, nav.viewControllers.count <= 1 else { return }
      setPopEnabled(false)
    }

    private func setPopEnabled(_ on: Bool) {
      nav?.interactivePopGestureRecognizer?.isEnabled = on
      if #available(iOS 26, *) { nav?.interactiveContentPopGestureRecognizer?.isEnabled = on }
    }

    private func findNav() -> UINavigationController? {
      var r: UIResponder? = self
      while let next = r?.next {
        if let vc = next as? UIViewController {
          let nav = vc.navigationController ?? (vc as? UINavigationController)
          var top = vc
          while let parent = top.parent, parent !== nav { top = parent }
          page = top
          return nav
        }
        r = next
      }
      return nil
    }
  }
}

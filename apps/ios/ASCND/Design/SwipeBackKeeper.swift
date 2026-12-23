import SwiftUI
import UIKit

extension View {
  /// Keeps the swipe-back gesture on a pushed page that hides the system navigation bar. UIKit turns the gesture off
  /// together with the bar; this answers for it while the page is on screen and hands it back afterwards.
  ///
  /// Trang ẩn thanh hệ thống (phòng thay đồ của Koa) vẫn vuốt mép về được.
  func keepsSwipeBack() -> some View { background(SwipeBackKeeper().accessibilityHidden(true)) }
}

private struct SwipeBackKeeper: UIViewRepresentable {
  func makeUIView(context: Context) -> KeeperView { KeeperView() }
  func updateUIView(_ view: KeeperView, context: Context) {}

  final class KeeperView: UIView, UIGestureRecognizerDelegate {
    private weak var nav: UINavigationController?
    private weak var edge: UIGestureRecognizer?
    private weak var systemDelegate: UIGestureRecognizerDelegate?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil { handBack() } else { take() }
    }

    private func take() {
      guard edge == nil, let nav = findNav(), let pop = nav.interactivePopGestureRecognizer else { return }
      self.nav = nav
      edge = pop
      systemDelegate = pop.delegate
      pop.delegate = self
      pop.isEnabled = true
    }

    private func handBack() {
      if let edge, edge.delegate === self { edge.delegate = systemDelegate }
      edge = nil
    }

    // Chỉ khi có trang để về và không đang chuyển trang: vuốt ở trang gốc hay giữa chừng làm ngăn xếp treo.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
      guard gesture === edge else { return super.gestureRecognizerShouldBegin(gesture) }
      return (nav?.viewControllers.count ?? 0) > 1 && nav?.transitionCoordinator == nil
    }

    private func findNav() -> UINavigationController? {
      var responder: UIResponder? = self
      while let next = responder?.next {
        if let controller = next as? UIViewController { return controller.navigationController ?? (controller as? UINavigationController) }
        responder = next
      }
      return nil
    }
  }
}

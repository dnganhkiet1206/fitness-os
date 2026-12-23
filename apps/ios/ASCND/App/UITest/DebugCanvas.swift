#if DEBUG
  import SwiftUI
  import UIKit

  /// Runs the whole app, sheets and alerts included, at the exact point size of a device this Mac has no
  /// simulator for, scaled down to fit the simulator's screen. Debug builds only.
  ///
  /// Chạy cả app ở đúng cỡ của một máy chưa có máy ảo (Kiệt 22/12: "làm luôn cho ipad và iphone duo"; máy ảo iPhone Duo
  /// cần Xcode 27.1). Cửa sổ được đặt đúng cỡ rồi thu nhỏ cho vừa màn, nên sheet, hộp hỏi, tấm phủ đều theo cỡ ấy.
  /// Chỉ thử được bố cục: không thử được camera, bản lề, hay cách iPad tự đặt thanh tab.
  ///
  /// `-uiTestCanvas 466x678` (Duo gập), `669x951` (Duo mở, dọc), `951x669` (Duo mở, ngang). Nhiều cỡ cách nhau bằng dấu
  /// phẩy thì đổi lần lượt mỗi `-uiTestCanvasEvery` giây (0 = chỉ đổi khi được gọi), hay đổi ngay bằng
  /// `xcrun simctl spawn <máy> notifyutil -p com.ascnd.canvas.next`: thử gập, mở, xoay lúc đang dùng dở.
  @MainActor enum DebugCanvas {
    private static let sizes: [CGSize] = {
      let args = ProcessInfo.processInfo.arguments
      guard let i = args.firstIndex(of: "-uiTestCanvas"), args.indices.contains(i + 1) else { return [] }
      return args[i + 1].split(separator: ",").compactMap { part in
        let sides = part.split(separator: "x").compactMap { Double($0) }
        guard sides.count == 2, sides.allSatisfy({ $0 >= 200 && $0 <= 2000 }) else { return nil }
        return CGSize(width: sides[0], height: sides[1])
      }
    }()
    private static let every: Double = {
      let args = ProcessInfo.processInfo.arguments
      guard let i = args.firstIndex(of: "-uiTestCanvasEvery"), args.indices.contains(i + 1) else { return 6 }
      return Double(args[i + 1]) ?? 6
    }()
    private static var turn = 0
    private static var watching = false

    static func apply() {
      guard !sizes.isEmpty else { return }
      resize()
      guard sizes.count > 1, !watching else { return }
      watching = true
      CFNotificationCenterAddObserver(
        CFNotificationCenterGetDarwinNotifyCenter(), nil,
        { _, _, _, _, _ in DispatchQueue.main.async { DebugCanvas.next() } },
        "com.ascnd.canvas.next" as CFString, nil, .deliverImmediately)
      guard every > 0 else { return }
      Timer.scheduledTimer(withTimeInterval: every, repeats: true) { _ in
        MainActor.assumeIsolated { next() }
      }
    }

    private static func next() {
      turn += 1
      resize()
    }

    private static func resize() {
      let size = sizes[turn % sizes.count]
      for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        let screen = scene.screen.bounds.size
        let scale = min(screen.width / size.width, screen.height / size.height)
        for window in scene.windows {
          window.transform = .identity
          window.bounds = CGRect(origin: .zero, size: size)
          window.center = CGPoint(x: screen.width / 2, y: screen.height / 2)
          window.transform = CGAffineTransform(scaleX: scale, y: scale)
          // Màn trong của Duo là regular / regular, màn ngoài là compact (Apple, Tech Talk 111461).
          window.traitOverrides.horizontalSizeClass = size.width >= 600 ? .regular : .compact
          window.traitOverrides.verticalSizeClass = size.height >= 480 ? .regular : .compact
        }
      }
    }
  }
#endif

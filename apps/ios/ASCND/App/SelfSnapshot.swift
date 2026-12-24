#if DEBUG
  import UIKit

  /// Debug only: `-uiSelfSnap 4,8,12` saves what the app itself is drawing at those seconds, plus the state of every
  /// navigation bar, to `Documents/self-snap`. It is how a bug that only shows on a real iPhone is looked at from a Mac.
  ///
  /// Chỉ bản Debug: app tự lưu hình màn đang vẽ và trạng thái thanh trên cùng, để soát lỗi chỉ có trên iPhone thật.
  @MainActor enum SelfSnapshot {
    static func runIfAsked() async {
      let args = ProcessInfo.processInfo.arguments
      guard let i = args.firstIndex(of: "-uiSelfSnap"), i + 1 < args.count else { return }
      let folder = URL.documentsDirectory.appending(path: "self-snap")
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var past = 0.0
      for second in args[i + 1].split(separator: ",").compactMap({ Double($0) }) {
        try? await Task.sleep(for: .seconds(max(0, second - past)))
        past = second
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { continue }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
          window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        try? image.jpegData(compressionQuality: 0.7)?.write(to: folder.appending(path: "\(Int(second)).jpg"))
        try? bars(window.rootViewController, depth: 0).write(to: folder.appending(path: "\(Int(second)).txt"), atomically: true, encoding: .utf8)
      }
    }

    private static func bars(_ controller: UIViewController?, depth: Int) -> String {
      guard let controller else { return "" }
      var out = ""
      if let nav = controller as? UINavigationController {
        out += String(repeating: " ", count: depth) + "nav pages=\(nav.viewControllers.count) hidden=\(nav.isNavigationBarHidden) "
          + "alpha=\(nav.navigationBar.alpha) frame=\(nav.navigationBar.frame) items=\(nav.topViewController?.navigationItem.trailingItemGroups.count ?? -1)\n"
      }
      for child in controller.children { out += bars(child, depth: depth + 1) }
      if let up = controller.presentedViewController, up.presentingViewController === controller { out += "presented\n" + bars(up, depth: depth + 1) }
      return out
    }
  }
#endif

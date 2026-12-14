import ASCNDCore
import ASCNDDesignSystem
import SwiftUI
import UIKit

/// Góp ý trong app (Kiệt duyệt 13/12/2026, mock `docs/design/mocks/feedback-system.html`, Lát 1).
///
/// Lắc máy → form một ô mở ngay, bàn phím bật sẵn → gõ → Send. Ảnh màn hình (chụp TRƯỚC khi form
/// hiện), tên màn và thông tin máy tự gắn; bỏ ảnh được bằng ✕. Gửi xong: popup nhỏ 2 giây, không có
/// màn "Đã gửi". Mất mạng: vào hàng đợi, tự gửi sau (không kèm ảnh).
///
/// Form mở bằng UIKit trên view controller trên cùng, không qua `.sheet` của SwiftUI: lắc máy khi
/// một sheet khác đang mở (Cài đặt, Hồ sơ) thì `.sheet` ở gốc không hiện được. Popup nằm ở một cửa sổ
/// riêng, không nhận chạm, để thấy được cả khi sheet đang mở.
@MainActor @Observable
final class FeedbackCenter {
  /// Công tắc "Lắc máy để gửi góp ý" ở Cài đặt. Lưu dạng "đã tắt" để mặc định là bật.
  nonisolated static let shakeOffKey = "feedback.shake.off"

  /// Màn đang mở (tab / trang), gắn vào góp ý. Tên kỹ thuật, không dịch.
  var screen: String?

  @ObservationIgnored private weak var form: UIViewController?
  @ObservationIgnored private var toastWindow: UIWindow?
  @ObservationIgnored private var toastTask: Task<Void, Never>?

  var shakeEnabled: Bool { !UserDefaults.standard.bool(forKey: Self.shakeOffKey) }

  /// Mở form. `screenshot`: chụp màn đang hiện (lắc máy); hàng ở Cài đặt thì không. `metric`: "Số này
  /// sai?" trên thẻ chỉ số (Lát 2) — form mở với loại "Số sai" và gắn sẵn chỉ số + số đang hiện.
  func open(services: AppServices, screen override: String? = nil, screenshot: Bool, metric: Feedback.Metric? = nil) {
    guard let userId = services.session.session?.userId else { return }
    // Form đang mở (lắc lần nữa khi đang gõ): không mở form thứ hai.
    if let form, form.presentingViewController != nil { return }
    guard let top = ConfirmAlert.topMost() else { return }
    let shot = screenshot ? Self.captureScreen() : nil
    let sender = services.makeFeedbackSender(userId: userId)
    let screen = override ?? self.screen
    let lang = services.preferences.lang.rawValue
    let device = Self.device(lang: lang)
    let sync = services.sync
    let sheet = FeedbackSheet(
      screenshot: shot, device: device, metric: metric,
      send: { kind, text, image in
        await sender.send(
          kind: kind, message: text, screen: screen, metric: kind == .metric ? metric : nil, screenshot: image,
          online: sync.online, device: device)
      },
      close: { [weak self] sent in self?.close(sent: sent, lang: lang) }
    )
    .environment(\.locale, Locale(identifier: lang))
    .tint(DS.Color.foreground.swiftUI)
    let host = UIHostingController(rootView: sheet)
    host.modalPresentationStyle = .pageSheet
    if let sheetController = host.sheetPresentationController {
      sheetController.detents = [.medium(), .large()]
      sheetController.prefersGrabberVisible = true
    }
    form = host
    top.present(host, animated: true)
  }

  private func close(sent: Bool, lang: String) {
    form?.dismiss(animated: true)
    form = nil
    if sent { showSentToast(lang: lang) }
  }

  // MARK: - Popup "đã gửi"

  private func showSentToast(lang: String) {
    let text = String(localized: "feedback.sent")
    UIAccessibility.post(notification: .announcement, argument: text)
    guard
      let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        .first(where: { $0.activationState == .foregroundActive })
    else { return }
    toastTask?.cancel()
    let w = toastWindow ?? UIWindow(windowScene: scene)
    // Trên app và mọi sheet, dưới màn khoá Face ID (`.alert + 1`).
    w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 10)
    w.backgroundColor = .clear
    w.isUserInteractionEnabled = false
    let host = UIHostingController(
      rootView: FeedbackSentToast(text: text).environment(\.locale, Locale(identifier: lang)))
    host.view.backgroundColor = .clear
    w.rootViewController = host
    w.isHidden = false
    toastWindow = w
    toastTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled else { return }
      self?.toastWindow?.isHidden = true
      self?.toastWindow = nil
    }
  }

  // MARK: - Ảnh và thông tin máy

  /// Ảnh cửa sổ đang hiện, nén JPEG. Ảnh quá trần của bucket thì `FeedbackSender` bỏ ảnh.
  static func captureScreen() -> Data? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard let window = scenes.flatMap(\.windows).first(where: { $0.isKeyWindow }) else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = min(2, window.traitCollection.displayScale)
    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
      _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
    }
    return image.jpegData(compressionQuality: 0.6)
  }

  /// Phiên bản app, iOS, mã máy (vd. `iPhone17,1`), ngôn ngữ. Không có gì định danh người dùng.
  static func device(lang: String) -> Feedback.Device {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    var sys = utsname()
    uname(&sys)
    let model = withUnsafeBytes(of: &sys.machine) { raw in
      String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
    }
    return Feedback.Device(
      appVersion: "\(version) (\(build))",
      os: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
      model: model, locale: lang)
  }
}

extension Notification.Name {
  /// Máy vừa bị lắc (`UIWindow.motionEnded`).
  static let ascndDeviceShake = Notification.Name("ascnd.deviceShake")
}

extension UIWindow {
  /// Lắc máy → báo cho `FeedbackCenter`. UIKit gửi sự kiện lắc tới cửa sổ khi không responder nào
  /// trong cây giữ nó.
  open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
    super.motionEnded(motion, with: event)
    if motion == .motionShake {
      NotificationCenter.default.post(name: .ascndDeviceShake, object: nil)
    }
  }
}

/// Popup nhỏ sau khi gửi.
private struct FeedbackSentToast: View {
  let text: String

  var body: some View {
    VStack {
      Spacer()
      Label(text, systemImage: "checkmark.circle.fill")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .padding(.bottom, 110)
    }
    .frame(maxWidth: .infinity)
    .accessibilityHidden(true)
  }
}

/// Form một ô (mock ①).
struct FeedbackSheet: View {
  @State var screenshot: Data?
  let device: Feedback.Device
  /// Chỉ số người dùng báo sai ("Số này sai?"); chỉ gửi khi loại vẫn là "Số sai".
  let metric: Feedback.Metric?
  let send: @MainActor (Feedback.Kind, String, Data?) async -> FeedbackSender.Outcome
  let close: @MainActor (Bool) -> Void

  @State private var text = ""
  @State private var kind: Feedback.Kind
  @State private var sending = false
  @State private var failed = false
  @FocusState private var focused: Bool

  init(
    screenshot: Data?, device: Feedback.Device, metric: Feedback.Metric? = nil,
    send: @escaping @MainActor (Feedback.Kind, String, Data?) async -> FeedbackSender.Outcome,
    close: @escaping @MainActor (Bool) -> Void
  ) {
    _screenshot = State(initialValue: screenshot)
    self.device = device
    self.metric = metric
    self.send = send
    self.close = close
    _kind = State(initialValue: metric == nil ? .problem : .metric)
  }

  static func label(_ kind: Feedback.Kind) -> String {
    switch kind {
    case .problem: String(localized: "feedback.kind.problem")
    case .idea: String(localized: "feedback.kind.idea")
    case .metric: String(localized: "feedback.kind.metric")
    }
  }

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 12) {
        if let metric, kind == .metric {
          Label {
            Text(verbatim: "\(metric.name) · \(metric.shown)")
          } icon: {
            Image(systemName: "flag")
          }
          .font(.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.metricOrange.swiftUI)
          .accessibilityIdentifier("feedback.metric")
        }
        TextEditor(text: $text)
          .focused($focused)
          .frame(minHeight: 120)
          .scrollContentBackground(.hidden)
          .overlay(alignment: .topLeading) {
            if text.isEmpty {
              Text(String(localized: "feedback.placeholder"))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .padding(.top, 8)
                .padding(.leading, 5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
          }
          .accessibilityLabel(Text(String(localized: "feedback.title")))
        HStack(alignment: .center, spacing: 8) {
          if screenshot != nil {
            Button {
              screenshot = nil
            } label: {
              Label(String(localized: "feedback.screenshot"), systemImage: "xmark.circle.fill")
                .font(.footnote.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .accessibilityHint(Text(String(localized: "feedback.screenshot.remove")))
          }
          Spacer()
          kindMenu
        }
        Text(verbatim: "\(device.appVersion) · \(device.os) · \(device.model)")
          .font(.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        if failed {
          Text(String(localized: "feedback.failed"))
            .font(.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
        }
        Spacer(minLength: 0)
      }
      .padding(16)
      .navigationTitle(Text(String(localized: "feedback.title")))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) { close(false) }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(String(localized: "feedback.send")) { submit() }
            .disabled(!Feedback.canSend(text) || sending)
            .accessibilityIdentifier("feedback.send")
        }
      }
    }
    .onAppear { focused = true }
  }

  private var kindMenu: some View {
    Menu {
      Picker(String(localized: "feedback.kind"), selection: $kind) {
        ForEach(Feedback.Kind.allCases, id: \.self) { k in
          Text(Self.label(k)).tag(k)
        }
      }
    } label: {
      HStack(spacing: 4) {
        Text(Self.label(kind))
        Image(systemName: "chevron.down").accessibilityHidden(true)
      }
      .font(.footnote.weight(.semibold))
    }
    .accessibilityLabel(Text(String(localized: "feedback.kind")))
    .accessibilityValue(Text(Self.label(kind)))
  }

  private func submit() {
    guard !sending else { return }
    sending = true
    failed = false
    let message = text, image = screenshot, kind = kind
    Task {
      let outcome = await send(kind, message, image)
      sending = false
      switch outcome {
      case .queued: close(true)
      case .busy, .tooShort: break
      case .failed: failed = true
      }
    }
  }
}

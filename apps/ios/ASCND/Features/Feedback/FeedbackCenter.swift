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

  /// Lắc hai lần mới mở; đang ở màn tập thì bỏ qua (Kiệt 15/12: "lắc nhẹ lúc tập thôi cũng hiện").
  @ObservationIgnored var shakeGate = ShakeGate()

  /// Máy vừa bị lắc: mở form khi công tắc bật và `shakeGate` cho phép.
  func deviceShook(services: AppServices) {
    guard shakeEnabled, shakeGate.shake(at: Date()) else { return }
    open(services: services, screenshot: true)
  }

  /// Mở form. `screenshot`: chụp màn đang hiện (lắc máy); hàng ở Cài đặt thì không. `metric`: "Số này
  /// sai?" trên thẻ chỉ số (Lát 2) — form mở với loại "Số sai" và gắn sẵn chỉ số + số đang hiện.
  func open(services: AppServices, screen override: String? = nil, screenshot: Bool, metric: Feedback.Metric? = nil) {
    guard let userId = services.session.session?.userId else { return }
    // Form đang mở (lắc lần nữa khi đang gõ): không mở form thứ hai.
    if let form, form.presentingViewController != nil { return }
    guard let top = ConfirmAlert.topMost() else { return }
    let shot = screenshot ? Self.captureScreen() : nil
    let lang = services.preferences.lang.rawValue
    let fit = FeedbackSheetFit()
    let sheet = makeForm(
      services: services, userId: userId, screen: override ?? self.screen, screenshot: shot, metric: metric,
      close: { [weak self] sent in self?.close(sent: sent, lang: lang) }, onHeight: { fit.update($0) }
    )
    .environment(\.locale, Locale(identifier: lang))
    .tint(DS.Color.foreground.swiftUI)
    let host = UIHostingController(rootView: sheet)
    host.modalPresentationStyle = .pageSheet
    // Nền đặc như mọi tấm ngắn của app: để trống thì hệ thống dùng kính, chữ của trang sau lộ qua (23/12).
    host.view.backgroundColor = UIColor(SheetSurface.short)
    if let sheetController = host.sheetPresentationController {
      // Cao vừa nội dung (Kiệt 15/12: "nhỏ như bên ChatGPT"), không phải nửa màn / cả màn.
      sheetController.detents = [
        .custom(identifier: .init("feedback.fit")) { ctx in
          MainActor.assumeIsolated { min(fit.height > 0 ? fit.height : 420, ctx.maximumDetentValue) }
        }
      ]
      sheetController.prefersGrabberVisible = false
      sheetController.preferredCornerRadius = 32
      fit.sheet = sheetController
    }
    fit.host = host
    form = host
    top.present(host, animated: true)
  }

  /// The form as a page of the Settings card, where a second sheet would stack on the first.
  ///
  /// Trang góp ý trong Cài đặt: cùng form, trượt trong thẻ đang mở (Kiệt 01/01/2027: một thẻ duy nhất).
  func page(services: AppServices, screen: String, close: @escaping @MainActor () -> Void) -> FeedbackSheet? {
    guard let userId = services.session.session?.userId else { return nil }
    let lang = services.preferences.lang.rawValue
    return makeForm(
      services: services, userId: userId, screen: screen, screenshot: nil, metric: nil, asPage: true,
      close: { [weak self] sent in
        close()
        if sent { self?.showSentToast(lang: lang) }
      })
  }

  private func makeForm(
    services: AppServices, userId: String, screen: String?, screenshot: Data?, metric: Feedback.Metric?, asPage: Bool = false,
    close: @escaping @MainActor (Bool) -> Void, onHeight: @escaping @MainActor (CGFloat) -> Void = { _ in }
  ) -> FeedbackSheet {
    let sender = services.makeFeedbackSender(userId: userId)
    let device = Self.device(lang: services.preferences.lang.rawValue)
    let sync = services.sync
    return FeedbackSheet(
      screenshot: screenshot, device: device, metric: metric, asPage: asPage,
      send: { kind, text, image in
        await sender.send(
          kind: kind, message: text, screen: screen, metric: kind == .metric ? metric : nil, screenshot: image,
          online: sync.online, device: device)
      },
      close: close, onHeight: onHeight)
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

/// Chiều cao đo được của form, đưa vào detent của `UISheetPresentationController`.
///
/// Holds the measured height of the feedback form and resizes the UIKit sheet to it. The form is
/// presented through UIKit (see `FeedbackCenter`), so SwiftUI's `.presentationDetents` does not
/// apply; a custom detent reads `height` and is invalidated whenever the content height changes.
@MainActor
final class FeedbackSheetFit {
  private(set) var height: CGFloat = 0
  weak var sheet: UISheetPresentationController?
  /// Màn rộng (iPad, iPhone Duo mở) bỏ qua detent và hỏi cỡ của chính tấm (22/12).
  weak var host: UIViewController?

  func update(_ value: CGFloat) {
    guard value != height else { return }
    let first = height == 0
    height = value
    host?.preferredContentSize = CGSize(width: SheetSize.short, height: value)
    guard let sheet else { return }
    if first {
      sheet.invalidateDetents()
    } else {
      sheet.animateChanges { sheet.invalidateDetents() }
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

/// Form một ô, gọn như báo lỗi của ChatGPT (Kiệt 15/12/2026).
///
/// Huỷ bên trái, tiêu đề giữa như mọi tấm; một thẻ chứa ảnh màn hình thu nhỏ (chạm ✕ trên ảnh để bỏ) và ô nhập;
/// công tắc "Lắc máy để gửi góp ý"; nút Gửi rộng ở dưới. Sheet cao vừa nội dung (`onHeight`).
struct FeedbackSheet: View {
  @State var screenshot: Data?
  let device: Feedback.Device
  /// Chỉ số người dùng báo sai ("Số này sai?"); chỉ gửi khi loại vẫn là "Số sai".
  let metric: Feedback.Metric?
  /// Trang trong Cài đặt: đầu trang của hệ thống, và không lặp lại công tắc lắc máy đã có ở Cài đặt.
  let asPage: Bool
  let send: @MainActor (Feedback.Kind, String, Data?) async -> FeedbackSender.Outcome
  let close: @MainActor (Bool) -> Void
  /// Chiều cao nội dung đã đo, để sheet mở đúng chiều cao đó.
  let onHeight: @MainActor (CGFloat) -> Void

  @State private var text = ""
  @State private var kind: Feedback.Kind
  @State private var sending = false
  @State private var failed = false
  @State private var thumbnail: UIImage?
  @FocusState private var focused: Bool
  @AppStorage(FeedbackCenter.shakeOffKey) private var shakeOff = false

  init(
    screenshot: Data?, device: Feedback.Device, metric: Feedback.Metric? = nil, asPage: Bool = false,
    send: @escaping @MainActor (Feedback.Kind, String, Data?) async -> FeedbackSender.Outcome,
    close: @escaping @MainActor (Bool) -> Void,
    onHeight: @escaping @MainActor (CGFloat) -> Void = { _ in }
  ) {
    _screenshot = State(initialValue: screenshot)
    _thumbnail = State(initialValue: screenshot.flatMap { UIImage(data: $0) })
    self.device = device
    self.metric = metric
    self.asPage = asPage
    self.send = send
    self.close = close
    self.onHeight = onHeight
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
    if asPage {
      form
        .ascndPage()
        .navigationTitle(String(localized: "feedback.title"))
        .navigationBarTitleDisplayMode(.inline)
        .cardClose(String(localized: "common.cancel"), dirty: dirty, id: "feedback.close") {
          UnsavedInput.close(dirty: dirty) { close(false) }
        }
    } else {
      form
    }
  }

  private var dirty: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  private var form: some View {
    ScrollView {
      VStack(spacing: 14) {
        if !asPage { header }
        card
        if !asPage { shakeRow }
        if failed {
          Text(String(localized: "feedback.failed"))
            .font(.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        sendButton
        Text(verbatim: "\(device.appVersion) · \(device.os) · \(device.model)")
          .font(.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .padding(.horizontal, 16)
      .padding(.top, 18)
      .padding(.bottom, 12)
      .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { onHeight($0) }
    }
    .scrollBounceBehavior(.basedOnSize)
    // Đang viết dở thì vuốt nhầm không mất chữ; nút Huỷ vẫn đóng.
    .keepsUnsaved(dirty)
    .onAppear { focused = true }
  }

  private var header: some View {
    ZStack {
      Text(String(localized: "feedback.title"))
        .font(.headline)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .accessibilityAddTraits(.isHeader)
      HStack {
        Button(String(localized: "common.cancel")) { close(false) }
          .buttonStyle(.dsPillSecondary)
          .accessibilityIdentifier("feedback.close")
        Spacer()
      }
    }
  }

  private var card: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let thumbnail, screenshot != nil {
        Image(uiImage: thumbnail)
          .resizable()
          .scaledToFit()
          .frame(height: 120)
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .strokeBorder(DS.Color.border.swiftUI, lineWidth: 1)
          }
          .overlay(alignment: .topTrailing) {
            Button { screenshot = nil } label: {
              Image(systemName: "xmark.circle.fill")
                .font(.system(size: 20))
                .symbolRenderingMode(.palette)
                .foregroundStyle(DS.Color.foreground.swiftUI, DS.Color.secondary.swiftUI)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: 12, y: -12)
            .accessibilityLabel(Text(String(localized: "feedback.screenshot")))
            .accessibilityHint(Text(String(localized: "feedback.screenshot.remove")))
            .accessibilityIdentifier("feedback.screenshot.remove")
          }
          .accessibilityElement(children: .contain)
      }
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
      TextField(
        "", text: $text,
        prompt: Text(String(localized: "feedback.placeholder"))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI),
        axis: .vertical
      )
      .lineLimit(2...6)
      .focused($focused)
      .accessibilityLabel(Text(String(localized: "feedback.title")))
      .accessibilityIdentifier("feedback.text")
      HStack {
        Spacer()
        kindMenu
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .dsCard(radius: DS.Radius.lg)
  }

  private var shakeRow: some View {
    Toggle(isOn: Binding(get: { !shakeOff }, set: { shakeOff = !$0 })) {
      VStack(alignment: .leading, spacing: 2) {
        Text(String(localized: "feedback.settings.shake"))
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Text(String(localized: "feedback.shake.hint"))
          .font(.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .dsCard(radius: DS.Radius.lg)
    .toggleStyle(InkAccentSwitch())
    .dsHaptic(.toggle, trigger: shakeOff)
    .accessibilityIdentifier("feedback.shakeToggle")
  }

  private var sendButton: some View {
    Button { submit() } label: {
      Text(String(localized: "feedback.send"))
    }
    .buttonStyle(.wideFilled)
    .disabled(!Feedback.canSend(text) || sending)
    .accessibilityIdentifier("feedback.send")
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
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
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

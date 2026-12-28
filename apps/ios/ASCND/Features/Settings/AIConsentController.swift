import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Asks once before anything is sent to Google's AI, and remembers the answer for the signed-in account.
///
/// Hỏi xin phép gửi dữ liệu cho AI (Kiệt 27/12/2026, bản gọn). `ask()` chỉ gọi khi người dùng tự chạm một tính năng AI;
/// thứ tự chạy (như `TodayCoachSection`, nay không gắn vào màn nào) thì chỉ nhìn `isAllowed`, không bao giờ bật màn hỏi lên.
@MainActor
@Observable
final class AIConsentController {
  @ObservationIgnored private let userId: @MainActor () -> String?
  @ObservationIgnored private var waiting: [CheckedContinuation<Bool, Never>] = []
  /// Đổi mỗi lần câu trả lời đổi, để màn đang mở vẽ lại (kho lưu là UserDefaults, không tự báo).
  private var revision = 0

  init(userId: @escaping @MainActor () -> String?) {
    self.userId = userId
  }

  private var store: AIConsentStore? {
    userId().map { AIConsentStore(store: UserDefaultsStore(), userId: $0) }
  }

  var isAllowed: Bool {
    _ = revision
    #if DEBUG
      // Máy chủ giả của UI test: không có gì rời máy.
      if UITestMode.isOn, !UITestMode.askAI { return true }
    #endif
    return store?.isGranted ?? false
  }

  func revoke() {
    store?.revoke()
    revision += 1
  }

  /// `true` ngay khi đã đồng ý; chưa thì mở màn hỏi và chờ câu trả lời. "Để sau" hay kéo xuống là `false`.
  func ask() async -> Bool {
    if isAllowed { return true }
    guard store != nil else { return false }
    return await withCheckedContinuation { c in
      waiting.append(c)
      if waiting.count == 1 { present() }
    }
  }

  private func answer(_ agreed: Bool) {
    if agreed {
      store?.grant()
      revision += 1
    }
    let all = waiting
    waiting = []
    for c in all { c.resume(returning: agreed) }
  }

  /// UIKit, trên cùng màn đang hiện: lối vào AI nằm trong nhiều tấm khác nhau, một tấm SwiftUI gắn ở gốc không mở chồng
  /// lên chúng được. Màn khác đang mở hay đóng thì chờ nó xong.
  private func present(tries: Int = 0) {
    let top = ConfirmAlert.topMost()
    if top == nil || top?.transitionCoordinator != nil || top?.isBeingPresented == true || top is UIAlertController {
      guard tries < 30 else { return answer(false) }
      Task {
        try? await Task.sleep(for: .milliseconds(100))
        present(tries: tries + 1)
      }
      return
    }
    let fit = FeedbackSheetFit()
    var agreed = false
    weak var hostRef: UIViewController?
    let sheet = AIConsentSheet(
      onAnswer: { yes in
        agreed = yes
        hostRef?.dismiss(animated: true)
      },
      onHeight: { fit.update($0) }
    )
    .environment(\.locale, Locale.app)
    .tint(DS.Color.foreground.swiftUI)
    let host = AIConsentHost(rootView: AnyView(sheet))
    // Trả lời khi tấm đã đóng hẳn: việc kế tiếp có thể mở màn khác (hỏi quyền camera, đóng màn chụp).
    host.onClosed = { [weak self] in self?.answer(agreed) }
    host.modalPresentationStyle = .pageSheet
    host.view.backgroundColor = UIColor(SheetSurface.short)
    if let controller = host.sheetPresentationController {
      controller.detents = [
        .custom(identifier: .init("aiconsent.fit")) { ctx in
          MainActor.assumeIsolated { min(fit.height > 0 ? fit.height : 380, ctx.maximumDetentValue) }
        }
      ]
      controller.preferredCornerRadius = 32
      fit.sheet = controller
    }
    fit.host = host
    hostRef = host
    top?.present(host, animated: true)
  }
}

private final class AIConsentHost: UIHostingController<AnyView> {
  var onClosed: (() -> Void)?

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    // Trang Chính sách mở chồng lên thì tấm này chỉ bị che, chưa đóng.
    guard presentedViewController == nil else { return }
    onClosed?()
    onClosed = nil
  }
}

/// The question itself: what is sent, to whom, and two answers of the same size.
///
/// Màn hỏi: gửi gì, gửi cho ai, hai nút cùng cỡ. Không có Koa: linh vật mời bấm đồng ý là thúc ép.
struct AIConsentSheet: View {
  let onAnswer: (Bool) -> Void
  var onHeight: (CGFloat) -> Void = { _ in }

  @State private var details = false
  @State private var legal = false
  @State private var contentHeight: CGFloat = 0
  @State private var buttonsHeight: CGFloat = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        Text("aiconsent.title")
          .font(DS.TextStyle.title)
          .accessibilityAddTraits(.isHeader)
        Text("aiconsent.body")
          .font(DS.TextStyle.body)
        Text("aiconsent.never")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        if details {
          AIDataSentList()
            .padding(.vertical, DS.Spacing.xs)
          Button { legal = true } label: { Text("aiconsent.policy").underline() }
            .buttonStyle(TapTargetStyle())
            .font(DS.TextStyle.footnote.weight(.semibold))
        } else {
          Button {
            withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { details = true }
          } label: {
            Text("aiconsent.details").underline()
          }
          .buttonStyle(TapTargetStyle())
          .font(DS.TextStyle.footnote.weight(.semibold))
          .accessibilityIdentifier("aiconsent.details")
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DS.Spacing.lg)
      .padding(.top, DS.Spacing.lg)
      .padding(.bottom, DS.Spacing.sm)
      .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
        contentHeight = $0
        report()
      }
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: 9) {
        Button { onAnswer(true) } label: { Text("aiconsent.agree") }
          .buttonStyle(.wideFilled)
          .accessibilityIdentifier("aiconsent.agree")
        Button { onAnswer(false) } label: { Text("aiconsent.later") }
          .buttonStyle(.wideOutline)
          .accessibilityIdentifier("aiconsent.later")
      }
      .padding(.horizontal, DS.Spacing.lg)
      .padding(.top, DS.Spacing.sm)
      .padding(.bottom, DS.Spacing.md)
      .background(SheetSurface.short)
      .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
        buttonsHeight = $0
        report()
      }
    }
    .background(SheetSurface.short)
    .sheet(isPresented: $legal) {
      NavigationStack {
        LegalDocumentView(content: LegalContent.load(AppPreferences.Lang(rawValue: AppServices.appLang) ?? .en), tabs: [.privacy, .data])
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button(String(localized: "common.close")) { legal = false }
            }
          }
      }
      .pageSheet()
    }
  }

  private func report() {
    guard contentHeight > 0, buttonsHeight > 0 else { return }
    onHeight(contentHeight + buttonsHeight)
  }
}

/// What each AI feature sends, checked against the functions on the server (27/12/2026).
///
/// Mỗi tính năng gửi gì. Đổi dữ liệu gửi ở `supabase/functions` thì sửa ở đây và tăng `AIConsent.version`.
struct AIDataSentList: View {
  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      row("camera", "aiconsent.food", "aiconsent.food.data")
      row("fork.knife", "aiconsent.suggest", "aiconsent.suggest.data")
      row("chart.bar", "aiconsent.review", "aiconsent.review.data")
      row("figure.stand", "aiconsent.photo", "aiconsent.photo.data")
    }
  }

  private func row(_ icon: String, _ title: LocalizedStringKey, _ data: LocalizedStringKey) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Image(systemName: icon)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .frame(width: 22)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(DS.TextStyle.body.weight(.semibold))
        Text(data)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}

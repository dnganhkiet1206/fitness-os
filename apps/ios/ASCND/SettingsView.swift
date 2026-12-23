// Settings/Profile shell — C sở hữu (#387).
//
// Presentation shell: account summary, language, appearance,
// sign-out confirmation, app/version/about.
// Không Supabase/Keychain; không quyết logout policy (#241).
import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thông tin account — A cung cấp sau.
public struct AccountSummary: Hashable, Sendable {
  public let email: String?
  public let displayName: String?

  public init(email: String? = nil, displayName: String? = nil) {
    self.email = email
    self.displayName = displayName
  }
}

public struct SettingsView: View {
  let account: AccountSummary?
  var onSignOut: () -> Void
  /// Ngôn ngữ đang dùng (`vi` / `en` / `es`) — hiện bên phải hàng "Ngôn ngữ".
  var language: String
  /// Theme đã chọn: `system` / `light` / `dark` (`ascnd_theme`).
  var theme: String
  var onThemeChange: (String) -> Void
  /// Dựng form đổi mật khẩu cho phiên đang mở (`settings.tsx:658`); `nil` khi
  /// không có phiên (preview, đã đăng xuất) — không hiện hàng.
  var makePasswordChange: (@MainActor () -> PasswordChangeController)?
  /// Dựng controller màn paywall cho phiên đang mở (must-do #2, 17/11);
  /// `nil` khi không có phiên (preview, đã đăng xuất) — không hiện hàng Gói.
  var makePurchase: (@MainActor () -> PurchaseController?)?
  /// Ngôn ngữ của văn bản pháp lý (`settings.tsx:739`); `nil` thì không hiện hàng.
  var legalLang: AppPreferences.Lang?
  /// Apple Health (15/10, audit toàn app: thẻ đồng bộ lặp ở Hôm nay và Trợ lý) —
  /// thẻ đầy đủ ở đây; các tab chỉ còn một dòng. `nil` → không hiện.
  var healthSync: (@MainActor () async throws(HealthSync.Failure) -> Void)?
  /// Đã kết nối Apple Health chưa (18/10: hàng Health có hai trạng thái).
  var healthConnected: (@MainActor () async -> Bool)?
  /// Bước chân từ iPhone khi không kết nối Health (18/10).
  var phoneSteps: PhoneSteps?
  var healthAvailable = false
  /// Xoá tài khoản (App Store 5.1.1(v); 16/10, chủ dự án: "không có tuỳ chọn xoá
  /// tài khoản"). `nil` → không hiện hàng.
  var deleteAccount: (@MainActor (_ appleAuthorizationCode: String?) async -> AccountDeletion)?
  /// Tắt / bật lại đồng bộ Apple Health (Kiệt 01/11: công tắc ở Cài đặt).
  var healthPause: HealthPause?

  /// Vừa đổi mật khẩu xong — RN `toast.success(settingsPasswordChanged)`;
  /// app chưa có toast nên báo ngay dưới hàng, tới khi rời Cài đặt.
  /// Có trong app thật; preview không có thì ẩn mục Koa.
  @Environment(AppServices.self) private var services: AppServices?
  /// Khoá Face ID (#527 mục 7) — có trong app thật; preview không có thì ẩn.
  @Environment(AppLockController.self) private var lock: AppLockController?
  @AppStorage(KoaSound.offKey) private var koaSoundOff = false
  @AppStorage(FeedbackCenter.shakeOffKey) private var feedbackShakeOff = false
  /// Hộp thư góp ý admin (Lát 2, Kiệt chốt 14/12: lối vào ở Cài đặt, chỉ admin thấy). Tạo khi
  /// mở Cài đặt; người thường chỉ tốn một lời gọi `my_app_role`.
  @State private var feedbackInbox: FeedbackInboxBook?
  /// Bảng kiểm duyệt cho nhân viên (Kiệt 14/12: "phải vào tận trang cộng đồng mới có nút admin") —
  /// chỉ tạo khi `feedbackInbox` đã biết vai trò là admin / moderator; người thường không thêm lời gọi nào.
  @State private var moderation: ModerationBook?
  @State private var passwordChanged = false
  @Environment(\.dismiss) private var dismiss
  /// Luồng xoá tài khoản (SEC-06) — state sống ở `AppServices`, không ở đây: trang này bị
  /// dựng lại khi hộp thoại hiện lên (xem `AccountDeletionFlow`).
  @State private var localDeletionFlow = AccountDeletionFlow()
  private var deletion: AccountDeletionFlow { services?.accountDeletionFlow ?? localDeletionFlow }
  @State private var selectedTheme: String

  /// Theme như RN `settings.tsx`: "Theo máy" đứng đầu (mặc định), rồi sáng, tối.
  static let themes = ["system", "light", "dark"]

  static func themeLabel(_ code: String) -> String {
    switch code {
    case "light": String(localized: "settings.theme.light")
    case "dark": String(localized: "settings.theme.dark")
    default: String(localized: "settings.system")
    }
  }

  /// Ngôn ngữ app hỗ trợ: mã + tên bằng chính ngôn ngữ ấy (endonym).
  static let languages: [(code: String, endonym: String)] = [
    ("vi", "Tiếng Việt"), ("en", "English"), ("es", "Español"),
  ]

  private func runDelete(appleAuthorizationCode: String?) {
    guard let deleteAccount else { return }
    let flow = deletion
    flow.deleting = true
    flow.result = nil
    Task {
      let result = await deleteAccount(appleAuthorizationCode)
      flow.deleting = false
      flow.result = result
    }
  }

  /// Xoá tài khoản: nút chữ nhỏ màu đỏ ở chân mục Đăng xuất, không cùng cỡ với Đăng xuất (04/11, #802,
  /// Kiệt giao E quyết). Thao tác phá huỷ không đứng ngang hàng thao tác thường; vẫn hỏi lại như cũ.
  @ViewBuilder private var deleteFooter: some View {
    VStack(alignment: .leading, spacing: 4) {
      Button(role: .destructive) {
        let flow = deletion
        ConfirmAlert.present(
          title: String(localized: "settings.delete.title"),
          message: String(localized: "settings.delete.message"),
          confirm: String(localized: "settings.delete.confirm"),
          cancel: String(localized: "settings.cancel"),
          // Xác nhận xong thì đăng nhập lại (SEC-06) rồi mới xoá. Tấm đăng nhập lại do
          // UIKit trình bày (xem `DeleteReauthSheet.present`); không có `AppServices`
          // (preview) thì không có phiên để hỏi, không có gì để xoá.
          action: {
            flow.result = nil
            guard let services else { return }
            DeleteReauthSheet.present(services: services) { code in
              runDelete(appleAuthorizationCode: code)
            }
          })
      } label: {
        HStack(spacing: 6) {
          if deletion.deleting { ProgressView().controlSize(.small) }
          Text(deletion.deleting ? String(localized: "settings.delete.progress") : String(localized: "settings.delete"))
            .font(DS.TextStyle.footnote.weight(.semibold))
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(DS.Color.destructive.swiftUI)
      .disabled(deletion.deleting)
      if let result = deletion.result, let text = Self.deleteText(result) {
        Text(text)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
      Text(String(localized: "settings.delete.footer")).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .padding(.top, 4)
  }

  /// Chữ báo sau khi xoá không xong (xoá xong thì app đã đăng xuất).
  static func deleteText(_ r: AccountDeletion) -> String? {
    switch r {
    case .deleted: nil
    case .failed(partial: true): String(localized: "settings.delete.partial")
    case .failed(partial: false): String(localized: "settings.delete.failed")
    case .offline: String(localized: "settings.delete.offline")
    case .unconfirmed: String(localized: "settings.delete.unconfirmed")
    case .notSignedIn: String(localized: "settings.delete.failed")
    case .reauthRequired: String(localized: "settings.delete.reauthRequired")
    }
  }

  /// Version từ bundle — không hardcode.
  private var appVersion: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
  }

  public init(
    account: AccountSummary? = nil,
    onSignOut: @escaping () -> Void = {},
    language: String = "vi",
    theme: String = "system",
    onThemeChange: @escaping (String) -> Void = { _ in },
    makePasswordChange: (@MainActor () -> PasswordChangeController)? = nil,
    makePurchase: (@MainActor () -> PurchaseController?)? = nil,
    legalLang: AppPreferences.Lang? = nil,
    healthAvailable: Bool = false,
    healthSync: (@MainActor () async throws(HealthSync.Failure) -> Void)? = nil,
    healthConnected: (@MainActor () async -> Bool)? = nil,
    phoneSteps: PhoneSteps? = nil,
    deleteAccount: (@MainActor (_ appleAuthorizationCode: String?) async -> AccountDeletion)? = nil,
    healthPause: HealthPause? = nil
  ) {
    self.account = account
    self.onSignOut = onSignOut
    self.language = language
    self.theme = theme
    self.onThemeChange = onThemeChange
    self.makePasswordChange = makePasswordChange
    self.makePurchase = makePurchase
    self.legalLang = legalLang
    self.healthAvailable = healthAvailable
    self.healthSync = healthSync
    self.healthConnected = healthConnected
    self.phoneSteps = phoneSteps
    self.deleteAccount = deleteAccount
    self.healthPause = healthPause
    _selectedTheme = State(initialValue: theme)
  }

  public var body: some View {
    NavigationStack {
      PaperList {
        // Gói trả phí: thẻ thành viên ở đầu Cài đặt (05/12, Kiệt: hàng "Gói" chìm giữa danh
        // sách dễ bị bỏ quên). Chỉ khi đã đăng nhập và dựng được controller.
        if account != nil, let makePurchase, let controller = makePurchase() {
          Section {
            PlanSettingsRow(controller: controller, legalLang: legalLang)
              .listRowInsets(EdgeInsets())
              .listRowBackground(Color.clear)
          }
        }

        // Account — tên, mục tiêu, trình độ ở trang Hồ sơ (15/10, một trang Hồ sơ);
        // ở đây chỉ còn email đăng nhập.
        Section {
          if let account, let email = account.email {
            if let name = account.displayName {
              LabeledContent(name) { Text(verbatim: email) }
            } else {
              Label { Text(verbatim: email) } icon: { Image(systemName: "envelope") }
            }
          } else {
            Text(String(localized: "settings.notSignedIn"))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        } header: {
          Text(String(localized: "settings.account"))
        }

        // Giao diện — NGAY TRÊN ngôn ngữ như RN: hai tuỳ chọn của MÁY đứng cạnh nhau.
        Section {
          Picker(String(localized: "settings.appearance"), selection: $selectedTheme) {
            ForEach(Self.themes, id: \.self) { t in
              Text(Self.themeLabel(t)).tag(t)
            }
          }
          .pickerStyle(.segmented)
          .onChange(of: selectedTheme) { _, new in
            onThemeChange(new)
          }
        } header: {
          Text(String(localized: "settings.appearance"))
        }

        // Language
        // Ngôn ngữ theo iPhone (Kiệt 23/10): không còn bộ chọn trong app — hàng này mở
        // Cài đặt của iPhone (ASCND → Ngôn ngữ), bên phải là ngôn ngữ đang dùng.
        Section {
          Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
          } label: {
            HStack {
              Label(String(localized: "settings.language"), systemImage: "globe")
                .foregroundStyle(DS.Color.foreground.swiftUI)
              Spacer()
              Text(verbatim: Self.languages.first { $0.code == language }?.endonym ?? language)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              Image(systemName: "arrow.up.forward.app")
                .font(.footnote)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .accessibilityHidden(true)
            }
          }
          .accessibilityHint(Text(String(localized: "settings.language.hint")))
        }

        // Apple Health chỉ ở đây (18/10, chủ dự án): chưa kết nối → "Kết nối";
        // đã kết nối → "Đã kết nối". Đồng bộ tự chạy (mở app + nền), không có nút.
        if let healthSync, healthAvailable {
          HealthSettingsSection(
            sync: healthSync, isConnected: healthConnected ?? { false }, phoneSteps: phoneSteps, pause: healthPause)
        }

        privacySection

        // Nhắc nhở — thông báo cục bộ (`settings.tsx:604`, `nav.push('/reminders')`).
        Section {
          NavigationLink(value: SettingsPage.reminders) {
            Label {
              VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "reminders.title"))
                Text(String(localized: "reminders.desc"))
                  .font(DS.TextStyle.caption)
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              }
            } icon: {
              Image(systemName: "bell")
            }
          }
          .accessibilityIdentifier("settings.reminders")
        }

        // Koa ló lên ở mọi tab (đợt 2A, 19/10): mặc định bật, tắt được ở đây.
        if let services {
          Section {
            Toggle(isOn: Binding(
              get: { services.preferences.mascotCompanion },
              set: { services.preferences.setMascotCompanion($0) })
            ) {
              Label {
                VStack(alignment: .leading, spacing: 2) {
                  Text(String(localized: "settings.koaPeek"))
                  Text(String(localized: "settings.koaPeek.desc"))
                    .font(DS.TextStyle.caption)
                    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                }
              } icon: {
                Image(systemName: "party.popper")
              }
            }
            .dsHaptic(.toggle, trigger: services.preferences.mascotCompanion)
            // KOA-T28: tiếng Koa tắt được ở Cài đặt (trước chỉ có nút loa trong phòng — vẫn giữ).
            Toggle(isOn: Binding(get: { !koaSoundOff }, set: { koaSoundOff = !$0 })) {
              Label {
                VStack(alignment: .leading, spacing: 2) {
                  Text(String(localized: "settings.koaSound"))
                  Text(String(localized: "settings.koaSound.desc"))
                    .font(DS.TextStyle.caption)
                    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                }
              } icon: {
                Image(systemName: "speaker.wave.2")
              }
            }
            .accessibilityIdentifier("settings.koaSound")
            .onChange(of: koaSoundOff) { _, off in if off { KoaSound.stopRoom(); KoaSound.hush() } }
            .dsHaptic(.toggle, trigger: koaSoundOff)
          }
        }

        // Đổi mật khẩu (`settings.tsx:658`, `nav.push('/change-password')`).
        if account != nil, makePasswordChange != nil {
          Section {
            NavigationLink(value: SettingsPage.password) {
              Label(String(localized: "settings.changePassword"), systemImage: "key")
            }
            .accessibilityIdentifier("settings.changePassword")
          } footer: {
            if passwordChanged {
              Label(String(localized: "settings.passwordChanged"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(DS.Color.readinessGreen.swiftUI)
            }
          }
        }

        // Góp ý (Kiệt 13/12, mock ④): một hàng mở form (không ảnh — đang ở Cài đặt) và công tắc lắc máy.
        if account != nil, let services {
          Section {
            Button {
              services.feedback.open(services: services, screen: "settings", screenshot: false)
            } label: {
              Label(String(localized: "feedback.settings.row"), systemImage: "bubble.left.and.exclamationmark.bubble.right")
                .foregroundStyle(DS.Color.foreground.swiftUI)
            }
            .accessibilityIdentifier("settings.feedback")
            Toggle(isOn: Binding(get: { !feedbackShakeOff }, set: { feedbackShakeOff = !$0 })) {
              Label(String(localized: "feedback.settings.shake"), systemImage: "iphone.radiowaves.left.and.right")
            }
            .accessibilityIdentifier("settings.feedbackShake")
            .dsHaptic(.toggle, trigger: feedbackShakeOff)
          }
          .loadTask {
            if let inbox = feedbackInbox {
              await inbox.loadBadge()
            } else if let userId = services.session.session?.userId,
              let inbox = services.makeFeedbackInbox(userId: userId)
            {
              feedbackInbox = inbox
              await inbox.loadBadge()
            }
            if moderation == nil, feedbackInbox?.role?.isStaff == true,
              let userId = services.session.session?.userId
            {
              moderation = services.makeModeration(userId: userId)
            }
          }
          if let inbox = feedbackInbox, inbox.role?.isStaff == true {
            Section {
              if moderation != nil {
                NavigationLink(value: SettingsPage.moderation) {
                  Label(String(localized: "community.mod.title"), systemImage: "shield")
                }
                .accessibilityIdentifier("settings.moderation")
              }
              if inbox.role == .admin {
                NavigationLink(value: SettingsPage.adminHealth) {
                  Label(String(localized: "admin.ops.health.title"), systemImage: "waveform.path.ecg")
                }
                .accessibilityIdentifier("settings.adminHealth")
                NavigationLink(value: SettingsPage.feedbackInbox) {
                  HStack {
                    Label(String(localized: "feedback.admin.inbox"), systemImage: "tray.full")
                    Spacer(minLength: DS.Spacing.sm)
                    if inbox.counts[.new] > 0 {
                      Text(String(localized: "feedback.admin.badge \(inbox.counts[.new])"))
                        .font(DS.TextStyle.footnote.weight(.semibold))
                        .foregroundStyle(DS.Color.metricOrange.swiftUI)
                    }
                  }
                }
                .accessibilityIdentifier("settings.feedbackInbox")
              }
            } header: {
              Text("feedback.admin.section")
            }
          }
        }

        // About
        Section {
          HStack {
            Label(String(localized: "settings.version"), systemImage: "info.circle")
            Spacer()
            Text(appVersion)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .monospacedDigit()
          }
          // Pháp lý (`settings.tsx:739`, `nav.push('/legal')`): đủ bốn tab.
          if legalLang != nil {
            NavigationLink(value: SettingsPage.legal) {
              Label(String(localized: "settings.legal"), systemImage: "checkmark.shield")
            }
            .accessibilityIdentifier("settings.legal")
          }
        } header: {
          Text(String(localized: "settings.about"))
        }

        // Đăng xuất + xoá tài khoản.
        if account != nil {
          Section {
            Button(role: .destructive) {
              ConfirmAlert.present(
                title: String(localized: "settings.signOut.confirm.title"),
                message: String(localized: "settings.signOut.confirm.message"),
                confirm: String(localized: "settings.signOut"),
                cancel: String(localized: "settings.cancel"),
                action: onSignOut)
            } label: {
              Text(String(localized: "settings.signOut"))
                .foregroundStyle(DS.Color.destructive.swiftUI)
                .frame(maxWidth: .infinity)
                .rowTap()
            }
          } footer: {
            if deleteAccount != nil { deleteFooter }
          }
        }
      }
      .toggleStyle(InkAccentSwitch())
      .navigationTitle(Text("settings.title"))
      .navigationDestination(for: SettingsPage.self) { page($0) }
      // Nút Đóng (Kiệt 01/11) — như trang Hồ sơ phía dưới.
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button(String(localized: "common.close")) { dismiss() }
            .accessibilityIdentifier("settings.close")
        }
      }
      .ascndPage()
    }
  }
}

// MARK: - Preview

#Preview("Settings — signed in") {
  SettingsView(
    account: .init(email: "test@example.com", displayName: "Kiệt")
  )
}

#Preview("Settings — signed out") {
  SettingsView(account: nil)
    .preferredColorScheme(.dark)
}

/// Mục Apple Health của Cài đặt (18/10): một hàng, hai trạng thái.
/// Bước chân từ cảm biến iPhone — bật một lần, chỉ khi không dùng Apple Health.
public struct PhoneSteps {
  let isOn: @MainActor () -> Bool
  let enable: @MainActor () async -> Bool

  public init(isOn: @escaping @MainActor () -> Bool, enable: @escaping @MainActor () async -> Bool) {
    self.isOn = isOn
    self.enable = enable
  }
}

/// The pages Settings can push. The list pushes a value and the destination sits on the list itself: a link that
/// carries its own destination dies with its row, so when a bigger text size, a fold or a rotation moved the row off
/// screen, the open page closed by itself.
///
/// Các trang con của Cài đặt (22/12). Hàng chỉ gửi tên trang, còn trang gắn ở cấp danh sách: hàng tự mang trang con thì
/// trôi khỏi màn (đổi cỡ chữ, gập máy, xoay) là trang đang mở bị đóng theo.
private enum SettingsPage: Hashable {
  case reminders, password, moderation, adminHealth, feedbackInbox, legal
  case export(String), aiData(String)
}

extension SettingsView {
  @ViewBuilder private func page(_ p: SettingsPage) -> some View {
    switch p {
    case .reminders: RemindersView()
    case .password:
      if let makePasswordChange {
        ChangePasswordView(controller: makePasswordChange()) { passwordChanged = true }
      }
    case .moderation: if let moderation { ModerationDashboardScreen(book: moderation) }
    case .adminHealth: AdminOpsHealthScreen()
    case .feedbackInbox: if let feedbackInbox { FeedbackInboxScreen(book: feedbackInbox) }
    case .legal: if let legalLang { LegalView(lang: legalLang) }
    case .export(let userId): DataExportView(userId: userId)
    case .aiData(let userId): AIDataView(userId: userId, makeMemory: { services?.makeCoachMemory(userId: userId) })
    }
  }
}

extension SettingsView {
  /// Riêng tư (#527 mục 7, Kiệt duyệt mock v2 01/11): khoá Face ID, lúc khoá lại,
  /// tải dữ liệu. Câu đầu nói rõ dữ liệu là của người dùng.
  @ViewBuilder var privacySection: some View {
    if lock != nil || account != nil {
      Section {
        if let lock {
          let available = AppLockController.biometricsAvailable
          Toggle(isOn: Binding(get: { lock.enabled }, set: { on in Task { await lock.setEnabled(on) } })) {
            Label {
              VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: String(localized: "lock.setting \(AppLockController.biometryName)"))
                Text(available ? "lock.setting.desc" : "lock.setting.unavailable")
                  .font(DS.TextStyle.caption)
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              }
            } icon: {
              Image(systemName: AppLockController.biometryName == "Touch ID" ? "touchid" : "faceid")
            }
          }
          .disabled(!available)
          .accessibilityIdentifier("settings.appLock")
          .dsHaptic(.toggle, trigger: lock.enabled)
          if lock.enabled {
            Picker(selection: Binding(get: { lock.relock }, set: { lock.setRelock($0) })) {
              Text("lock.relock.now").tag(AppLock.Relock.immediately)
              Text("lock.relock.1m").tag(AppLock.Relock.oneMinute)
              Text("lock.relock.5m").tag(AppLock.Relock.fiveMinutes)
            } label: {
              Text("lock.relock")
            }
          }
        }
        if account != nil, let userId = services?.session.session?.userId {
          NavigationLink(value: SettingsPage.export(userId)) {
            Label {
              VStack(alignment: .leading, spacing: 2) {
                Text("export.row")
                Text("export.row.desc")
                  .font(DS.TextStyle.caption)
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              }
            } icon: {
              Image(systemName: "square.and.arrow.down.on.square")
            }
          }
          .accessibilityIdentifier("settings.export")
          // Dữ liệu AI (M6, 04/12): chat đã ngừng — xem / xoá trí nhớ Koa, tải dữ liệu AI.
          NavigationLink(value: SettingsPage.aiData(userId)) {
            Label {
              VStack(alignment: .leading, spacing: 2) {
                Text("aidata.row")
                Text("aidata.row.desc")
                  .font(DS.TextStyle.caption)
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              }
            } icon: {
              Image(systemName: "sparkles")
            }
          }
          .accessibilityIdentifier("settings.aiData")
        }
      } header: {
        Text("privacy.header")
      } footer: {
        Text("privacy.footer").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
  }
}

/// Tạm dừng đồng bộ Apple Health (Kiệt 01/11).
public struct HealthPause {
  let isPaused: @MainActor () -> Bool
  let setPaused: @MainActor (Bool) -> Void

  public init(isPaused: @escaping @MainActor () -> Bool, setPaused: @escaping @MainActor (Bool) -> Void) {
    self.isPaused = isPaused
    self.setPaused = setPaused
  }
}

private struct HealthSettingsSection: View {
  let sync: @MainActor () async throws(HealthSync.Failure) -> Void
  let isConnected: @MainActor () async -> Bool
  var phoneSteps: PhoneSteps?
  var pause: HealthPause?
  @State private var stepsOn = false

  @State private var connected: Bool?
  @State private var paused = false
  @State private var running = false
  @State private var failure: HealthSync.Failure?

  /// Gọn (Kiệt 01/11): một hàng có công tắc, không chú thích. Bật = kết nối / đồng bộ
  /// lại; tắt = ngừng đồng bộ (quyền vẫn giữ — chỉ Cài đặt của iPhone thu hồi được).
  var body: some View {
    Section {
      Toggle(isOn: Binding(
        get: { connected == true && !paused },
        set: { on in Task { await set(on) } })
      ) {
        HStack(spacing: 12) {
          Image(systemName: "heart.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(DS.Color.destructive.swiftUI, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
          Text(String(localized: "hs.title"))
          if running { ProgressView() }
        }
      }
      .disabled(running || connected == nil)
      .rowTap()
      .accessibilityIdentifier("settings.health")
      .dsHaptic(.toggle, trigger: connected == true && !paused)
      // Không dùng Health: vẫn có bước chân tự động từ iPhone.
      if connected == false || paused, let phoneSteps {
        Toggle(isOn: Binding(
          get: { stepsOn },
          set: { on in if on { Task { stepsOn = await phoneSteps.enable() } } })
        ) {
          HStack(spacing: 12) {
            Image(systemName: "figure.walk")
              .font(.system(size: 14, weight: .semibold))
              .foregroundStyle(.white)
              .frame(width: 28, height: 28)
              .background(DS.Color.readinessGreen.swiftUI, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
              .accessibilityHidden(true)
            Text(String(localized: "steps.phone"))
          }
        }
        // Đã bật thì tắt ở Cài đặt của iPhone (quyền Chuyển động) — không tắt được ở đây.
        .disabled(stepsOn)
        .dsHaptic(.toggle, trigger: stepsOn)
        .rowTap()
      }
      if let failure {
        Text(HealthSyncCard.message(.failed(failure)))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
    }
    .task {
      connected = await isConnected()
      paused = pause?.isPaused() ?? false
      stepsOn = phoneSteps?.isOn() ?? false
    }
  }

  private func set(_ on: Bool) async {
    if on {
      await connect()
      paused = pause?.isPaused() ?? false
    } else {
      pause?.setPaused(true)
      paused = true
    }
  }

  private func connect() async {
    guard !running else { return }
    running = true
    failure = nil
    defer { running = false }
    do throws(HealthSync.Failure) {
      try await sync()
    } catch {
      // Không có dữ liệu cũng là đã kết nối xong (quyền đã hỏi).
      if error != .noData { failure = error }
    }
    connected = await isConnected()
  }
}

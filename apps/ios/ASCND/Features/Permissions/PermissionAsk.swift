import AVFoundation
import UserNotifications

/// What the app asks for the first time it is opened, in this order.
///
/// Các quyền hỏi ở lần đầu mở app (Kiệt 01/01/2027: "người dùng lần đầu tải app phải hỏi các quyền trước").
enum PermissionAsk: String, CaseIterable, Identifiable {
  case health, motion, notifications, camera

  var id: String { rawValue }

  /// Đã đưa thẻ này ra trên máy chưa. Theo máy, không theo tài khoản: hệ thống cũng chỉ hỏi mỗi máy một lần.
  static let doneKey = "permissions.introduced"

  /// The pages to show: only what iOS has not asked yet.
  ///
  /// `motion` không nằm ở đây: chỉ cần khi Apple Health không cho số bước, nên thêm vào sau trang Apple Health.
  static func pending(healthAvailable: Bool, healthAsked: Bool, notificationsAsked: Bool, cameraAsked: Bool) -> [PermissionAsk] {
    var out: [PermissionAsk] = []
    if healthAvailable, !healthAsked { out.append(.health) }
    if !notificationsAsked { out.append(.notifications) }
    if !cameraAsked { out.append(.camera) }
    return out
  }

  /// Đọc trạng thái thật của máy. Bộ kiểm giao diện không hỏi, trừ khi bật `-uiTestPermissions`.
  @MainActor static func load(_ health: HealthSyncCoordinator, defaults: UserDefaults = .standard) async -> [PermissionAsk] {
    #if DEBUG
      if UITestMode.isOn {
        return UITestMode.flag("uiTestPermissions") ? allCases : []
      }
    #endif
    guard !defaults.bool(forKey: doneKey) else { return [] }
    let left = pending(
      healthAvailable: health.isAvailable, healthAsked: await health.isConnected(),
      notificationsAsked: await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .notDetermined,
      cameraAsked: AVCaptureDevice.authorizationStatus(for: .video) != .notDetermined)
    if left.isEmpty { defaults.set(true, forKey: doneKey) }
    return left
  }

  /// Mở hộp xin quyền của hệ thống. Trả lời gì cũng đi tiếp; từ chối thì từng tính năng tự nói khi cần đến.
  /// Trả về các trang cần thêm ngay sau trang này.
  @MainActor func request(_ services: AppServices, userId: String) async -> [PermissionAsk] {
    switch self {
    case .health:
      let steps = await services.health.introduce(userId: userId, lang: AppServices.appLang)
      return !steps && services.health.phoneStepsAskable ? [.motion] : []
    case .motion:
      _ = await services.health.enablePhoneSteps(userId: userId)
    case .notifications:
      _ = await NotificationReminderScheduler().requestPermission()
    case .camera:
      _ = await AVCaptureDevice.requestAccess(for: .video)
    }
    return []
  }
}

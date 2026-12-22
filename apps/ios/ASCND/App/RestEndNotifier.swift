import ASCNDCore
import Foundation
import UIKit
import UserNotifications

/// Thông báo "hết giờ nghỉ" khi máy đang khoá hay người tập đang ở app khác (22/12). Trước đây chỉ có đồng hồ đếm trên
/// màn khoá: hết giờ là im lặng, vì app ở nền không chạy được để rung.
///
/// Phép chiếu của `RestTimer`, như Live Activity: mỗi lần đồng hồ đổi thì đặt lại đúng MỘT yêu cầu ở giây hết giờ. App
/// đang mở thì không hiện (`ReminderPresenter.willPresent`), màn nghỉ đã rung.
@MainActor
enum RestEndNotifier {
  nonisolated static let id = "ascnd-rest-end"
  /// Công tắc ở màn Nhắc nhở; mặc định bật.
  nonisolated static let prefKey = "ascnd.restAlert"
  nonisolated static var isOn: Bool { UserDefaults.standard.object(forKey: prefKey) as? Bool ?? true }

  /// Nối đuôi: lượt sau đợi lượt trước xong, nên "huỷ" không bao giờ bị một lượt "đặt" chậm hơn đè lại.
  private static var work: Task<Void, Never>?

  static func sync(_ timer: RestTimer?, _ target: RestTarget?) {
    let alert = isOn ? timer.flatMap { RestEndAlert(timer: $0, target: target, now: SystemWallClock().nowMillis()) } : nil
    let before = work
    before?.cancel()
    work = Task {
      await before?.value
      let center = UNUserNotificationCenter.current()
      guard let alert, !Task.isCancelled else {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        // App ở nền vẫn có thể chạy và đóng quãng nghỉ ngay sau giây hết giờ: khi ấy lời báo vừa hiện phải còn đó.
        if UIApplication.shared.applicationState != .background { clearShown() }
        return
      }
      guard await allowed(center), !Task.isCancelled else { return }
      let left = Double(alert.at.millis - SystemWallClock().nowMillis().millis) / 1000
      guard left > 0 else { return }
      let content = UNMutableNotificationContent()
      content.title = String(localized: "rest.over.title")
      content.body = alert.target.map {
        String(localized: "rest.over.next \($0.exerciseName) \($0.setNumber) \($0.totalSets)")
      } ?? String(localized: "rest.over.body")
      content.sound = .default
      // Cùng `id` thì yêu cầu mới thay yêu cầu cũ.
      try? await center.add(
        UNNotificationRequest(
          identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
    }
  }

  /// Đã quay lại app: lời báo cũ không còn việc gì ở trung tâm thông báo.
  static func clearShown() {
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
  }

  /// Người dùng đã từ chối thông báo ở hệ thống: chỉ Cài đặt của máy mới mở lại được.
  static func denied() async -> Bool {
    await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
  }

  /// Hỏi quyền đúng lúc nó có nghĩa: quãng nghỉ đầu tiên. Hệ thống chỉ hỏi một lần. UI test không hỏi.
  private static func allowed(_ center: UNUserNotificationCenter) async -> Bool {
    switch await center.notificationSettings().authorizationStatus {
    case .authorized, .provisional, .ephemeral: return true
    case .notDetermined:
      guard !AppServices.uiTest || ProcessInfo.processInfo.environment["ASCND_DEBUG_REST_ALERT"] != nil else { return false }
      return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    default: return false
    }
  }
}

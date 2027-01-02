import ASCNDCore
import BackgroundTasks
import Foundation
import SwiftUI
import UserNotifications

/// "Minh just started training": a local notification, once per workout. With the app open it comes within a minute; with
/// the app closed it depends on when iOS grants a background refresh, because there is no push server yet.
///
/// Báo bạn tập vừa bắt đầu. App đóng thì lúc nào iOS cho chạy nền mới biết (có thể trễ hay lỡ); báo tức thì cần máy chủ
/// push, mục "đầu tư" của sổ hạn chế.
enum BuddyAlerts {
  static let taskId = "com.ascnd.fitnessos.buddy-refresh"
  static let prefix = "ascnd-buddy-"
  @MainActor static weak var services: AppServices?
  /// Còn ai để chờ không: không có bạn tập nào bật báo thì không xin iOS chạy nền.
  private static let wantedKey = "ascnd.buddy.background"

  @MainActor static func noteWanted(_ on: Bool) { UserDefaults.standard.set(on, forKey: wantedKey) }

  static func schedule() {
    guard UserDefaults.standard.bool(forKey: wantedKey) else { return }
    let request = BGAppRefreshTaskRequest(identifier: taskId)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
    try? BGTaskScheduler.shared.submit(request)
  }

  @MainActor static func runInBackground() async {
    schedule()
    guard let services else { return }
    if services.session.session == nil { await services.session.start() }
    guard let userId = services.session.session?.userId, let book = services.makeBuddies(userId: userId) else { return }
    var started: [Buddy] = []
    book.onStarted = { started.append($0) }
    await book.refresh()
    for b in started { await add(b) }
  }

  @MainActor static func post(_ b: Buddy) { Task { await add(b) } }

  private static func add(_ b: Buddy) async {
    guard let live = b.live else { return }
    let center = UNUserNotificationCenter.current()
    let status = await center.notificationSettings().authorizationStatus
    guard status == .authorized || status == .provisional || status == .ephemeral else { return }
    let content = UNMutableNotificationContent()
    content.title = String(localized: "buddy.notify.title \(b.shownName)")
    content.body = live.workout.isEmpty ? live.exercise : "\(live.workout) · \(live.exercise)"
    content.sound = .default
    content.threadIdentifier = "buddy"
    try? await center.add(UNNotificationRequest(identifier: prefix + b.id, content: content, trigger: nil))
  }

  /// Hỏi quyền đúng lúc có nghĩa: vừa có bạn tập đầu tiên.
  @MainActor static func askPermission() async {
    guard !AppServices.uiTest else { return }
    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
  }
}

/// Keeps the buddy list fresh while the app is open, and sends my workout after each set. Draws nothing.
///
/// Một view riêng để tiến độ buổi tập đổi không làm vẽ lại gốc của app.
struct BuddySync: View {
  let flow: WorkoutFlow
  let book: BuddyBook
  @Environment(AppServices.self) private var services
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    let status = flow.session.flatMap { BuddyStatus($0) }
    Color.clear
      // load-task: vòng hỏi lại đều đặn, phải dừng khi app rời màn.
      .task(id: scenePhase) {
        guard scenePhase == .active else { return }
        while !Task.isCancelled {
          await book.refresh()
          if book.phase == .unavailable { return }
          BuddyAlerts.noteWanted(book.buddies.contains(where: \.notify))
          // Đang tập cùng nhau thì hỏi dày; chưa có bạn nào thì hiếm khi.
          let wait = services.workoutOnScreen || !book.training.isEmpty ? 15 : book.buddies.isEmpty ? 300 : 60
          try? await Task.sleep(for: .seconds(wait))
        }
      }
      // Chờ một nhịp: đang gõ số thì không gửi từng phím.
      .task(id: status) {
        try? await Task.sleep(for: .milliseconds(1200))
        guard !Task.isCancelled else { return }
        await book.publish(status)
      }
      .accessibilityHidden(true)
  }
}

extension Buddy {
  /// Chưa đặt tên thì gọi là "Bạn tập".
  var shownName: String { name.isEmpty ? String(localized: "duo.partner") : name }
}

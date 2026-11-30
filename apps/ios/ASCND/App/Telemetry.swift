import ASCNDCore
import Foundation
import PostHog
import Sentry

/// Đo lường (15/10, chủ dự án: Sentry + PostHog — "người dùng bỏ app ở đâu").
///
/// - Sentry: crash và lỗi. PostHog: phễu (onboarding → bữa đầu → buổi tập đầu) và
///   tỉ lệ quay lại.
/// - TẮT HẲN khi chưa có khoá: `ASCND_SENTRY_DSN` / `ASCND_POSTHOG_KEY` trống trong
///   `Config/Backend.xcconfig`; khoá thật nằm ở `Backend.local.xcconfig` (không commit)
///   hoặc biến của CI. Không khoá → không SDK nào khởi động, không gửi gì.
/// - Không PII: không email / tên; người dùng gắn bằng mã tài khoản (UUID). Không gửi
///   số liệu sức khoẻ (cân, giấc ngủ, nhịp tim, kcal) — sự kiện chỉ nói "đã làm gì".
///   Không ghi lại phiên (session replay), không tự chụp màn.
/// - Lọc trước khi gửi (AUD-74): `beforeSend` của Sentry và `capture` đều qua
///   `TelemetryScrubber` — khoá lạ thì bỏ, giá trị lạ thì thành "redacted".
///   Danh sách cho phép dựng từ các chỗ gọi ở tip; thêm khoá mới thì thêm vào
///   bộ lọc trước, kèm test.
@MainActor
enum Telemetry {
  /// Danh sách sự kiện CỐ ĐỊNH — thêm sự kiện là thêm một case, không gửi chuỗi tự do.
  enum Event: String {
    case appOpened = "app_opened"
    case onboardingCompleted = "onboarding_completed"
    case healthConnected = "health_connected"
    case mealLogged = "meal_logged"
    case workoutLogged = "workout_logged"
    case workoutCompleted = "workout_completed"
    case quickLogOpened = "quick_log_opened"
    case quickLogPick = "quick_log_pick"
    case eatAgainUsed = "eat_again_used"
    case eatLikeYesterday = "eat_like_yesterday"
    case dayLogged = "day_logged"
    case startCardAction = "start_card_action"
    /// Koa Coach trả lời bằng câu mẫu (không gọi AI) — đo tỉ lệ để chỉnh bộ lọc.
    case coachQuickReply = "coach_quick_reply"
    // Koa — tập vì Koa (#527 đợt 1–2). Không mang số liệu sức khoẻ.
    case gainsEarned = "gains_earned"
    case koaRankUp = "koa_rank_up"
    case questClaimed = "quest_claimed"
    case comebackShown = "comeback_shown"
    case comebackSession = "comeback_session"
    case notificationOpened = "notification_opened"
    // Phòng Koa (01/11): có ai ghé phòng không. Lượt ở phòng gửi theo khoảng, xem `KoaRoomVisit`.
    case koaRoomOpened = "koa_room_opened"
    case koaRoomLeft = "koa_room_left"
    case koaItemBought = "koa_item_bought"
    case koaRoomCleaned = "koa_room_cleaned"
    // Đợt 3 — kích hoạt.
    case scheduleCreated = "schedule_created"
    case firstSessionStarted = "first_session_started"
    case firstSessionCompleted = "first_session_completed"
    // Koa Ecosystem (#793): tương tác Koa có ý nghĩa (`docs/KOA_ECOSYSTEM.md` §5), thuộc tính ở `KoaAnalytics`.
    case koaMomentShown = "koa_moment_shown"
    case journeyOpened = "journey_opened"
    case rhythmViewed = "rhythm_viewed"
    case pauseStarted = "pause_started"
    case pauseEndedEarly = "pause_ended_early"
    // Dời lịch thông minh (29/11): buổi bù được nhận / từ chối. Không thuộc tính.
    case reflowAccepted = "reflow_accepted"
    case reflowDeclined = "reflow_declined"
    // Thí nghiệm có chủ đích (E1, 30/11): bắt đầu. Không thuộc tính, không gửi cặp nào (dữ liệu sức khoẻ).
    case koaTrialStarted = "koa_trial_started"
  }

  private static var analytics = false
  /// Nhãn thí nghiệm của người đang đăng nhập (`Experiments.label`); `nil` = không thí nghiệm nào chạy.
  private static var experimentLabel: String?
  private static let firstOpenKey = "telemetry.firstOpen"

  static var build: String {
    #if DEBUG
      "debug"
    #else
      "release"
    #endif
  }

  /// Khởi động khi có khoá; gọi một lần lúc mở app.
  static func start(bundle: Bundle = .main) {
    let info = bundle.infoDictionary ?? [:]
    if let dsn = configured(info["ASCNDSentryDSN"]) {
      SentrySDK.start { o in
        o.dsn = dsn
        o.environment = build
        o.sendDefaultPii = false
        o.tracesSampleRate = 0.2
        // Chốt chặn cuối trước khi sự kiện rời máy (AUD-74): tag/extra chỉ
        // giữ khoá đo lường đã biết, người dùng chỉ giữ mã tài khoản (UUID),
        // tin nhắn và breadcrumb thì che email + bỏ query/fragment của URL.
        // Ngoại lệ / stack trace / ngữ cảnh thiết bị / request do SDK quản lý,
        // không mang dữ liệu app — giữ nguyên để sửa crash. Không có
        // `beforeBreadcrumb` riêng: breadcrumb chỉ rời máy trong sự kiện, nên
        // một chốt chặn ở đây là đủ.
        o.beforeSend = { event in
          event.tags = TelemetryScrubber.scrubbedTags(event.tags)
          event.extra = TelemetryScrubber.scrubbedExtra(event.extra)
          if let user = event.user {
            event.user = user.userId.flatMap { TelemetryScrubber.isAccountId($0) ? User(userId: $0) : nil }
          }
          if let message = event.message {
            let scrubbed = TelemetryScrubber.scrubbedText(message.formatted)
            if scrubbed != message.formatted {
              // `formatted` chỉ đọc — dựng lại tin nhắn với cả mẫu và tham số đã lọc.
              let replacement = SentryMessage(formatted: scrubbed)
              replacement.message = message.message.map(TelemetryScrubber.scrubbedText)
              replacement.params = message.params?.map(TelemetryScrubber.scrubbedText)
              event.message = replacement
            }
          }
          if let crumbs = event.breadcrumbs {
            for crumb in crumbs {
              if let text = crumb.message { crumb.message = TelemetryScrubber.scrubbedText(text) }
              if let data = crumb.data { crumb.data = TelemetryScrubber.scrubbedBreadcrumbData(data) }
            }
          }
          return event
        }
      }
      #if DEBUG
        // Kiểm tra cấu hình: chạy bản Debug với ASCND_TELEMETRY_TEST=1 → một tin lên Sentry.
        if ProcessInfo.processInfo.environment["ASCND_TELEMETRY_TEST"] == "1" {
          SentrySDK.capture(message: "ASCND: kiểm tra Sentry (debug)")
        }
      #endif
    }
    if let key = configured(info["ASCNDPostHogKey"]), let host = configured(info["ASCNDPostHogHost"]) {
      let config = PostHogConfig(projectToken: key, host: host)
      config.captureScreenViews = false
      config.captureApplicationLifecycleEvents = false
      config.sessionReplay = false
      PostHogSDK.shared.setup(config)
      PostHogSDK.shared.register(["build": build])
      analytics = true
    }
  }

  /// Giá trị Info.plist dùng được: không trống, không còn là biến chưa thay, không chỉ
  /// là "https://" (xcconfig ghép `https://$(…)` khi biến trống).
  static func configured(_ v: Any?) -> String? {
    guard let s = (v as? String)?.trimmingCharacters(in: .whitespaces), !s.isEmpty,
      !s.contains("$("), s != "https://"
    else { return nil }
    return s
  }

  /// Phiên đổi: gắn / bỏ mã tài khoản (UUID — không email).
  static func setUser(_ userId: String?) {
    experimentLabel = Experiments.label(userId: userId)
    if let userId {
      SentrySDK.setUser(User(userId: userId))
      if analytics { PostHogSDK.shared.identify(userId) }
    } else {
      SentrySDK.setUser(nil)
      if analytics { PostHogSDK.shared.reset() }
    }
  }

  /// Sự cố của hàng đợi đồng bộ → Sentry (round 3, R2-OPS-03). Thông điệp CỐ ĐỊNH
  /// theo loại sự cố (để Sentry gom nhóm), chi tiết ở tag; không payload, không PII.
  static func report(_ incident: SyncWorker.Incident) {
    guard SentrySDK.isEnabled else { return }
    switch incident {
    case .dead(let kind, let reason, let code):
      SentrySDK.capture(message: "sync.dead") { scope in
        scope.setLevel(.error)
        scope.setTag(value: kind, key: "sync.kind")
        scope.setTag(value: reason.rawValue, key: "sync.reason")
        scope.setTag(value: code ?? "none", key: "sync.code")
      }
    case .localWrite(let stage):
      SentrySDK.capture(message: "sync.local_write") { scope in
        scope.setLevel(.error)
        scope.setTag(value: stage, key: "sync.stage")
      }
    case .undecodable(let count):
      // Hàng trên đĩa bản app này không đọc được (R2-SYNC-02): chỉ số lượng,
      // không id hàng, không payload. Mức cảnh báo — hàng không mất, chỉ chờ
      // bản đọc được nó.
      SentrySDK.capture(message: "sync.undecodable") { scope in
        scope.setLevel(.warning)
        scope.setExtra(value: count, key: "undecodable_rows")
      }
    }
  }

  /// Dựng lại `daily_logs` sau một lượt gửi hỏng (AUD-50): số ngày hỏng trên
  /// số entry lượt ấy đã gửi. Một lượt có nhiều loại entry nên không gắn một
  /// loại nào — tag `sync.kind` là `drain`.
  static func reportRebuild(failedDays: Int, entries: Int) {
    guard SentrySDK.isEnabled else { return }
    SentrySDK.capture(message: "sync.rebuild_failed") { scope in
      scope.setLevel(.warning)
      scope.setTag(value: "drain", key: "sync.kind")
      scope.setExtra(value: failedDays, key: "failed_days")
      scope.setExtra(value: entries, key: "entries")
    }
  }

  /// Đẩy tạm nghỉ Koa lên server hỏng (R2-SYNC-05): trước đây `catch {}` nuốt
  /// lặng — đội không bao giờ biết máy người dùng không đẩy được. Cờ chờ /
  /// ảnh đã gửi giữ nguyên nên lần đồng bộ sau gửi bù; sự kiện này chỉ để đội
  /// thấy. `stage`: `pause` (đợt đang có) hay `pause_log` (sổ các đợt).
  static func reportKoaPausePush(stage: String) {
    guard SentrySDK.isEnabled else { return }
    SentrySDK.capture(message: "sync.koa_pause_push_failed") { scope in
      scope.setLevel(.warning)
      scope.setTag(value: stage, key: "sync.stage")
    }
  }

  static func capture(_ event: Event, _ props: [String: String] = [:]) {
    guard analytics else { return }
    // Mọi chỗ gọi đều qua đây: khoá lạ / giá trị lạ bị lọc trước khi gửi (AUD-74). Nhóm thí nghiệm
    // (nếu có) đi kèm mọi sự kiện, để mọi chỉ số đều tách được theo nhóm.
    var props = props
    if let experimentLabel { props["exp"] = experimentLabel }
    PostHogSDK.shared.capture(event.rawValue, properties: TelemetryScrubber.scrubbedProperties(props))
  }

  /// Gửi một lần cho mỗi `key` của tài khoản, cả qua nhiều lần mở app (`TelemetryLedger` trong
  /// UserDefaults). Tắt đo lường thì không gửi và không ghi gì.
  static func once(_ event: Event, key: String, userId: String, _ props: [String: String] = [:]) {
    guard analytics else { return }
    let storeKey = "telemetry.once.\(userId)"
    let d = UserDefaults.standard
    var ledger = d.data(forKey: storeKey).flatMap { try? JSONDecoder().decode(TelemetryLedger.self, from: $0) }
      ?? TelemetryLedger()
    guard ledger.insert("\(event.rawValue):\(key)") else { return }
    if let data = try? JSONEncoder().encode(ledger) { d.set(data, forKey: storeKey) }
    capture(event, props)
  }

  /// Mỗi lần app ra tiền cảnh: kèm số ngày kể từ lần mở đầu tiên (ngày 1 / ngày 7…).
  static func appOpened(now: Date = Date()) {
    let d = UserDefaults.standard
    if d.object(forKey: firstOpenKey) == nil { d.set(now.timeIntervalSince1970, forKey: firstOpenKey) }
    let first = Date(timeIntervalSince1970: d.double(forKey: firstOpenKey))
    let days = Calendar.current.dateComponents([.day], from: first, to: now).day ?? 0
    capture(.appOpened, ["days_since_first_open": String(days)])
  }
}

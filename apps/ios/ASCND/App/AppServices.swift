import ASCNDBackend
import ASCNDCore
import ASCNDStore
import Foundation
import Network
import Observation
import UserNotifications
import WidgetKit

/// Gốc lắp ráp của app: nơi DUY NHẤT dựng các mảnh thật và nối chúng với nhau.
///
///     màn tập ─▶ WorkoutSessionController ─▶ GRDBWorkoutStore ┐
///                                                              ├─ ascnd.sqlite (một tệp,
///     SyncWorker ◀─ OutboxStore ◀──────────────────────────────┘  một transaction khi chốt)
///         │
///         └─▶ SupabaseRemoteWriter ─▶ workout_sessions
///
/// Mọi thứ khác nhận các mảnh này qua `environment`, không tự dựng.
@MainActor
@Observable
final class AppServices {
  let session: SessionStore
  /// Quyền gửi dữ liệu cho AI của Google (27/12): mọi lời gọi AI đi qua `consenting(_:)`.
  let aiConsent: AIConsentController
  /// Cầu sang Apple Watch. Không thuộc đồ thị quan sát của màn — chỉ đẩy ảnh buổi tập.
  @ObservationIgnored let watch = WatchPhoneBridge()
  /// Trạng thái luồng xoá tài khoản (hỏi lại → đăng nhập lại → xoá → kết quả). Sống ở đây,
  /// không ở `@State` của Cài đặt: trang Cài đặt bị dựng lại khi một hộp thoại hiện lên
  /// (đo 28/11), và state của nó mất theo — nút "Xoá vĩnh viễn" không mở được gì.
  @ObservationIgnored let accountDeletionFlow = AccountDeletionFlow()
  /// Cài đặt của app (#426): ngôn ngữ, theme, đơn vị nước theo MÁY; linh vật
  /// theo tài khoản. Sống suốt đời app — đăng xuất chỉ xoá phần theo tài khoản.
  let preferences: AppPreferences
  /// Nhắc nhở (#427): cài đặt theo tài khoản + lịch thông báo cục bộ. Một bản
  /// cho cả app — màn Nhắc nhở và Hôm nay dùng chung (RN từng có hai bản ghi
  /// đè lịch của nhau).
  let reminders: ReminderCenter
  /// Giờ hay làm từng nhiệm vụ, trên máy (`personal-model.ts` `hours`, #527
  /// A-NEXT-7 · S1). Nguồn ghi (tự nhận nhiệm vụ) là S2 của Mascot; màn Nhắc
  /// nhở đọc `habit(.workout, userId:)` ở S3.
  let habitHours = HabitHours(store: UserDefaultsStore())
  /// Bộ quan sát nhiệm vụ ngày của tài khoản đang đăng nhập (#527 A-NEXT-7,
  /// cấp app): phiên (`RootGate`) và phòng linh vật dùng CHUNG một bản.
  @ObservationIgnored private var questObserverCache: QuestObserver?
  /// Phần thưởng vừa tự về (Koa đợt 1): Hôm nay đọc lại ví và — nếu app thấy việc
  /// vừa xong — cho Koa mừng rỡ với "+N" bay lên.
  private(set) var koaReward: KoaReward?

  struct KoaReward: Equatable {
    let id: Int
    let userId: String
    let amount: Int
    /// Bước chuyển app thấy tận mắt (không phải việc đã xong lúc app đóng).
    let seen: Bool
    /// Nhiệm vụ vừa nhận; `nil` = thưởng chuỗi.
    var quest: MascotRules.Quest?
    /// Xong hết việc của ngày (Koa ló lên luôn được hiện).
    var allDone = false
    /// Thưởng không phải nhiệm vụ ngày: "overload", "explore", `KoaWeek.key`, "streak" — mỗi loại một câu (22/12;
    /// trước đây mọi loại đều nói "Hôm nay đã vào chuỗi!").
    var source = "streak"
  }

  /// Đồ Koa đang mặc (khoá `mascot_inventory`), do Hôm nay ghi khi tủ đồ đọc xong
  /// / đổi — để Koa ló lên ở tab khác mặc đúng đồ (đợt 2A).
  var koaEquipped: [String] = []
  /// Hạng vóc dáng (Gains, 0…5) của người đang dùng — Koa của chính họ ở mọi màn
  /// mang vóc dáng ấy (#527 đợt 1: vóc dáng theo tập, không theo cấp). Hôm nay ghi.
  var koaBuild = 0
  /// Màn tập, cảnh xong buổi hay màn tổng kết đang phủ kín app: thẻ ăn mừng và Koa ló lên nằm bên dưới,
  /// không ai thấy, nên chờ tới khi màn này đóng (22/12, đề xuất Koa 3.3).
  var workoutOnScreen = false
  /// Hạng mà cảnh xong buổi vừa kể; thẻ lên hạng không kể lại.
  var koaRankTold: Int?
  /// Lịch sử tập đã đọc cho Gains — màn kết thúc buổi tập tính trước phần cộng.
  struct GainsHistory {
    let days: [KoaGains.Day]
    let week: KoaGains.Week
    /// Ngày có ghi bữa / nước / giấc ngủ, cho mốc ghi đều của Hành trình (10/11). Đọc hỏng thì trống:
    /// mốc ghi tạm vắng tới lần đọc sau, mốc tập không đổi.
    var logged: Set<LocalDate> = []
    /// Cùng các ngày ấy, kèm ghi những gì: cho Nhịp ghi 30 ngày của Hành trình (12/11).
    var logKinds: [LocalDate: Set<KoaLogDaysSync.Kind>] = [:]
  }
  var koaGainsHistory: GainsHistory?
  /// Kỷ lục từng ngày cho kệ cúp phòng Koa (#792), tính lại từ set đã lưu. Gắn userId; `basis` là
  /// số ngày tập của lịch sử Gains lúc đọc: lịch sử đổi (buổi mới, buổi bị xoá) thì đọc lại.
  var koaShelfRecords: (userId: String, basis: Int, records: [LocalDate: PersonalRecord])?
  /// Bụi phòng Koa (#527 phần 5) — gắn userId để phiên khác không dùng nhầm.
  var koaDust: (userId: String, state: KoaDust.State)?
  /// Đồ hỏng trong phòng Koa (`KoaBreakage`, cảnh A duyệt 06/11).
  var koaBreakage: (userId: String, outcome: KoaBreakage.Outcome)?
  /// Gains hiện tại (đợt 2): trạng thái của Koa và lời nhắc ngày lỡ. Gắn userId để
  /// phiên khác không dùng nhầm.
  var koaGainsNow: (userId: String, state: KoaGains.State, week: KoaGains.Week)?
  /// "Hỏi Koa" ở Hôm nay (GĐ3): tăng lên → thanh tab mở Tiến bộ và màn chat của
  /// phiên (một cuộc trò chuyện, như nút Koa ở Ghi nhanh).
  var coachRequest = 0
  /// Buổi tập theo lịch hôm nay (Kiệt 22/10: mọi nút "ghi buổi tập" đồng nhất với
  /// lịch): tăng lên → thanh tab sang Tập luyện và mở buổi hôm nay.
  var sessionRequest = 0
  /// Giờ buổi tập gần nhất — Koa "pump" 2 giờ sau đó.
  var koaLastSessionAt: EpochMillis?
  /// Một buổi vừa chốt trên máy này: Koa "pump" ngay, không chờ server nhận buổi (1.4, 22/12).
  var koaFinishedAt: (userId: String, at: EpochMillis)?
  /// Giờ tập của hôm nay do Hôm nay đọc được (`TrainingClock`): giờ đặt trong lịch tuần, giờ quen của đúng thứ này.
  var koaTrainingHours: (userId: String, date: LocalDate, planned: Double?, weekday: Double?)?

  /// The one training clock (2.3): Koa's face, the "next thing", the widget and Today's tile order all ask here.
  /// Một đồng hồ tập cho Koa, "việc kế tiếp", widget và thứ tự thẻ.
  func trainingClock(userId: String, today: LocalDate) -> ReminderClock {
    let hours = koaTrainingHours.flatMap { $0.userId == userId && $0.date == today ? $0 : nil }
    return TrainingClock.clock(
      planned: hours?.planned, cue: trainingCue(userId: userId)?.clock, weekday: hours?.weekday,
      habit: habitHours.habit(.workout, userId: userId))
  }

  /// Buổi gần nhất: hàng của server hoặc buổi vừa chốt trên máy, lấy cái mới hơn.
  func koaLastSession(userId: String) -> EpochMillis? {
    let local = koaFinishedAt.flatMap { $0.userId == userId ? $0.at : nil }
    guard let server = koaLastSessionAt else { return local }
    return local.map { $0.millis > server.millis ? $0 : server } ?? server
  }

  // MARK: - Lần mở app (1.9: "Mình nhớ bạn" chỉ khi vắng thật)

  private static func visitsKey(_ userId: String) -> String { "koa.visits.\(userId)" }

  private func koaVisits(userId: String) -> KoaVisits {
    UserDefaults.standard.data(forKey: Self.visitsKey(userId)).flatMap { try? JSONDecoder().decode(KoaVisits.self, from: $0) }
      ?? KoaVisits()
  }

  func noteKoaVisit(userId: String, today: LocalDate) {
    let old = koaVisits(userId: userId)
    var v = old
    v.opened(on: today)
    guard v != old, let data = try? JSONEncoder().encode(v) else { return }
    UserDefaults.standard.set(data, forKey: Self.visitsKey(userId))
  }

  /// Số ngày vắng app, chỉ khác 0 trong ngày quay lại.
  func koaAwayDays(userId: String, today: LocalDate) -> Int { koaVisits(userId: userId).away(on: today) }

  /// Việc chính của hôm nay (Daily Plan, GĐ1) — Today dựng, widget và lời nhắc
  /// đọc CÙNG kết quả. Gắn người + ngày để phiên / ngày khác không dùng nhầm.
  var dailyPlan: (userId: String, date: LocalDate, result: DailyPlan.Result)?
  /// Today's shared training interpretation (`TrainingCaution`, D3) for the same user / day as `dailyPlan`:
  /// reminders and Koa's week card read it instead of re-reading illness.
  var trainingCaution: (userId: String, date: LocalDate, caution: TrainingCaution)?

  func trainingCaution(userId: String, today: LocalDate) -> TrainingCaution? {
    guard let c = trainingCaution, c.userId == userId, c.date == today else { return nil }
    return c.caution
  }
  /// Widget Koa (đợt 2C): ảnh + câu của Koa ở Hôm nay ra màn hình chính.
  @ObservationIgnored let koaWidget = KoaWidgetPublisher()
  /// Chuỗi ngày của tài khoản đang mở (phòng Koa của Hôm nay ghi) — cho nhắc chuỗi
  /// của Koa (đợt 2B). `nil` = chưa đọc.
  var koaStreak: (userId: String, value: Streak.Value)?

  /// Nút "+1 ly" trên widget Koa (đợt 2C): ghi qua CÙNG sổ nước + hàng đợi như
  /// nút trong app, rồi gửi, đọc lại nhiệm vụ (xu tự về) và vẽ lại widget. Chạy cả
  /// khi hệ thống mở app ở nền chỉ để chạy intent — phiên có thể chưa đọc.
  func addWaterFromWidget() async -> Bool {
    if case .loading = session.phase { await session.start() }
    guard let userId = session.session?.userId, let book = makeWaterBook(userId: userId) else { return false }
    defer { book.close() }
    let glass = Water.stepMl(preferences.volumeUnit)
    do {
      _ = try await book.add(amountMl: glass, online: sync.online)
    } catch {
      return false
    }
    WidgetDataStore().markKoaWaterLogged(
      today: LocalDate(SystemWallClock().nowMillis(), in: .current), addedMl: glass)
    WidgetCenter.shared.reloadTimelines(ofKind: KoaWidgetPublisher.kind)
    sync.kick()
    Task {
      await sync.settle()
      await questObserver(userId: userId)?.refresh()
    }
    return true
  }

  /// Một lần thưởng tự về (nhiệm vụ hay chuỗi) — mã tăng dần để `onChange` bắt.
  func noteKoaReward(
    userId: String, amount: Int, seen: Bool, quest: MascotRules.Quest? = nil, allDone: Bool = false,
    source: String = "streak"
  ) {
    koaReward = KoaReward(
      id: (koaReward?.id ?? 0) + 1, userId: userId, amount: amount, seen: seen, quest: quest, allDone: allDone,
      source: source)
    Telemetry.capture(.questClaimed, ["quest": quest?.rawValue ?? source])
  }
  /// Số lần cân ONLINE đã được server xác nhận trong lần chạy app này — nhịp
  /// để kế hoạch nhắc nhở đọc lại `weight_logs` ngay (`invalidateQueries` của
  /// `useLogWeight`). Xếp hàng / lỗi không tăng; bữa ăn đi qua outbox nên đã
  /// có nhịp riêng (`sync.pendingCount` giảm ngay khi server nhận từng bản ghi; `daily_logs` dựng
  /// lại cuối lượt gửi — ai đọc `daily_logs` thì đợi `sync.settle(atMost:)` trước, 13/12).
  private(set) var weightSaved = 0
  /// Nhật ký vừa sửa / xoá / hoàn tác món và server đã nhận + `daily_logs` của
  /// ngày ấy đã dựng lại (#527 A-NEXT-6). `seq` để hai lần cùng ngày vẫn là
  /// hai nhịp.
  private(set) var mealDiaryRebuilt: DayPulse?
  struct DayPulse: Equatable {
    let day: LocalDate
    let seq: Int
  }
  @ObservationIgnored private let reminderPresenter = ReminderPresenter()
  let sync: SyncWorker
  /// Lắc máy / Cài đặt → form góp ý (Kiệt 13/12).
  let feedback = FeedbackCenter()
  /// StoreKit (must-do #2, 17/11): lớp duy nhất chạm App Store. Một instance
  /// cho cả app để luồng nghe giao dịch nền sống suốt phiên.
  @ObservationIgnored private let storeKit = StoreKitClient()
  /// Luồng nghe giao dịch nền đã chạy chưa — chỉ chạy một lần mỗi lần mở app.
  private var observingTransactions = false
  /// Hai widget màn hình chính (#66): dữ liệu thật, xoá khi phiên kết thúc.
  @ObservationIgnored let widgets: WidgetRefresher
  /// Apple Health (#66): đồng bộ vào server, ghi ngược buổi ghi tay.
  @ObservationIgnored let health: HealthSyncCoordinator
  /// Trạng thái mạng ba nhánh (#527 · 1.11, `net-status.ts`): dải báo ở gốc app.
  let net = NetStatusMonitor()
  /// Hàng đợi ăn mừng (#527, `celebration-queue.ts`): huy chương vừa trao,
  /// thử thách vừa xong — gốc Hôm nay hiện từng cái một; đăng xuất thì bỏ hết.
  let celebrations = CelebrationQueue()
  /// Lớp Trạng thái (#161, `state-write.ts`): cờ "chỉ giá trị cuối có nghĩa"
  /// — "đã uống hôm nay" của thực phẩm bổ sung. Ý chờ gửi lưu xuống đĩa
  /// (AUD-29): mở app lại thì ý vẫn còn, màn của chủ nó nhận lại rồi gửi khi
  /// có mạng; đăng xuất thì bỏ cả trên đĩa.
  let stateWriter = StateWriter(environment: .init(online: { false }, isOffline: { NetworkFailure.isOffline($0) }))
  /// Đường mạng + phép dò internet của NetInfo (#530) — nuôi `net` và vòng sync.
  @ObservationIgnored private(set) var network: NetworkObserver!
  @ObservationIgnored let workouts: GRDBWorkoutStore
  /// Hàng đợi trên đĩa — vòng sync gửi từ đây; lệnh sửa kế hoạch (#401) ghi
  /// vào đây và Today đọc lại phần chưa gửi.
  @ObservationIgnored let outbox: OutboxStore
  /// Ý chờ gửi của lớp Trạng thái trên đĩa (AUD-29) — `stateWriter` ghi qua đây.
  @ObservationIgnored let stateIntents: StateIntentStore
  /// Kế hoạch tuần + template thật, local-first (#270).
  @ObservationIgnored let templates: TodayRepository
  @ObservationIgnored let history: any TrainingHistory
  @ObservationIgnored let recordHistory: any RecordHistory
  @ObservationIgnored let recordCache: any RecordBookCache
  @ObservationIgnored let performanceSource: any PerformanceSource
  @ObservationIgnored let performanceCache: any PerformanceCache
  @ObservationIgnored let historySource: any HistorySource
  @ObservationIgnored let historyCache: any HistoryCache
  @ObservationIgnored let insightCache: any InsightCache
  @ObservationIgnored let exerciseSource: any ExerciseSource
  @ObservationIgnored let exerciseCache: any ExerciseCache
  @ObservationIgnored let guideSource: any ExerciseGuideSource
  @ObservationIgnored let guideCache: any ExerciseGuideCache
  @ObservationIgnored let onboardingStatus: any OnboardingStatusSource
  @ObservationIgnored let onboardingWriter: any OnboardingWriter
  @ObservationIgnored let onboardingStore: any OnboardingStore
  @ObservationIgnored let profileSource: any ProfileSource
  @ObservationIgnored let profileWriter: any ProfileWriter
  @ObservationIgnored let profileCache: any ProfileCache
  /// Nước uống hôm nay + 7 ngày trên máy (#527 Phase 3).
  @ObservationIgnored let waterCache: any WaterCache
  /// Thực phẩm bổ sung trên máy (#527 Phase 3 · 3.9).
  @ObservationIgnored let supplementCache: any SupplementCache
  /// Thứ tự đóng / mở chốt tài khoản và dọn dữ liệu trên máy (#431, #455).
  @ObservationIgnored private let lifecycle: AccountLifecycle
  /// Supabase (nếu có cấu hình) và kho hàng chung — nguồn của các thẻ đọc
  /// thẳng server: sẵn sàng, sinh trắc học, huy chương, phòng linh vật (#527).
  @ObservationIgnored private let backend: Backend?
  @ObservationIgnored private let rows: SupabaseRowStore?
  /// Lỗi không mở được database / thiếu cấu hình — app vẫn mở, màn nói thật.
  private(set) var startupError: String?

  /// `var`: "Thử lại" thay monitor mới khi đường mạng kẹt (xem `retryNetwork`).
  @ObservationIgnored private var monitor = NWPathMonitor()

  init() {
    let backend: Backend?
    var problems: [String] = []
    // Chế độ UI test (Maestro, chỉ bản Debug — `UITestMode`): máy chủ giả trong app,
    // database trong bộ nhớ, phiên giả. Không bao giờ nói chuyện với Supabase.
    #if DEBUG
      let fake = UITestMode.isOn ? UITestMode.makeBackend() : nil
    #else
      let fake: Backend? = nil
    #endif
    if let fake {
      backend = fake
    } else {
      do {
        backend = Backend(config: try BackendConfig.fromMainBundle())
      } catch {
        backend = nil
        problems.append("backend: \(error)")
      }
    }

    let database: ASCNDDatabase
    do {
      database = fake != nil ? try ASCNDDatabase() : try ASCNDDatabase(path: try Self.databasePath())
    } catch {
      // Không mở được tệp thì vẫn chạy trong bộ nhớ: dữ liệu KHÔNG bền, và
      // `startupError` nói điều đó ra — không bao giờ giả vờ "đã lưu".
      problems.append("database: \(error)")
      // trong bộ nhớ: không có lý do thất bại ngoài hết RAM — như `try!` cũ, nói rõ lỗi
      do { database = try ASCNDDatabase() } catch { fatalError("in-memory database: \(error)") }
    }

    // Chưa ai đăng nhập cho tới khi phiên mở (`forgetOtherAccounts`).
    lifecycle = AccountLifecycle(database)
    lifecycle.launched()
    workouts = GRDBWorkoutStore(database)
    let outboxStore = OutboxStore(database)
    outbox = outboxStore
    let stateIntentStore = StateIntentStore(database)
    stateIntents = stateIntentStore
    // Chốt tài khoản còn đóng lúc này nên chưa nạp được ý nào — ý của phiên
    // nạp ở `forgetOtherAccounts`, sau khi chốt mở cho đúng người.
    stateWriter.attachPersistence(stateIntentStore)
    let templateCache = GRDBTemplateCache(database)
    templates = TodayRepository(
      source: backend.map { SupabaseTemplateSource(backend: $0) as any TemplateSource } ?? UnconfiguredTemplates(),
      cache: templateCache, edits: outboxStore)
    history = backend.map { SupabaseTrainingHistory(backend: $0) as any TrainingHistory } ?? UnconfiguredHistory()
    recordHistory = backend.map { SupabaseRecordHistory(backend: $0) as any RecordHistory } ?? UnconfiguredRecords()
    recordCache = GRDBRecordBookCache(database)
    performanceSource = backend.map { SupabasePerformanceSource(backend: $0) as any PerformanceSource } ?? UnconfiguredPerformance()
    performanceCache = GRDBPerformanceCache(database)
    historySource = backend.map { SupabaseHistorySource(backend: $0) as any HistorySource } ?? UnconfiguredHistorySource()
    historyCache = GRDBHistoryCache(database)
    insightCache = GRDBInsightCache(database)
    exerciseSource = backend.map { SupabaseExerciseSource(backend: $0) as any ExerciseSource } ?? UnconfiguredExercises()
    exerciseCache = GRDBExerciseCache(database)
    guideSource = backend.map { SupabaseExerciseGuideSource(backend: $0) as any ExerciseGuideSource } ?? UnconfiguredGuides()
    guideCache = GRDBExerciseGuideCache(database)
    onboardingStatus = backend.map { SupabaseOnboardingStatus(backend: $0) as any OnboardingStatusSource } ?? UnconfiguredOnboarding()
    onboardingWriter = backend.map { SupabaseOnboardingWriter(backend: $0) as any OnboardingWriter } ?? UnconfiguredOnboarding()
    onboardingStore = GRDBOnboardingStore(database)
    profileSource = backend.map { SupabaseProfileSource(backend: $0) as any ProfileSource } ?? UnconfiguredProfile()
    profileWriter = backend.map { SupabaseProfileWriter(backend: $0) as any ProfileWriter } ?? UnconfiguredProfile()
    profileCache = GRDBProfileCache(database)
    waterCache = GRDBWaterCache(database)
    supplementCache = GRDBSupplementCache(database)
    session = SessionStore(api: Self.uiTestAuth ?? backend.map { SupabaseAuthAPI(backend: $0) as any AuthAPI } ?? UnconfiguredAuth())
    aiConsent = AIConsentController { [session] in session.session?.userId }
    let rows = backend.map { SupabaseRowStore(backend: $0) }
    self.backend = backend
    self.rows = rows
    // Lịch tập (cache trên máy) cho widget "Buổi tập hôm nay": buổi có lịch chưa
    // tập, và buổi ngày mai (20/10).
    let planRepo = templates
    let widgets = WidgetRefresher(store: rows, plans: { await planRepo.cached(userId: $0) })
    KoaWidgetResetHook.reset = { [koaWidget] in koaWidget.reset() }
    self.widgets = widgets
    health = HealthSyncCoordinator(store: rows)
    let prefs = AppPreferences(store: UserDefaultsStore(), shownLanguage: Bundle.main.preferredLocalizations.first)
    preferences = prefs
    // Widget dùng cùng lựa chọn ngôn ngữ ngay từ lần mở app đầu (bản cài từ
    // trước PR này chưa có khoá trong App Group).
    // Ngôn ngữ theo iPhone (23/10). Widget dùng ĐÚNG ngôn ngữ app đang chạy: câu của
    // Koa / trạng thái trong dữ liệu widget do app viết bằng ngôn ngữ ấy, nên nhãn của
    // widget phải cùng ngôn ngữ (audit vòng 5: đặt ngôn ngữ riêng cho app thì widget
    // lẫn "TUẦN NÀY" với "Workout time!"). Thường thì đó cũng là ngôn ngữ máy.
    widgets.setLanguage(Bundle.main.preferredLocalizations.first)
    let reminderCenter = ReminderCenter(
      store: UserDefaultsStore(), scheduler: NotificationReminderScheduler(), copy: ReminderCopyTable.copy(prefs.lang))
    reminders = reminderCenter
    sync = SyncWorker(
      store: outboxStore,
      remote: backend.map { b -> any RemoteWriter in
        // Lượt gửi xong (AUD-50, R2-SYNC-04): dựng lại `daily_logs` của các
        // ngày phân biệt trong lượt (+ hôm nay, như `rebuildAfterReplay` của
        // RN #266), rồi làm mới widget (điểm sẵn sàng / buổi hôm nay vừa đổi)
        // — MỖI VIỆC MỘT LẦN mỗi lượt, không phải mỗi entry một lần. Lỗi dựng
        // lại không làm hỏng lượt gửi — ghi đã thành rồi. Lượt bị huỷ (đăng
        // xuất) hay app chết giữa lượt thì việc cuối lượt không chạy: ngày
        // tạm lệch, tự sửa ở lần ghi kế vào ngày ấy.
        let rows = SupabaseRowStore(backend: b)
        return SupabaseRemoteWriter(backend: b, afterDrain: { entries in
          let failed = await DailyLog.rebuildAfterWrites(entries, store: rows)
          if !failed.isEmpty {
            let sent = entries.count
            await MainActor.run { Telemetry.reportRebuild(failedDays: failed.count, entries: sent) }
          }
          await widgets.refresh()
        })
      } ?? UnconfiguredRemote(),
      online: false)
    startupError = problems.isEmpty ? nil : problems.joined(separator: "\n")
    // Bản ghi bị bỏ cuộc / ghi đĩa hỏng → Sentry (round 3, R2-OPS-03).
    sync.onIncident = { Telemetry.report($0) }
    stateWriter.environment.online = { [sync = self.sync] in sync.online }

    // Phiên kết thúc (nút Đăng xuất, token hết hạn, tài khoản bị xoá, hay đổi
    // thẳng sang tài khoản khác): mọi thứ của người vừa rời đi rời khỏi máy —
    // như `forgetPreviousAccount` của baseline (`use-auth.tsx:53`). MỘT closure,
    // chạy tuần tự, để thứ tự không phụ thuộc thứ tự đăng ký.
    let lifecycle = self.lifecycle
    session.onSignedOut {
      [weak self, sync = self.sync, weak session = self.session, celebrations = self.celebrations,
       habitHours = self.habitHours, stateWriter = self.stateWriter] in
      // Koa trong bộ nhớ của người vừa rời đi — TRƯỚC mọi `await`, để không xoá nhầm lượt đọc
      // của người mới khi đổi thẳng tài khoản.
      self?.forgetKoaSession()
      // Pháo hoa của người vừa rời đi không hiện cho người sau (`onUserScopedReset`).
      celebrations.clear()
      // Lượt AI + gói của người vừa rời đi không sang người sau (Phase 0-D).
      PlanAccess.shared.clearUserScoped()
      // Ý "đã uống" chưa gửi thuộc về người vừa rời đi (`onUserScopedReset`) —
      // bỏ cả trong bộ nhớ lẫn trên đĩa, trước khi chốt đóng.
      stateWriter.clear()
      // Người của phiên mới khi đổi thẳng tài khoản; `nil` khi đăng xuất.
      let next = session?.session?.userId
      // Đóng chốt TRƯỚC khi dọn: lượt làm mới / lượt ghi muộn của người vừa
      // rời đi về sau đó không ghi lại được gì lên đĩa (#431, #454). Rồi ĐỖ
      // hàng đợi chưa gửi — không xoá (round 3, AUD-06; #241 (b)): bản ghi chỉ
      // gửi khi chính chủ đăng nhập lại, không ai khác thấy. Điểm quay lại
      // `routine-day:*` cũng đỗ lại theo chủ như thế (R3-DATA-01): chính chủ
      // quay lại thì tập tiếp được; chỉ read model bị dọn — trừ của người
      // mới, có thể đã ghi trong lúc lượt dọn này nhường (#455).
      await lifecycle.sessionEnded(next: next) { @MainActor in
        _ = await sync.signOut()
      }
      // Widget màn hình chính không giữ số của người vừa rời đi (`clearWidgetData`).
      widgets.setUser(next)
      // Cài đặt theo tài khoản (linh vật); theo máy thì giữ (`DEVICE_KEYS`).
      prefs.clearUserScoped()
      // "Insight hôm nay" của người vừa rời đi (`clearPersistedCache` của RN).
      SmartNudgesDefaultsCache.clear()
      // Nhắc nhở: huỷ thông báo đang chờ của người vừa rời đi, xoá cài đặt /
      // chữ ký lịch / chốt giờ thông minh (`forgetPreviousAccount`).
      await reminderCenter.clearUserScoped()
      // Giờ thói quen của người vừa rời đi (`resetPersonalModel`).
      habitHours.clear()
      // Đổi thẳng tài khoản: người mới đã đăng nhập — vòng sync gửi hàng của
      // họ (`signOut` ở trên vừa đặt nó về nil).
      sync.setSignedInUser(next)
    }
    UNUserNotificationCenter.current().delegate = reminderPresenter
    ReminderPresenter.onOpened = { [weak reminderCenter] key in reminderCenter?.noteOpened(key) }
    MealNotification.register()
    reminderPresenter.logUsualMeal = { [weak self] in
      await self?.logUsualMeal().map { (names: $0.names, kcal: $0.kcal) }
    }
    reminderPresenter.openMealLog = { [weak self] in await self?.requestMealLog() }
    // Dò cả Google lẫn backend của app (23/10): mạng chặn Google không còn báo
    // "Ngoại tuyến" khi Supabase vẫn chạy. Thiếu cấu hình backend → chỉ Google.
    let prober: any ReachabilityProber =
      Self.uiTestProber ?? backend.map {
        FallbackReachabilityProber(
          primary: URLSessionReachabilityProber(), backup: BackendReachabilityProber(apiKey: $0.config.anonKey),
          backupConfig: BackendReachabilityProber.config(for: $0.config.url))
      } ?? URLSessionReachabilityProber()
    network = NetworkObserver(prober: prober, timers: TaskNetTimers()) {
      [weak self] connected, reachable in
      self?.applyNetwork(connected: connected, reachable: reachable)
    }
    startNetworkMonitor()
    // Đăng ký theo dõi Health ngay khi app chạy — kể cả khi iOS mở app trong nền
    // để giao dữ liệu mới (18/10).
    if !Self.uiTest { startHealthObserving() }
    // Widget "Buổi tập hôm nay" nói cùng câu với việc chính của Today (GĐ1).
    widgets.planStatus = { [weak self] userId in await self?.widgetPlanStatus(userId: userId) }
    widgets.week = { [weak self] userId in await self?.widgetWeek(userId: userId) }
  }

  /// App mở / quay lại tiền cảnh: đọc phiên, thử gửi hàng đợi. Dọn ngày cũ
  /// của người đang đăng nhập KHÔNG ở đây (#469): nó chạy khi phiên mở, cho
  /// đúng người (`forgetOtherAccounts`). Ngoại lệ: ngày đỗ quá hạn của người
  /// KHÁC thì dọn ở đây — chỉ hàng quá 14 ngày của chủ khác, không chạm dữ
  /// liệu của người của phiên vừa khôi phục (`pruneParkedStaleDays`).
  func start() async {
    await session.start()
    await refreshPlanAccess()
    startTransactionObserving()
    reconcilePurchases()
    // Ngoại lệ #469 (xem `AccountLifecycle.pruneParkedStaleDays`): chỉ ngày
    // đỗ quá hạn của chủ khác với phiên vừa khôi phục; không có phiên thì
    // dọn của mọi người — ngày trong cửa sổ 14 ngày không bao giờ bị chạm.
    await lifecycle.pruneParkedStaleDays(
      except: session.session?.userId, today: LocalDate(SystemWallClock().nowMillis(), in: .current))
    await reviveMissingColumnWrites()
    sync.kick()
    autoSyncHealth()
    await reminders.refreshPermission()
    await probeAI()
  }

  /// Buổi tập bị server từ chối chỉ vì thiếu cột của migration chưa áp (Kiệt 11/12: tạm nghỉ rồi
  /// vẫn ghi buổi, banner "không gửi được"): bản này gửi lại được không có cột ấy
  /// (`SupabaseRemoteWriter.undeployedColumns`), nên đưa chúng về hàng chờ một lần mỗi lần mở app.
  private func reviveMissingColumnWrites() async {
    // Chỉ của người đang đăng nhập — bản ghi đỗ lại của tài khoản khác
    // không ai được động vào. Hàng đợi có thể chưa nạp xong lúc này
    // (`dead` rỗng trong bộ nhớ): mở vòng gửi và đợi ngắn cho lượt nạp đầu.
    guard let userId = session.session?.userId else { return }
    sync.setSignedInUser(userId)
    await sync.settle(atMost: .seconds(1))
    let kinds: Set<String> = [WorkoutSessionRecord.outboxKind, WorkoutSessionRecord.revisionKind]
    // Đi ngược: mỗi `retryDead` về đầu làn, đi xuôi là đảo thứ tự gốc.
    for d in sync.outbox.dead(for: userId).reversed() where kinds.contains(d.entry.kind) {
      guard case .server(let code)? = d.failure, code == "PGRST204" || code == "42703" else { continue }
      _ = await sync.retryDead(id: d.entry.id)
    }
  }

  /// Edge function AI đã deploy chưa, theo từng function (17/11: trước đây một
  /// `Bool?` duy nhất dò chỉ `ai-coach` — coach sập thì mọi lối vào AI ẩn dù
  /// function của chính nó vẫn chạy). Mỗi lối vào chỉ nhìn cờ của function nó
  /// gọi (`isAIDeployed`); vắng = chưa biết / không có mạng → ẩn, như `false`.
  /// Server deploy xong → lần mở app / quay lại tiền cảnh sau tự hiện.
  private(set) var aiAvailability = AIFunctionAvailability()

  /// Function AI đã deploy (và đang khoẻ) thì lối vào của nó mới hiện đầy đủ.
  func isAIDeployed(_ fn: EdgeFunction.Name) -> Bool { aiAvailability.isDeployed(fn) }

  /// KOA-T08: chưa dò được / đang trục trặc → lối vào hiện giữ chỗ có lý do + dò lại.
  func aiState(_ fn: EdgeFunction.Name) -> AIFunctionAvailability.State { aiAvailability.state(fn) }

  /// Đang dò (để thẻ giữ chỗ hiện "đang kiểm tra…" thay vì nút).
  private(set) var aiProbing = false

  /// Một lượt hỏi gateway cho từng function, không đăng nhập: function có → 401
  /// (chưa chạy gì), không có → 404, đang hỏng → 5xx. Lỗi mạng: "chưa biết" (lối vào
  /// hiện giữ chỗ, chạm để dò lại). Chỉ dò function cần dò (`needsProbe`: chưa biết,
  /// hoặc kết luận đã cũ — KOA-T08); `force` dò lại mọi function chưa khoẻ (nút thử
  /// lại). Mỗi function: timeout 8 giây, thử lại ba lần cách 2 giây.
  func probeAI(force: Bool = false) async {
    // UI test: máy chủ giả trả lời edge function — lối vào AI hiện như khi đã deploy.
    if Self.uiTest, !Self.uiTestAIOffline {
      aiAvailability.markAllDeployed()
      return
    }
    let now = Date()
    let pending = AIFunctionAvailability.probed.filter {
      aiAvailability.needsProbe($0, now: now) || (force && !aiAvailability.isDeployed($0))
    }
    guard !pending.isEmpty, !aiProbing else { return }
    aiProbing = true
    defer { aiProbing = false }
    guard let base = Self.supabaseURL, let key = Self.supabaseKey, !Self.uiTestAIOffline else {
      // Không có cấu hình (hoặc UI test giả mất mạng): ghi "chưa biết" để lối vào giữ chỗ.
      if Self.uiTest { try? await Task.sleep(for: .milliseconds(600)) }
      for fn in pending { aiAvailability.record(fn, status: nil, at: Date()) }
      return
    }
    await withTaskGroup(of: (EdgeFunction.Name, Int?).self) { group in
      for fn in pending {
        group.addTask {
          var req = URLRequest(url: base.appendingPathComponent("functions/v1/\(fn.rawValue)"))
          req.httpMethod = "POST"
          req.timeoutInterval = 8
          req.setValue(key, forHTTPHeaderField: "apikey")
          req.setValue("application/json", forHTTPHeaderField: "Content-Type")
          req.httpBody = Data("{}".utf8)
          // Mở app lúc mạng chưa sẵn (16/10: dải "Offline" lúc khởi động) thì lần dò
          // đầu hỏng. Thử lại ba lần, cách 2 giây; quay lại tiền cảnh / mở chat / chạm
          // "thử lại" cũng dò lại.
          for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
            if let (_, resp) = try? await URLSession.shared.data(for: req), let http = resp as? HTTPURLResponse {
              return (fn, http.statusCode)
            }
          }
          return (fn, nil)
        }
      }
      for await (fn, status) in group {
        aiAvailability.record(fn, status: status, at: Date())
      }
    }
  }

  /// UI test + công tắc `Documents/uitest-ai-offline`: lượt dò AI coi như không tới
  /// được — để chụp thẻ "Hỏi Koa" giữ chỗ (KOA-T08).
  private static var uiTestAIOffline: Bool {
    #if DEBUG
      uiTest && (UITestMode.aiOffline || UITestMode.offline)
    #else
      false
    #endif
  }

  private static var supabaseURL: URL? {
    (Bundle.main.object(forInfoDictionaryKey: "ASCNDSupabaseURL") as? String).flatMap(URL.init(string:))
  }

  private static var supabaseKey: String? {
    (Bundle.main.object(forInfoDictionaryKey: "ASCNDSupabaseKey") as? String).flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Ngôn ngữ cho widget / Live Activity (App Group). "Theo máy" thì không
  /// ghi gì — widget tự theo máy, kể cả khi máy đổi ngôn ngữ lúc app tắt.

  /// Tầng ứng dụng của màn Today cho người đang đăng nhập (#271).
  func makeToday(userId: String) -> TodayController {
    TodayController(userId: userId, repository: templates, history: history, workouts: workouts)
  }

  /// Phiên của `userId` bắt đầu: mở chốt, bỏ dữ liệu của mọi người khác (lượt
  /// làm mới của người vừa rời đi có thể về SAU lượt dọn lúc đăng xuất, #335),
  /// rồi dọn ngày cũ của chính họ (#469).
  func forgetOtherAccounts(keeping userId: String) async {
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    await lifecycle.sessionStarted(userId: userId, today: today)
    // Chốt đã mở cho người này: nạp các ý chờ gửi còn lại từ lần mở app
    // trước (AUD-29). Ý nạp về chưa có `send` — màn của chủ nó nhận lại khi
    // mở (`reattach`), rồi `flush()` gửi khi có mạng lại.
    stateWriter.restore()
  }

  /// Tài khoản đã xoá trên server: bỏ ngày tập của nó khỏi máy, đi cùng
  /// `sync.purge` bỏ hàng đợi của nó. Kết thúc phiên thường thì giữ ngày lại
  /// cho lần đăng nhập sau (R3-DATA-01).
  func purgeWorkoutDays(userId: String) async {
    await lifecycle.accountDeleted(userId: userId)
  }

  /// Việc dọn thêm khi phiên kết thúc, của những thứ không do AppServices
  /// dựng (quãng nghỉ / Live Activity).
  func onSessionEnded(_ cleanup: @escaping @MainActor @Sendable () async -> Void) {
    session.onSignedOut(cleanup)
  }

  /// Bảng kỷ lục của người đang đăng nhập (#295).
  func makeRecordBook(userId: String) -> RecordBook {
    RecordBook(userId: userId, history: recordHistory, cache: recordCache, pending: outbox)
  }

  /// "Lần trước" của người đang đăng nhập (#331).
  func makePerformanceBook(userId: String) -> PerformanceBook {
    PerformanceBook(userId: userId, source: performanceSource, cache: performanceCache, pending: outbox)
  }

  /// Luồng tập của người đang đăng nhập (#272): Today → buổi tập → nghỉ →
  /// chốt → máy → outbox → sync. Dựng MỘT lần mỗi phiên (`SignedInScope`);
  /// màn Today / Workout và Lab chỉ đọc nó.
  func makeWorkoutFlow(userId: String, rest: RestTimerController) -> WorkoutFlow {
    let sync = self.sync
    // Lịch sử buổi tập (#400): xoá từ lịch sử đi qua cùng outbox.
    let history = HistoryBook(
      userId: userId, source: historySource, cache: historyCache, store: workouts,
      onEnqueued: { [weak self] entry in
        HealthSyncCoordinator.dismiss(entry)
        self?.forgetKoaShelf(after: entry)
        sync.kick()
      }, pending: outbox, outbox: outbox)
    // Phân tích bài tập (#419): cùng nguồn 90 ngày với "lần trước".
    let insights = InsightBook(userId: userId, source: performanceSource, cache: insightCache, pending: outbox)
    let flow = WorkoutFlow(
      today: makeToday(userId: userId), records: makeRecordBook(userId: userId),
      performance: makePerformanceBook(userId: userId), history: history, insights: insights,
      library: ExerciseLibrary(
        userId: userId, source: exerciseSource, cache: exerciseCache, store: outbox,
        onEnqueued: { _ in sync.kick() }),
      guides: ExerciseGuideBook(userId: userId, source: guideSource, cache: guideCache),
      store: workouts,
      planStore: outbox,
      onRest: { event, target in rest.handle(event, target: target) },
      onEnqueued: { [weak self] entry in
        sync.kick()
        self?.forgetKoaShelf(after: entry)
        // Buổi vừa bền trên máy: Koa biết ngay, không chờ server (1.4, 22/12).
        if entry.kind == WorkoutSessionRecord.outboxKind,
          let at = entry.payload["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) })
        {
          self?.koaFinishedAt = (userId, at)
        } else if entry.kind == WorkoutSessionRecord.deleteKind {
          self?.koaFinishedAt = nil
        }
        // Lịch có buổi tập đầu tiên (onboarding hay tự đặt): lúc xin quyền thông báo (#800).
        if entry.kind == PlanEdit.routineDayKind, entry.payload["template_id"]?.stringValue != nil {
          // Ghi buổi cũng đi qua đây: chờ cảnh Koa ăn mừng xong, hộp hệ thống không đè lên Koa.
          Task { @MainActor in
            await KoaReactionGate.waitIdle()
            await self?.reminders.askAfterSchedule()
          }
        }
      })
    // Không ghi buổi ghi tay vào Apple Health nữa (17/10, "Không ghi ngược vào
    // HealthKit").
    flow.onManualLogged = { [weak self] _ in
      Telemetry.capture(.workoutLogged, ["source": "manual"])
      self?.didLog()
    }
    // Nhiệm vụ tăng tải (#527 phần 4): buổi vừa vào phân tích → so với lần trước.
    flow.onSessionAbsorbed = { [weak self, weak flow] date in
      guard let self, let insights = flow?.insights else { return }
      Task { await self.claimOverload(userId: userId, date: date, insights: insights) }
    }
    return flow
  }

  // MARK: - Bụi phòng Koa (phần 5, 29/10)

  /// Đọc lại mức bụi từ lịch sử tập đã có + việc ghi + ngày đã dọn bằng xu.
  func loadKoaDust(userId: String) async {
    await retryPendingQuests(userId: userId)
    guard let rows, let h = koaGainsHistory else { return }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    guard
      let s = await KoaDustSync.load(
        userId: userId, store: rows, sessions: h.days, week: h.week, paused: koaPausedDay(userId: userId, today: today),
        today: today),
      session.session?.userId == userId
    else { return }
    koaDust = (userId, s)
  }

  // MARK: - Đồ hỏng trong phòng Koa (cảnh A, 06/11)

  static func breakageKey(_ userId: String) -> String { "koa.breakage.\(userId)" }

  /// Xét đồ hỏng theo thói quen 7 ngày: đọc việc ghi (`daily_logs`) + buổi tập (lịch sử Gains), trạng thái lưu
  /// trên máy; không hỏng lúc Koa đang ngủ, không tính ngày tạm nghỉ / ghi ốm, đi bộ không phải buổi tập (22/12). Đọc hỏng thì giữ nguyên (không bao giờ làm hỏng đồ vì mất mạng).
  func loadKoaBreakage(userId: String, sleep: KoaMood.SleepWindow = .standard) async {
    guard let rows, let h = koaGainsHistory else { return }
    let now = Date()
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    let from = today.adding(days: -(KoaBreakage.window + 1))
    guard let daily = try? await rows.select(KoaDustSync.dailyQuery(userId: userId, from: from)) else { return }
    // Ngày ghi ốm; đọc hỏng thì cũng giữ nguyên (22/12). Trước coi như không ốm ngày nào, nên mất mạng đúng lúc này là
    // tuần ốm bị tính thành tuần bỏ ghi, đồ hỏng oan và được lưu lại.
    guard let illRows = try? await rows.select(KoaBreakage.illQuery(userId: userId, from: from, in: .current)) else { return }
    let ill = KoaBreakage.illDays(illRows, in: .current)
    let restToday = trainingCaution(userId: userId, today: today)?.blocksTraining == true
    let paused = koaPausedDay(userId: userId, today: today)
    let key = Self.breakageKey(userId)
    let memo = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(KoaBreakage.Memo.self, from: $0) }
      ?? KoaBreakage.Memo()
    let cal = Calendar.current
    let week = h.week
    let outcome = KoaBreakage.decide(
      userId: userId, today: today, history: KoaBreakage.history(daily: daily, sessions: Set(h.days.filter { $0.kind != .walk }.map(\.date))),
      trainingDay: { week.isPlanned($0) }, current: memo.current, lastEvent: memo.lastEvent, lastItem: memo.lastItem,
      asleep: sleep.contains(hour: cal.component(.hour, from: now), minute: cal.component(.minute, from: now)),
      excused: { d in paused(d) || ill.contains(d) || (d == today && restToday) })
    let next = KoaBreakage.step(memo, outcome)
    if next != memo, let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data, forKey: key) }
    guard session.session?.userId == userId else { return }
    koaBreakage = (userId, outcome)
  }

  /// Dọn phòng bằng xu (30, mỗi ngày một lần — server trừ). `nil` = đã dọn.
  func cleanKoaRoom(userId: String) async -> MascotFailure? {
    guard let backend else { return .offline }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    do {
      _ = try await SupabaseMascotEconomy(backend: backend).cleanKoaRoom(day: today.description)
      if session.session?.userId == userId { koaDust = (userId, .clean) }
      return nil
    } catch let f as MascotFailure {
      return f
    } catch {
      return .server(code: nil)
    }
  }

  // MARK: - Nhiệm vụ Koa phần 4 (29/10)

  /// Cổng nhận thưởng chung của tài khoản (KOA-T55): bộ quan sát nhiệm vụ, Tuần của Koa, tăng tải,
  /// khám phá cùng hỏi một nơi "khoá này nhận chưa / đang nhận". Một cổng mỗi tài khoản đang đăng nhập.
  @ObservationIgnored private var claimGateCache: ClaimGate?
  func claimGate(userId: String) -> ClaimGate {
    if let g = claimGateCache, g.userId == userId { return g }
    let g = ClaimGate(userId: userId)
    claimGateCache = g
    return g
  }

  /// Một khoá nhiệm vụ tự nhận (tăng tải, khám phá) qua cổng chung: một lượt một lúc, nhớ khi
  /// server đã trả lời; hỏng (mất mạng, server chưa có giá) thì lần sau thử lại.
  private func claimOnce(userId: String, ref: String, reason: String) async -> Int? {
    guard let backend else { return nil }
    let economy = SupabaseMascotEconomy(backend: backend)
    switch await claimGate(userId: userId).claim(ref, send: { try await economy.claimReward(refKey: ref, reason: reason) }) {
    case .paid(let amount):
      setPendingQuests(userId, pendingQuests(userId).filter { $0.ref != ref })
      return session.session?.userId == userId ? amount : nil
    case .alreadyClaimed:
      setPendingQuests(userId, pendingQuests(userId).filter { $0.ref != ref })
      return nil
    case .busy:
      return nil
    case .failed(let error):
      // Mất mạng / không rõ đã tới server: giữ lại để nhận bù (`retryPendingQuests`).
      if let f = error as? MascotFailure, QuestRetry.shouldRetry(f) {
        setPendingQuests(userId, QuestRetry.adding(.init(ref: ref, reason: reason), to: pendingQuests(userId)))
      } else {
        setPendingQuests(userId, pendingQuests(userId).filter { $0.ref != ref })
      }
      return nil
    }
  }

  /// Khoá thưởng tự nhận chưa tới server, của từng người (lưu trên máy).
  private func pendingQuestsKey(_ userId: String) -> String { "ascnd_koa_quest_pending.\(userId)" }

  private func pendingQuests(_ userId: String) -> [QuestRetry.Pending] {
    guard let data = UserDefaults.standard.data(forKey: pendingQuestsKey(userId)) else { return [] }
    return (try? JSONDecoder().decode([QuestRetry.Pending].self, from: data)) ?? []
  }

  private func setPendingQuests(_ userId: String, _ list: [QuestRetry.Pending]) {
    if list.isEmpty {
      UserDefaults.standard.removeObject(forKey: pendingQuestsKey(userId))
    } else if let data = try? JSONEncoder().encode(list) {
      UserDefaults.standard.set(data, forKey: pendingQuestsKey(userId))
    }
  }

  /// Nhận bù thưởng tự nhận đã hỏng vì mạng — khi có mạng lại và mỗi lần Hôm nay đọc
  /// Gains. Một lượt một lúc.
  func retryPendingQuests(userId: String) async {
    guard sync.online, !retryingQuests else { return }
    let list = pendingQuests(userId)
    guard !list.isEmpty else { return }
    retryingQuests = true
    defer { retryingQuests = false }
    for p in list {
      guard let amount = await claimOnce(userId: userId, ref: p.ref, reason: p.reason) else { continue }
      if let day = OverloadQuest.day(of: p.ref), let h = koaGainsHistory {
        koaGainsHistory = .init(
          days: KoaGainsSync.mark(h.days, overload: [day]), week: h.week, logged: h.logged, logKinds: h.logKinds)
      }
      noteKoaReward(userId: userId, amount: amount, seen: true, source: OverloadQuest.day(of: p.ref) != nil ? "overload" : "explore")
    }
  }
  @ObservationIgnored private var retryingQuests = false

  /// Làm theo gợi ý tăng tải: +20 xu, và ngày ấy +3 Gains (Gains đọc lại từ sổ xu).
  func claimOverload(userId: String, date: LocalDate, insights: InsightBook) async {
    guard OverloadQuest.achieved(on: date, insights.performances) else { return }
    // chỉ buổi đầu trong ngày có thưởng; 30 giây để không tính nhầm chính buổi vừa xong
    let cutoff = EpochMillis(Date()) - 30_000
    if let h = koaGainsHistory, KoaGains.hasEarlierSession(h.days, on: date, before: cutoff) { return }
    guard let amount = await claimOnce(userId: userId, ref: OverloadQuest.refKey(date), reason: "overload") else { return }
    if let h = koaGainsHistory {
      koaGainsHistory = .init(
        days: KoaGainsSync.mark(h.days, overload: [date]), week: h.week, logged: h.logged, logKinds: h.logKinds)
    }
    noteKoaReward(userId: userId, amount: amount, seen: true, source: "overload")
  }

  /// Người dùng vừa dùng một tính năng lần đầu — nhiệm vụ khám phá (một lần trọn đời).
  func exploreDone(_ q: ExploreQuest) {
    guard let userId = session.session?.userId else { return }
    Task { [weak self] in
      guard let amount = await self?.claimOnce(userId: userId, ref: q.refKey, reason: "explore \(q.rawValue)") else { return }
      self?.noteKoaReward(userId: userId, amount: amount, seen: true, source: "explore")
    }
  }

  /// Onboarding (#424): cổng sau đăng nhập của người này — `OnboardingGateView`
  /// trong `RootGate` (#527 1.3).
  func makeOnboardingGate(userId: String) -> OnboardingGate {
    OnboardingGate(userId: userId, source: onboardingStatus, store: onboardingStore)
  }

  /// Luồng onboarding; xong thì mở cổng.
  func makeOnboarding(userId: String, gate: OnboardingGate, healthAvailable: Bool) -> OnboardingController {
    OnboardingController(
      userId: userId, store: onboardingStore, writer: onboardingWriter, healthAvailable: healthAvailable,
      onFinished: { [weak gate] in await gate?.completed() })
  }

  /// Hồ sơ của người đang đăng nhập (#425) — màn Cài đặt / Sửa hồ sơ của C.
  func makeProfileBook(userId: String) -> ProfileBook {
    ProfileBook(userId: userId, source: profileSource, writer: profileWriter, cache: profileCache)
  }

  /// Nước uống của người đang đăng nhập (#527 Phase 3): đọc server, thêm qua
  /// outbox (kind `water`), "−" thẳng server khi online. `nil` khi thiếu cấu
  /// hình Supabase — tab không hiện thẻ thay vì một thẻ lỗi mãi.
  /// Góp ý trong app (Kiệt 13/12): ghi vào hàng đợi offline rồi đẩy vòng sync. Không có backend
  /// thì vẫn xếp hàng (bản build thiếu cấu hình) — không bao giờ mất chữ người dùng đã gõ.
  func makeFeedbackSender(userId: String) -> FeedbackSender {
    let sync = self.sync
    return FeedbackSender(
      userId: userId, store: outbox, uploader: backend.map { SupabaseFeedbackUploader(backend: $0) },
      onEnqueued: { _ in sync.kick() })
  }

  func makeWaterBook(userId: String) -> WaterBook? {
    guard let backend else { return nil }
    let sync = self.sync
    let rows = self.rows, widgets = self.widgets
    return WaterBook(
      userId: userId, source: SupabaseWaterSource(backend: backend), cache: waterCache, store: outbox,
      onEnqueued: { _ in sync.kick() },
      onRemoved: { day in
        // Như `rebuildAfterWrite`: lỗi dựng lại không làm hỏng lệnh "−" đã thành.
        guard let rows else { return }
        let now = SystemWallClock().nowMillis()
        try? await DailyLog.recompute(userId: userId, date: day, store: rows, now: now, in: .current)
        await widgets.refresh()
      },
      settle: { await sync.settle(atMost: .seconds(5)) })
  }

  /// Ghi cân nặng (#527 Phase 4): có mạng ghi thẳng `weight_logs` (+ hồ sơ),
  /// mất mạng xếp hàng outbox kind `weight`. `nil` khi thiếu cấu hình Supabase.
  func makeWeightLogger(userId: String, correcting: LocalDate? = nil) -> WeightLogger? {
    guard let backend else { return nil }
    let sync = self.sync
    return WeightLogger(
      userId: userId, source: SupabaseWeightLog(backend: backend), store: outbox, correcting: correcting,
      onEnqueued: { _ in sync.kick() },
      onSaved: { [weak self] _ in self?.weightSaved += 1 })
  }

  /// Nhập sinh trắc (#527 `log-biometrics`): đọc / ghi `biometric_samples` và
  /// dựng lại `daily_logs` qua `RowStore`; mất mạng xếp outbox kind `biometrics`.
  func makeBiometricLogger(userId: String) -> BiometricLogger? {
    guard let rows else { return nil }
    let sync = self.sync
    return BiometricLogger(userId: userId, store: rows, outbox: outbox, onEnqueued: { _ in sync.kick() })
  }

  /// "Tải dữ liệu của bạn" (#527 mục 7): đọc hết mọi bảng của người này. `nil` khi
  /// chưa có backend; lỗi đọc thì ném — không bao giờ trả gói thiếu.
  func loadExport(userId: String) async throws(RowStoreError) -> DataExport.Bundle? {
    guard let rows else { return nil }
    return try await DataExport.load(userId: userId, store: rows)
  }

  /// Nút "Ghi như mọi khi" của thông báo nhắc bữa và widget "Bữa quen" (Kiệt 01/11):
  /// bữa quen vào hàng đợi, như ghi trong app (mất mạng vẫn lưu, gửi khi có mạng).
  /// `mealType` `nil` = theo giờ.
  func logUsualMeal(mealType: String? = nil) async -> MealWidgetData.Logged? {
    guard let userId = session.session?.userId,
      let logger = makeMealLogger(userId: userId, date: nil, mealType: mealType),
      let meal = await logger.logUsual(), let id = logger.savedId
    else { return nil }
    return MealWidgetData.Logged(
      entryId: id, mealType: logger.mealType, names: meal.foods.map(\.food.name).joined(separator: ", "),
      kcal: meal.kcal.isFinite ? Int(meal.kcal.rounded()) : 0, at: Date().timeIntervalSince1970)
  }

  /// Chạm bữa quen trên widget: ghi, hiện "Đã ghi · Hoàn tác" ngay (lạc quan), rồi đọc
  /// lại bữa quen khi hàng đợi đã gửi.
  func logUsualMealFromWidget(_ mealType: String) async -> Bool {
    if case .loading = session.phase { await session.start() }
    guard let logged = await logUsualMeal(mealType: mealType) else { return false }
    let store = WidgetDataStore()
    if var d = store.meal() {
      d.logged = logged
      store.writeMeal(d)
    }
    WidgetCenter.shared.reloadTimelines(ofKind: MealWidget.kind)
    if let userId = session.session?.userId {
      Task {
        await sync.settle()
        await publishMealWidget(userId: userId)
      }
    }
    return true
  }

  /// "Hoàn tác" của widget: chờ hàng đợi gửi xong rồi xoá bữa ấy như xoá trong nhật
  /// ký (chỉ khi có mạng). Không được thì widget mời mở nhật ký.
  func undoWidgetMeal(_ entryId: String) async -> Bool {
    if case .loading = session.phase { await session.start() }
    let store = WidgetDataStore()
    defer { WidgetCenter.shared.reloadTimelines(ofKind: MealWidget.kind) }
    var undone = false
    if let userId = session.session?.userId, let diary = makeMealDiary(userId: userId) {
      defer { diary.close() }
      sync.kick()
      await sync.settle()
      await diary.load()
      if case .ready(let meals) = diary.phase {
        let items = meals.flatMap(\.items).filter { $0.entryId.lowercased() == entryId.lowercased() }
        if case .done = await diary.delete(items, online: sync.online) { undone = true }
      }
    }
    guard var d = store.meal(), let l = d.logged, l.entryId == entryId else { return undone }
    if undone {
      d.logged = nil
      d.loggedTypes.removeAll { $0 == l.mealType }
    } else {
      d.logged?.undoFailed = true
    }
    store.writeMeal(d)
    return undone
  }

  /// Bữa quen của bốn loại bữa + bữa đã ghi hôm nay → App Group cho widget "Bữa quen".
  /// Đọc hỏng: giữ dữ liệu cũ.
  func publishMealWidget(userId: String) async {
    guard let backend,
      let rows = try? await SupabaseMealLog(backend: backend).recentMeals(userId: userId, limit: MealLog.recentMealsRead),
      session.session?.userId == userId
    else { return }
    let store = WidgetDataStore()
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    var d = MealWidgetData(
      day: today.description, usual: MealWidget.usuals(rows),
      loggedTypes: MealWidget.loggedTypes(rows, today: today, in: .current))
    // Bữa widget vừa ghi còn trong hàng đợi (mất mạng), server chưa thấy: vẫn là đã ghi.
    let old = store.meal()
    d.logged = old?.logged
    if let l = old?.logged, old?.day == d.day, !rows.contains(where: { $0["id"]?.stringValue?.lowercased() == l.entryId.lowercased() }),
      !d.loggedTypes.contains(l.mealType)
    {
      d.loggedTypes.append(l.mealType)
    }
    guard d != old else { return }
    store.writeMeal(d)
    WidgetCenter.shared.reloadTimelines(ofKind: MealWidget.kind)
  }

  /// "Ghi món khác" từ thông báo: mỗi lần tăng một — `RootTabView` mở màn ghi bữa.
  var mealLogRequest = 0
  /// Màn của link mở NGAY TRÊN màn tập (22/12): đang tập mà bấm widget Ghi bữa thì ghi xong là về đúng set đang làm.
  var linkOverWorkout: DeepLink.Screen?
  /// Goes up each time a screen opened by a link closes; the pages underneath read their numbers again.
  ///
  /// 23/12 (thử thật): ghi bữa hay chỉ số qua widget, lời nhắc thì trang bên dưới không biết. Bữa còn chờ gửi không
  /// hiện (vòng calo vẫn 0), chỉ số sinh trắc và cân nặng thì cũ tới lần mở app sau.
  private(set) var linkClosed = 0
  func noteLinkClosed() { linkClosed += 1 }
  /// Link hay widget xin mở phòng Koa; Hôm nay mở khi dữ liệu của phòng đã có, rồi hạ cờ.
  var koaRoomRequested = false
  func requestMealLog() { mealLogRequest += 1 }

  /// Gains của Koa (#527 đợt 1): lịch sử tập + lịch tuần đã cache → vóc dáng.
  /// `nil` khi chưa có backend hoặc đọc hỏng (giữ Gains cũ).
  func loadKoaGains(userId: String) async -> KoaGainsSync.Loaded? {
    guard let rows else { return nil }
    let plans = await templates.cached(userId: userId)
    let now = SystemWallClock().nowMillis()
    return await KoaGainsSync.load(
      userId: userId, store: rows, plans: plans, now: now, in: .current,
      pauses: koaPauseLog(userId: userId, today: LocalDate(now, in: .current)))
  }

  /// Các ngày có ghi, cho mốc ghi đều. Đọc hỏng thì giữ các ngày đang biết của đúng người này.
  func loadKoaLogDays(userId: String) async -> [LocalDate: Set<KoaLogDaysSync.Kind>] {
    guard let rows, let kinds = await KoaLogDaysSync.load(userId: userId, store: rows) else {
      return koaGainsHistory?.logKinds ?? [:]
    }
    return kinds
  }

  /// Đổi mỗi lần câu "nếu… thì…" đổi.
  var trainingCueRevision = 0

  /// "Mình tập sau khi…" của tài khoản (`TrainingCue`, 03/11). Lưu trên máy.
  func trainingCue(userId: String) -> TrainingCue? {
    _ = trainingCueRevision
    guard let data = UserDefaults.standard.data(forKey: "koa.cue.\(userId)") else { return nil }
    return try? JSONDecoder().decode(TrainingCue.self, from: data)
  }

  func setTrainingCue(_ cue: TrainingCue?, userId: String) {
    let key = "koa.cue.\(userId)"
    if let cue, let data = try? JSONEncoder().encode(cue) {
      UserDefaults.standard.set(data, forKey: key)
    } else {
      UserDefaults.standard.removeObject(forKey: key)
    }
    trainingCueRevision += 1
  }

  /// Đổi mỗi lần tạm nghỉ đổi, để các màn đọc `koaPause` vẽ lại.
  var koaPauseRevision = 0
  /// UI test: tạm nghỉ chỉ sống trong một lần mở app, để flow này không làm hỏng flow sau.
  #if DEBUG
    @ObservationIgnored private var uiTestPauses: [String: Data] = UITestMode.seedPause
  #else
    @ObservationIgnored private var uiTestPauses: [String: Data] = [:]
  #endif

  // MARK: - Tạm nghỉ Koa: hợp đồng bền (R2-SYNC-05)

  /// Tạm nghỉ KHÔNG qua hàng đợi outbox — nó có đường đồng bộ riêng, máy là
  /// nguồn thật, server là bản sao:
  ///
  /// - Sự thật trên máy (UserDefaults, đều gắn `userId`): đợt đang có
  ///   (`koa.pause.*`), sổ các đợt (`koa.pauselog.*`), ảnh sổ đã gửi được lần
  ///   cuối (`koa.pauselog.synced.*`), cờ "đợt đang có chưa gửi"
  ///   (`koa.pause.pending.*`).
  /// - Đẩy hỏng thì KHÔNG đổi gì trên máy: cờ chờ vẫn còn, ảnh đã gửi vẫn cũ,
  ///   nên lần đồng bộ sau gửi bù đúng phần còn thiếu (sổ gửi theo hiệu với
  ///   ảnh đã gửi; đợt đang có gửi lại toàn bộ). Lỗi đẩy phải tới được đội
  ///   (`reportKoaPausePushFailure` → Telemetry), không nuốt lặng.
  /// - Lần đẩy lại chạy khi: sửa tạm nghỉ (`setKoaPause` — bắt đầu / kết thúc
  ///   sớm ở màn Hôm nay), và khi màn Hôm nay nạp lại (`loadGains` →
  ///   `syncKoaPause` + `syncKoaPauseLog`: lần nạp đầu, đổi ngày, nạp lại tay,
  ///   sau đồng bộ HealthKit). Không có lịch đẩy riêng, không có ngân sách
  ///   thử lại: lần đồng bộ sau gần nhất là lần thử kế.
  /// - Đọc hỏng (mất mạng, bảng chưa deploy) thì giữ sổ trên máy, im lặng có
  ///   chủ đích: đọc khi ngoại tuyến là chuyện thường, không phải sự cố.
  /// - Kéo về: server thắng theo từng đợt, rồi ghép đợt đang có trên máy
  ///   (`including`). Hai máy cùng sửa thì LWW, không có tín hiệu xung đột —
  ///   chấp nhận được vì đây là trạng thái hiển thị / lịch, không phải bản ghi.
  /// - Đăng xuất KHÔNG xoá các khoá này, có chủ đích: khoá gắn `userId` nên
  ///   không rò sang tài khoản khác, và đợt chưa gửi được của chính chủ sẽ
  ///   gửi bù khi họ đăng nhập lại. Khoá cũ tích lại theo tài khoản — sổ tự
  ///   cắt ở `keepDays` ngày, đợt đang có chỉ một dòng.
  ///
  /// Test thay kho ghi bằng `koaStoreOverride` và đếm lỗi qua
  /// `onKoaPausePushFailure`.
  @ObservationIgnored var koaStoreOverride: (any RowStore)?
  @ObservationIgnored var onKoaPausePushFailure: ((String) -> Void)?

  /// Đường đồng bộ tạm nghỉ dùng sự thật trên máy (UserDefaults) và đẩy thật.
  /// Chế độ UI test tắt đường này (máy chủ giả làm chủ trạng thái) — TRỪ khi
  /// test đã gắn `koaStoreOverride`: lúc đó test làm chủ cả kho ghi lẫn sự
  /// thật trên máy, nên đường đẩy thật phải chạy thì mới kiểm được lỗi đẩy
  /// (R2-SYNC-05). Lược đồ test của ASCNDTests luôn bật `-uiTestFakeBackend`
  /// (`project.yml`), nên không có ngoại lệ này thì seam kiểm không bao giờ
  /// chạy. Ngoài test, override luôn `nil` nên hành vi UI test / bản thật
  /// không đổi.
  private var koaLocalSyncEnabled: Bool { koaStoreOverride != nil || !Self.uiTest }

  private var koaStore: (any RowStore)? {
    if let override = koaStoreOverride { return override }
    return rows
  }

  /// Lỗi đẩy tạm nghỉ tới được đội (R2-SYNC-05): Telemetry ở bản thật, bộ đếm
  /// của test qua hook. `stage`: `pause` hay `pause_log`.
  private func reportKoaPausePushFailure(stage: String) {
    onKoaPausePushFailure?(stage)
    Telemetry.reportKoaPausePush(stage: stage)
  }

  /// Tạm nghỉ đang có hiệu lực của tài khoản (Koa Ecosystem V2). Lưu trên máy trước, rồi
  /// đồng bộ với bảng `koa_pauses`.
  func koaPause(userId: String, today: LocalDate) -> KoaPause? {
    _ = koaPauseRevision
    guard let data = koaLocalSyncEnabled ? UserDefaults.standard.data(forKey: "koa.pause.\(userId)") : uiTestPauses[userId],
      let p = try? JSONDecoder().decode(KoaPause.self, from: data), p.active(on: today)
    else { return nil }
    return p
  }

  /// Ngày `d` có nằm trong một đợt tạm nghỉ nào không, kể cả đợt đã qua (`KoaPauseLog`).
  func koaPausedDay(userId: String, today: LocalDate) -> @Sendable (LocalDate) -> Bool {
    let log = koaPauseLog(userId: userId, today: today)
    let current = koaPause(userId: userId, today: today)
    return { d in log.contains(d) || current?.contains(d) == true }
  }

  func koaPauseLog(userId: String, today: LocalDate) -> KoaPauseLog {
    _ = koaPauseRevision
    return loadPauseLog("koa.pauselog.\(userId)", userId: userId).pruned(today: today)
  }

  func setKoaPause(_ pause: KoaPause?, userId: String) {
    storeKoaPause(pause, userId: userId)
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    storePauseLog(koaPauseLog(userId: userId, today: today).setting(pause, today: today), "koa.pauselog.\(userId)", userId: userId)
    guard koaLocalSyncEnabled else { return }
    // lưu trên máy trước; đẩy lên server sau, mất mạng thì để cờ chờ lần đọc sau
    UserDefaults.standard.set(true, forKey: "koa.pause.pending.\(userId)")
    Task {
      await pushKoaPause(pause, userId: userId)
      await pushKoaPauseLog(userId: userId)
    }
  }

  @ObservationIgnored private var uiTestPauseLogs: [String: KoaPauseLog] = [:]

  private func loadPauseLog(_ key: String, userId: String) -> KoaPauseLog {
    if !koaLocalSyncEnabled { return uiTestPauseLogs[key] ?? Self.uiTestSeedPauseLog(key, userId: userId) }
    guard let data = UserDefaults.standard.data(forKey: key),
      let log = try? JSONDecoder().decode(KoaPauseLog.self, from: data)
    else { return KoaPauseLog() }
    return log
  }

  /// Máy chủ giả `-uiTestPauseWalk` (KOA-T20): chế độ thử không kéo `koa_pause_log` về sổ máy, nên
  /// sổ thử bắt đầu bằng đúng đợt đã gieo trên máy chủ giả (3 và 2 ngày trước).
  private static func uiTestSeedPauseLog(_ key: String, userId: String) -> KoaPauseLog {
    #if DEBUG
      guard UITestMode.pauseWalk, key == "koa.pauselog.\(userId)" else { return KoaPauseLog() }
      let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
      return KoaPauseLog([KoaPause(start: today.adding(days: -3), last: today.adding(days: -2))])
    #else
      KoaPauseLog()
    #endif
  }

  private func storePauseLog(_ log: KoaPauseLog, _ key: String, userId: String) {
    if !koaLocalSyncEnabled {
      uiTestPauseLogs[key] = log
    } else if let data = try? JSONEncoder().encode(log) {
      UserDefaults.standard.set(data, forKey: key)
    }
    koaPauseRevision += 1
  }

  /// Gửi phần sổ server chưa có: so với bản đã gửi được lần cuối (`koa.pauselog.synced`), nên
  /// mất mạng hay bảng chưa deploy thì lần sau gửi bù, kể cả đợt đã huỷ.
  private func pushKoaPauseLog(userId: String) async {
    guard koaLocalSyncEnabled, let rows = koaStore else { return }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    let local = koaPauseLog(userId: userId, today: today)
    let synced = loadPauseLog("koa.pauselog.synced.\(userId)", userId: userId)
    let changes = KoaPauseLogSync.pushRows(synced: synced, local: local, today: today, userId: userId)
    guard !changes.isEmpty else { return }
    do {
      try await rows.upsert(KoaPauseLogSync.table, changes, onConflict: KoaPauseLogSync.conflict)
      storePauseLog(local, "koa.pauselog.synced.\(userId)", userId: userId)
    } catch {
      // Đẩy hỏng: ảnh đã gửi giữ nguyên nên lần sau gửi bù đúng phần thiếu;
      // lỗi phải tới được đội (R2-SYNC-05), không nuốt lặng như trước.
      reportKoaPausePushFailure(stage: "pause_log")
    }
  }

  /// Sổ tạm nghỉ: còn phần chưa gửi thì gửi trước; sau đó lấy bản trên server, ghép đợt đang có
  /// từ `koa_pauses`. Đọc hỏng (mất mạng, bảng chưa deploy) thì giữ sổ trên máy.
  /// `true` khi sổ trên máy vừa đổi theo server.
  @discardableResult
  func syncKoaPauseLog(userId: String) async -> Bool {
    guard koaLocalSyncEnabled, let rows = koaStore else { return false }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    await pushKoaPauseLog(userId: userId)
    let local = koaPauseLog(userId: userId, today: today)
    guard local == loadPauseLog("koa.pauselog.synced.\(userId)", userId: userId).pruned(today: today),
      let found = try? await rows.select(KoaPauseLogSync.query(userId: userId, today: today)),
      session.session?.userId == userId
    else { return false }
    let server = KoaPauseLogSync.decode(found, today: today)
    storePauseLog(server, "koa.pauselog.synced.\(userId)", userId: userId)
    // đợt đang có đặt trước khi có sổ (hay ở máy chưa có bảng) vào sổ, lần gửi sau đưa lên
    let merged = server.including(koaPause(userId: userId, today: today), today: today)
    guard merged != local else { return false }
    storePauseLog(merged, "koa.pauselog.\(userId)", userId: userId)
    return true
  }

  // MARK: - Bài tập: sao yêu thích + độ phổ biến (Kiệt 16/11)

  /// Đẩy sao chưa gửi lên `exercise_favorites` rồi lấy bản server (sao đánh ở máy khác). Bảng
  /// lỗi (mất mạng; trước khi migration 20261116120000 được deploy 16/11) thì giữ bản trên máy,
  /// lần sau gửi bù.
  func syncExerciseFavorites(userId: String) async {
    guard !Self.uiTest, let rows, session.session?.userId == userId else { return }
    await ExerciseFavoritesShared.book(for: userId).sync(rows: rows)
  }

  private static let popularityKey = "ex.popularity.rows"
  private static let popularityAtKey = "ex.popularity.at"

  /// Độ phổ biến từ số liệu thật (`exercise_popularity()`), đọc tối đa mỗi ngày một lần; bản cuối
  /// lưu trên máy. Hàm chưa deploy / mất mạng thì thử lại sau một giờ, trong lúc ấy dùng bản đã
  /// lưu hay danh sách soạn tay.
  func refreshExercisePopularity() async {
    Self.applyCachedExercisePopularity()
    guard !Self.uiTest, let backend else { return }
    let defaults = UserDefaults.standard
    let now = Date().timeIntervalSince1970
    guard now - defaults.double(forKey: Self.popularityAtKey) >= 86_400 else { return }
    guard let raw = try? await SupabaseExercisePopularity(backend: backend).popularity() else {
      defaults.set(now - 86_400 + 3_600, forKey: Self.popularityAtKey)
      return
    }
    let rows = ExercisePopularity.decode(raw)
    if let data = try? JSONEncoder().encode(rows) { defaults.set(data, forKey: Self.popularityKey) }
    defaults.set(now, forKey: Self.popularityAtKey)
    ExercisePopularity.use(ExercisePopularity.blend(curated: ExerciseSearch.popularity, server: rows))
  }

  private static func applyCachedExercisePopularity() {
    guard let data = UserDefaults.standard.data(forKey: popularityKey),
      let rows = try? JSONDecoder().decode([ExercisePopularity.Row].self, from: data)
    else { return }
    ExercisePopularity.use(ExercisePopularity.blend(curated: ExerciseSearch.popularity, server: rows))
  }

  private func storeKoaPause(_ pause: KoaPause?, userId: String) {
    let key = "koa.pause.\(userId)"
    if !koaLocalSyncEnabled {
      uiTestPauses[userId] = pause.flatMap { try? JSONEncoder().encode($0) }
    } else if let pause, let data = try? JSONEncoder().encode(pause) {
      UserDefaults.standard.set(data, forKey: key)
    } else {
      UserDefaults.standard.removeObject(forKey: key)
    }
    koaPauseRevision += 1
  }

  private func pushKoaPause(_ pause: KoaPause?, userId: String) async {
    guard let rows = koaStore else { return }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    do {
      try await rows.upsert(
        KoaPauseSync.table, [KoaPauseSync.row(pause, userId: userId, today: today)], onConflict: "user_id")
      UserDefaults.standard.removeObject(forKey: "koa.pause.pending.\(userId)")
    } catch {
      // Đẩy hỏng: cờ chờ vẫn còn nên lần đồng bộ sau gửi lại; lỗi phải tới
      // được đội (R2-SYNC-05), không nuốt lặng như trước.
      reportKoaPausePushFailure(stage: "pause")
    }
  }

  /// Đồng bộ tạm nghỉ với server: còn thay đổi chưa gửi thì gửi; không thì lấy bản trên server
  /// (đổi máy, cài lại vẫn giữ đợt nghỉ). Đọc hỏng thì giữ bản trên máy.
  /// `true` khi đợt nghỉ trên máy vừa đổi theo server (bên gọi dựng lại việc chính).
  @discardableResult
  func syncKoaPause(userId: String) async -> Bool {
    guard koaLocalSyncEnabled, let rows = koaStore else { return false }
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    if UserDefaults.standard.bool(forKey: "koa.pause.pending.\(userId)") {
      await pushKoaPause(koaPause(userId: userId, today: today), userId: userId)
      return false
    }
    guard let found = try? await rows.select(KoaPauseSync.query(userId: userId)),
      session.session?.userId == userId
    else { return false }
    let server = KoaPauseSync.decode(found.first).flatMap { $0.active(on: today) ? $0 : nil }
    guard server != koaPause(userId: userId, today: today) else { return false }
    storeKoaPause(server, userId: userId)
    return true
  }

  /// Phiên kết thúc: quên Koa trong bộ nhớ của người vừa rời đi (audit 03/11). Lịch sử Gains,
  /// đồ đang mặc, vóc dáng, giờ buổi gần nhất không gắn người: trước đây người đăng nhập sau thấy
  /// Nhịp 30 ngày / Hành trình / Gains của người trước cho tới khi Hôm nay đọc xong lượt của họ
  /// (`loadGains` chạy sau năm lượt đọc, có lượt qua mạng), và `ensureKoaGainsHistory` thấy
  /// lịch sử cũ nên không đọc lại. Các trạng thái có gắn `userId` (bụi, Gains hiện tại, Daily
  /// Plan, tuần, chuỗi) đã tự loại người khác nên giữ nguyên.
  func forgetKoaSession() {
    // Sổ "Tuần của Koa" của phiên vừa rời (KOA-T17: trước đây sống qua đăng xuất).
    koaWeekBook = nil
    koaGainsHistory = nil
    koaShelfRecords = nil
    koaEquipped = []
    koaBuild = 0
    koaLastSessionAt = nil
    koaFinishedAt = nil
    koaTrainingHours = nil
  }

  /// Màn tổng kết mở khi Hôm nay chưa đọc Gains (vào thẳng buổi tập): tự đọc, để thẻ Gains của
  /// buổi không biến mất đúng lúc đáng thấy nhất.
  func ensureKoaGainsHistory() async {
    guard koaGainsHistory == nil, let userId = session.session?.userId,
      let r = await loadKoaGains(userId: userId)
    else { return }
    let kinds = await loadKoaLogDays(userId: userId)
    guard session.session?.userId == userId, koaGainsHistory == nil else { return }
    koaGainsHistory = .init(days: r.days, week: r.week, logged: Set(kinds.keys), logKinds: kinds)
  }

  /// Phòng Koa mở (#792): tính lại kỷ lục cho kệ cúp khi chưa có hay lịch sử tập đã đổi. Đọc hỏng
  /// thì giữ kệ đang có; chưa có số thì cúp vẫn ở đó, Koa chỉ không nói số.
  func ensureKoaShelf() async {
    guard let userId = session.session?.userId, let rows, let h = koaGainsHistory else { return }
    if let r = koaShelfRecords, r.userId == userId, r.basis == h.days.count { return }
    guard let records = await KoaShelfSync.load(userId: userId, store: rows, in: .current),
      session.session?.userId == userId
    else { return }
    // Còn lần sửa / xoá buổi chưa lên server thì số vừa đọc có thể cũ: dùng tạm, lần mở sau đọc lại.
    let settled = !sync.outbox.unsent(for: userId).contains { Self.rewritesSession($0.kind) }
    koaShelfRecords = (userId, settled ? h.days.count : -1, records)
  }

  /// Sửa hay xoá một buổi: kỷ lục trên kệ có thể không còn đúng (sửa 100 kg thành 10 mà Koa vẫn kể 100, 22/12).
  private func forgetKoaShelf(after entry: OutboxEntry) {
    if Self.rewritesSession(entry.kind) { koaShelfRecords = nil }
  }

  private static func rewritesSession(_ kind: String) -> Bool {
    kind == WorkoutSessionRecord.revisionKind || kind == WorkoutSessionRecord.deleteKind
  }

  /// Câu ngắn của Daily Plan cho widget "Buổi tập hôm nay" (GĐ1); `nil` = câu mặc
  /// định của widget. Chỉ kết quả của ĐÚNG người + hôm nay.
  /// Tuần của Koa mới nhất mà Hôm nay dựng (Kiệt 27/10: widget thay "chuỗi" bằng số
  /// buổi tuần này) — cùng số với dải tuần.
  var koaWeekNow: (userId: String, weekStart: LocalDate, done: Int, target: Int)?

  func widgetWeek(userId: String) -> (done: Int, target: Int)? {
    guard let w = koaWeekNow, w.userId == userId,
      w.weekStart == WeeklyChallenges.weekStart(LocalDate(SystemWallClock().nowMillis(), in: .current))
    else { return nil }
    return (w.done, w.target)
  }

  func widgetPlanStatus(userId: String) -> String? {
    guard let p = dailyPlan, p.userId == userId, p.date == LocalDate(SystemWallClock().nowMillis(), in: .current)
    else { return nil }
    switch p.result.action {
    case .comeback: return String(localized: "dp.eyebrow.welcome")
    case .resume: return String(localized: "dp.eyebrow.resume")
    default: return nil
    }
  }

  /// Kết quả Daily Plan vừa đổi → widget vẽ lại theo cùng kết quả.
  func dailyPlanChanged() {
    Task { [widgets] in await widgets.refresh() }
  }

  /// Số liệu của Daily Plan (GĐ1) chỉ kho hàng đọc được: phục hồi của hôm nay
  /// (cùng đầu vào với điểm sẵn sàng) và đạm còn thiếu tới mục tiêu. Đọc hỏng /
  /// chưa đủ dữ liệu → `nil` — Daily Plan không đoán.
  func loadDailyPlanData(userId: String, date: LocalDate, profile: Profile?) async -> (
    recovery: DailyPlan.Recovery?, proteinLeftG: Int?, ill: Bool
  ) {
    guard let rows else { return (nil, nil, false) }
    async let state = DailyLog.trainingState(
      userId: userId, date: date, store: rows, now: SystemWallClock().nowMillis(), in: .current)
    let protein: Int?
    if let profile, let row = try? await rows.select(NutritionToday.query(userId: userId, today: date)) {
      // Chưa ghi bữa nào → chưa biết (E2, 04/12): không bịa "thiếu 150 g đạm" cho người chỉ chưa ghi.
      protein = NutritionToday.proteinLeft(
        NutritionToday.totals(row.first), target: NutritionToday.macroTargets(profile).protein)
    } else {
      protein = nil
    }
    let s = await state
    return (s.recovery, protein, s.ill)
  }

  /// Phòng thí nghiệm của Koa (29/11): ba lượt đọc 30 ngày + lịch sử Gains, tính trên máy. Thiếu kho / lịch sử /
  /// lỗi đọc → `nil` (không hiện gì). Dữ liệu sức khoẻ không gửi đi đâu, không gọi AI.
  func loadKoaLabFinding(userId: String, today: LocalDate, profile: Profile?, hidden: [KoaLab.Pair: LocalDate])
    async -> KoaLab.Finding?
  {
    guard let data = await loadKoaLabData(userId: userId, today: today, profile: profile) else { return nil }
    return KoaLab.finding(data, today: today, hidden: hidden)
  }

  /// Ba cặp của Phòng thí nghiệm (điều kiện tự đọc + kết quả hôm sau), cho phát hiện và cho kết luận thí nghiệm (E1).
  func loadKoaLabData(userId: String, today: LocalDate, profile: Profile?) async -> [KoaLab.Pair: [KoaLab.Sample]]? {
    await ensureKoaGainsHistory()
    guard let rows, let h = koaGainsHistory else { return nil }
    let q = KoaLabData.queries(userId: userId, today: today)
    async let daily = rows.select(q.daily)
    async let sleeps = rows.select(q.sleeps)
    async let bio = rows.select(q.bio)
    guard let d = try? await daily, let s = try? await sleeps, let b = try? await bio else { return nil }
    let target = profile.map { NutritionToday.macroTargets($0).protein }
    return KoaLabData.samples(
      .init(dailyLogs: d, sleeps: s, biometrics: b), gains: h.days, week: h.week, proteinTargetG: target, in: .current)
  }

  /// Ghi giấc ngủ (#527 `log-sleep`): đọc / ghi `sleep_logs` và dựng lại
  /// `daily_logs` qua `RowStore`; mất mạng xếp outbox kind `sleep`.
  /// Giờ các buổi tập 8 tuần gần đây (`DayTileOrder.workoutHistoryQuery`) — học giờ tập theo
  /// thứ trong tuần cho thứ tự thẻ "Hôm nay của bạn". Đọc hỏng / không có máy chủ → `nil`.
  func loadWorkoutTimes(userId: String, today: LocalDate) async -> [JSONValue]? {
    guard let rows else { return nil }
    return try? await rows.select(DayTileOrder.workoutHistoryQuery(userId: userId, today: today, in: .current))
  }

  func makeSleepLogger(userId: String) -> SleepLogger? {
    guard let rows else { return nil }
    let sync = self.sync
    return SleepLogger(userId: userId, store: rows, outbox: outbox, onEnqueued: { _ in sync.kick() })
  }

  /// Câu gợi ý tải của màn ghi buổi tập (#527 `log-workout` `loadHint`): ba
  /// lượt đọc qua kho hàng chung. Thiếu bảng chữ sẵn sàng thì coi mọi điểm
  /// đỏ là đỏ về hồi phục — chốt chặn "tăng tải" nghiêng về an toàn.
  func makeLoadHint(userId: String) -> LoadHintBook? {
    guard let rows else { return nil }
    let copy = ReadinessCopyStore.copy
    return LoadHintBook(
      userId: userId, store: rows,
      recovery: { explain in copy.map { ReadinessCard.hasRecoverySignal(explain, copy: $0) } ?? true })
  }

  /// Ghi số đo cơ thể (#527 `log-measurement`): có mạng upsert thẳng; mất
  /// mạng xếp outbox kind `measurement`, gửi ngay khi có mạng.
  func makeMeasurementLogger(userId: String) -> MeasurementLogger? {
    guard let backend else { return nil }
    let sync = self.sync
    return MeasurementLogger(
      userId: userId, source: SupabaseMeasurementLog(backend: backend), store: outbox,
      onEnqueued: { _ in sync.kick() })
  }

  /// Thực phẩm bổ sung (#527 Phase 3 · 3.9): đọc server; thêm / xoá thẳng
  /// server khi online, như RN. `nil` khi thiếu cấu hình Supabase.
  func makeSupplementBook(userId: String) -> SupplementBook? {
    guard let backend else { return nil }
    return SupplementBook(userId: userId, source: SupabaseSupplementSource(backend: backend), cache: supplementCache)
  }

  /// Danh sách đi chợ (#527, N1) — `grocery_items` + thực đơn gần nhất.
  func makeGrocery(userId: String) -> GroceryBook? {
    guard let backend else { return nil }
    return GroceryBook(userId: userId, source: SupabaseGrocerySource(backend: backend))
  }

  // MARK: - Thẻ / màn đọc server (#527 Phase 4/7/9)
  //
  // `nil` khi thiếu cấu hình Supabase: màn không hiện thẻ thay vì một thẻ lỗi mãi.

  /// Điểm sẵn sàng của `date` (hàng `daily_logs` mà #552 đã dựng).
  func makeReadinessBook(userId: String, date: LocalDate) -> ReadinessBook? {
    rows.map { ReadinessBook(userId: userId, date: date, store: $0) }
  }

  /// Xu hướng sẵn sàng 7 ngày (#527) — đọc `daily_logs` qua kho hàng chung.
  func makeReadinessTrend(userId: String, today: LocalDate) -> ReadinessTrendBook? {
    var recovery: (@Sendable (String?) -> Bool)?
    if let copy = ReadinessCopyStore.copy {
      recovery = { explain in ReadinessCard.hasRecoverySignal(explain, copy: copy) }
    }
    return rows.map { ReadinessTrendBook(userId: userId, today: today, store: $0, recovery: recovery) }
  }

  /// Thẻ tập luyện (#527 N3, `TrainingCard` của Hôm nay): các buổi 56 ngày và
  /// buổi gần nhất, qua kho hàng chung.
  func makeTrainingCard(userId: String) -> TrainingCardBook? {
    rows.map { TrainingCardBook(userId: userId, store: $0, in: .current) }
  }

  /// Ba vòng hoạt động (#527 N4, `ActivityRingsCard`): hàng `daily_logs` hôm nay
  /// (Health) và các buổi trong ngày, qua kho hàng chung.
  func makeActivityRings(userId: String, today: LocalDate) -> ActivityRingsBook? {
    rows.map { ActivityRingsBook(userId: userId, today: today, store: $0, in: .current) }
  }

  /// Nhật ký bữa ăn (#527 Phase 3 · 3.10): đọc một ngày; xoá / hoàn tác / sửa
  /// khẩu phần thẳng server (chỉ online, như RN) rồi dựng lại `daily_logs`.
  /// `date`: ngày đầu (`diary?date=` của deep link); `nil` = hôm nay.
  func makeMealDiary(userId: String, date: LocalDate? = nil) -> MealDiaryBook? {
    guard let rows, let backend else { return nil }
    // Bữa còn trong outbox hiện cùng bữa của server (chỉ đọc hàng đợi).
    return MealDiaryBook(
      userId: userId, source: SupabaseMealDiary(backend: backend), store: rows, pending: outbox, date: date,
      onRebuilt: { [weak self] day in
        guard let self else { return }
        self.mealDiaryRebuilt = DayPulse(day: day, seq: (self.mealDiaryRebuilt?.seq ?? 0) + 1)
      })
  }

  /// Meal history (last 30 days, read-only) for the "Nhật ký bữa ăn" screen.
  ///
  /// Sổ lịch sử bữa ăn (Kiệt 14/12): 30 ngày gần nhất, bữa còn trong outbox hiện cùng.
  func makeMealHistory(userId: String) -> MealHistoryBook? {
    guard let backend else { return nil }
    return MealHistoryBook(userId: userId, source: SupabaseMealDiary(backend: backend), pending: outbox)
  }

  /// Ghi bữa ăn (#527 Phase 3 · 3.2): tìm món / món gần đây đọc server; LƯU
  /// luôn qua outbox kind `meal` (như RN `RECORD`), gửi ngay khi có mạng.
  /// Gọi edge function (19/10: "Ghi hôm nay" nhờ AI hiểu câu kể).
  var edge: (any EdgeCaller)? { backend.map { consenting(SupabaseEdgeCaller(backend: $0)) } }

  /// Đường gọi edge function duy nhất của các tính năng AI: chưa đồng ý thì không gửi (`AIConsent`).
  private func consenting(_ base: any EdgeCaller) -> any EdgeCaller {
    ConsentingEdgeCaller(base: base) { [aiConsent] in await aiConsent.isAllowed }
  }

  func makeMealLogger(userId: String, date: LocalDate?, mealType: String?) -> MealLogger? {
    guard let backend else { return nil }
    let sync = self.sync
    return MealLogger(
      userId: userId, source: SupabaseMealLog(backend: backend), store: outbox, date: date, mealType: mealType,
      onEnqueued: { [weak self] entry in
        sync.kick()
        Telemetry.capture(.mealLogged)
        // Widget "Bữa quen" thôi mời bữa vừa ghi (cả khi ghi trong app).
        let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
        if let type = entry.payload["meal_type"]?.stringValue,
          entry.payload["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) }).map({ LocalDate($0, in: .current) }) == today
        {
          WidgetDataStore().markMealLogged(type, today: today)
          WidgetCenter.shared.reloadTimelines(ofKind: MealWidget.kind)
        }
        self?.didLog()
      },
      onChanged: { sync.kick() },
      // Database món trong app (03/12): tìm ngay, cả khi mất mạng; nhớ lần tìm theo tài khoản.
      database: FoodSearchShared.candidates(), memory: FoodSearchShared.memory(for: userId))
  }

  /// Vừa ghi một việc (bữa, buổi tập): lần đầu thì bật nhắc bữa tối và xin quyền
  /// thông báo (`ReminderCenter.firstLogNudge` — không đụng ai đã tự cài).
  func didLog() {
    Task { await reminders.firstLogNudge() }
  }

  /// Thư viện thực phẩm (#527 Phase 3 · 3.3): đọc "Của tôi" + "Gần đây";
  /// thêm / sửa / xoá thẳng server, chỉ khi có mạng (như RN).
  func makeFoodLibrary(userId: String) -> FoodLibraryBook? {
    guard let backend else { return nil }
    let source = SupabaseFoodLibrary(backend: backend)
    return FoodLibraryBook(userId: userId, source: source, favorites: source)
  }

  /// Dinh dưỡng 7 ngày (#527 Phase 3 · 3.6): chỉ đọc `daily_logs`.
  /// Số dinh dưỡng hôm nay cho thẻ trên tab Dinh dưỡng (#527, `NutritionCard`).
  func makeNutritionToday(userId: String) -> NutritionTodayBook? {
    guard let rows else { return nil }
    return NutritionTodayBook(userId: userId, store: rows, pending: outbox)
  }

  func makeNutritionInsights(userId: String, back: Int = AverageWindow.length) -> NutritionInsightsBook? {
    guard let rows else { return nil }
    return NutritionInsightsBook(userId: userId, store: rows, back: back)
  }

  /// Kế hoạch ăn (#527 Phase 3 · 3.4): danh sách + tạo, chỉ khi có mạng.
  func makeMealPlans(userId: String) -> MealPlansBook? {
    guard let backend else { return nil }
    return MealPlansBook(userId: userId, source: SupabaseMealPlans(backend: backend))
  }

  /// Một kế hoạch ăn: thêm / xoá món thẳng server (có mạng); "Ghi vào hôm nay"
  /// qua hàng đợi bền như `log-meal`.
  func makeMealPlan(userId: String, planId: String) -> MealPlanBook? {
    guard let backend else { return nil }
    let sync = self.sync
    return MealPlanBook(
      userId: userId, planId: planId, source: SupabaseMealPlans(backend: backend), store: outbox,
      onEnqueued: { _ in sync.kick() })
  }

  /// Bốn tín hiệu còn lại của kế hoạch nhắc nhở (#527 A-NEXT-4): cân, bữa
  /// ăn, ngủ, sinh trắc của hôm nay — chỉ đọc, như các query của `useReminders`.
  func makeReminderToday(userId: String) -> ReminderTodayBook? {
    guard let rows else { return nil }
    return ReminderTodayBook(userId: userId, store: rows)
  }

  /// 14 ngày sinh trắc học; xoá một lần đo rồi dựng lại `daily_logs`.
  func makeBiometricsBook(userId: String) -> BiometricsBook? {
    guard let rows, let backend else { return nil }
    return BiometricsBook(userId: userId, store: rows, remover: SupabaseBiometricsRemover(backend: backend))
  }

  /// Huy chương: đọc + trao một lần mỗi lần mở màn.
  func makeAwardsBook(userId: String) -> AwardsBook? {
    guard let backend else { return nil }
    return AwardsBook(
      userId: userId, source: SupabaseAwardsSource(backend: backend),
      today: { LocalDate(SystemWallClock().nowMillis(), in: .current) },
      englishText: { AwardText.english($0) })
  }

  /// Tổng kết tuần (#527): sáu lệnh đọc qua kho hàng chung. Câu chữ sẵn sàng
  /// hỏng thì không có màn — không đoán "có tín hiệu hồi phục" khi không đọc được.
  func makeWeeklyReview(userId: String, today: LocalDate) -> WeeklyReviewBook? {
    guard let rows, let copy = ReadinessCopyStore.copy else { return nil }
    return WeeklyReviewBook(
      userId: userId, today: today, store: rows, edge: edge, copy: copy,
      in: .current)
  }

  /// Recap năm (`KoaYearRecap.year`): chỉ đọc `daily_logs`/`sleep_logs` theo năm; lịch sử Koa dùng bản đã nạp.
  func makeYearRecap(userId: String, today: LocalDate) -> KoaYearRecapBook? {
    guard let rows, let copy = ReadinessCopyStore.copy else { return nil }
    return KoaYearRecapBook(
      userId: userId, year: KoaYearRecap.year(on: today), today: today, store: rows, copy: copy, in: .current)
  }

  /// Tín hiệu hôm nay cho chip gợi ý của Trợ lý / AI Coach (#527): ba lượt
  /// đọc qua kho hàng chung.
  func makeAssistantSignal(userId: String, today: LocalDate) -> AssistantSignalBook? {
    // Bảng chữ sẵn sàng đọc `readiness_explain` (`hasRecoverySignal`) cho lời
    // tóm tắt; thiếu thì lời tóm tắt chỉ nói về khả năng tập.
    rows.map {
      AssistantSignalBook(userId: userId, today: today, store: $0, in: .current, copy: ReadinessCopyStore.copy)
    }
  }

  /// Bảng chỉ số 7 ngày của tab Trợ lý (#527): `daily_logs` / `biometric_samples`
  /// qua kho hàng chung.
  func makeMetricHistory(userId: String, today: LocalDate) -> MetricHistoryBook? {
    // Trung bình sẵn sàng 7 ngày chỉ tính ngày có dữ liệu phục hồi (17/10).
    var recovery: (@Sendable (String?) -> Bool)?
    if let copy = ReadinessCopyStore.copy {
      recovery = { explain in ReadinessCard.hasRecoverySignal(explain, copy: copy) }
    }
    guard let rows else { return nil }
    return MetricHistoryBook(userId: userId, today: today, store: rows, in: .current, recovery: recovery)
  }

  /// "Insight hôm nay" của tab Trợ lý (#527): `ai-smart-nudges`, nhớ bền một ô.
  func makeSmartNudges(userId: String) -> SmartNudgesBook? {
    guard let edge else { return nil }
    return SmartNudgesBook(userId: userId, edge: edge, cache: SmartNudgesDefaultsCache())
  }

  /// Edge function của Supabase (chụp ảnh món, gợi ý món — #527). Thiếu cấu
  /// hình thì `nil`: màn nói "chưa triển khai".
  func makeEdgeCaller() -> (any EdgeCaller)? {
    #if DEBUG
      // Thử giao diện AI khi server chưa deploy hàm: mở app với
      // `SIMCTL_CHILD_ASCND_FAKE_AI=1`. Chỉ bản Debug.
      if ProcessInfo.processInfo.environment["ASCND_FAKE_AI"] == "1" { return consenting(FakeAIEdgeCaller()) }
    #endif
    return edge
  }

  /// Nhắn tin (15/10): server chưa có (`MESSAGING-PLAN.md`) → `nil`, app không hiện
  /// lối vào nào. Bản Debug thử giao diện với `SIMCTL_CHILD_ASCND_FAKE_DM=1`.
  func makeDirectMessages() -> (any DMSource)? {
    #if DEBUG
      if ProcessInfo.processInfo.environment["ASCND_FAKE_DM"] == "1" { return FakeDMSource.shared }
    #endif
    // Nhắn tin thật (20/10, `20261020130000_community_direct_messages.sql`). Lối vào chỉ hiện
    // khi hộp thư đọc được — trước khi migration lên server thì RPC hỏng, nút ẩn.
    return backend.map { SupabaseDMSource(backend: $0) }
  }

  /// Trí nhớ coach (#527): đọc + xoá `coach_memory`.
  func makeCoachMemory(userId: String) -> CoachMemoryBook? {
    guard let backend else { return nil }
    return CoachMemoryBook(userId: userId, store: SupabaseCoachMemoryStore(backend: backend), in: .current)
  }

  /// AI Coach (#527): luồng `ai-coach` + lịch sử `ai_conversations` / `ai_messages`,
  /// học qua `ai-coach-memory`. Thiếu cấu hình Supabase thì không có màn.
  func makeCoachChat(userId: String) -> CoachChat? {
    guard let backend else { return nil }
    return CoachChat(
      userId: userId,
      stream: ConsentingCoachStream(base: SupabaseCoachStream(backend: backend)) { [aiConsent] in await aiConsent.isAllowed },
      store: SupabaseCoachStore(backend: backend), edge: edge)
  }

  /// Thử thách tuần: gieo + đo qua kho hàng chung, thưởng qua RPC của server.
  func makeWeeklyChallenges(userId: String, today: LocalDate) -> WeeklyChallengesBook? {
    guard let rows, let backend else { return nil }
    return WeeklyChallengesBook(
      userId: userId, today: today, store: rows, economy: SupabaseMascotEconomy(backend: backend),
      english: { ChallengeText.english($0) }, gate: claimGate(userId: userId))
  }

  /// "Tuần của Koa" (GĐ2): một sổ mỗi phiên — Hôm nay và phòng Koa nhận thưởng qua
  /// CÙNG sổ, nên trạng thái "đã nhận" không lệch giữa hai màn.
  @ObservationIgnored private var koaWeekBook: KoaWeekBook?
  func koaWeek(userId: String) -> KoaWeekBook? {
    if let b = koaWeekBook, b.userId == userId { return b }
    guard let backend else { return nil }
    let b = KoaWeekBook(userId: userId, economy: SupabaseMascotEconomy(backend: backend), gate: claimGate(userId: userId))
    koaWeekBook = b
    return b
  }

  /// Phòng linh vật: server là chủ kinh tế (hai RPC).
  func makeMascotRoom(userId: String, today: LocalDate) -> MascotRoomController? {
    guard let backend else { return nil }
    // Mục tiêu bước của màn Vận động (theo tài khoản) — nhiệm vụ bước chấm theo nó.
    let goals = StepsGoalStore(store: UserDefaultsStore(), userId: userId)
    // Lượt đọc của phòng đi vào bộ quan sát chung của tài khoản (#527 A-NEXT-7).
    return MascotRoomController(
      userId: userId, today: today, source: SupabaseMascotSource(backend: backend),
      economy: SupabaseMascotEconomy(backend: backend), stepsGoal: { goals.goal },
      questObserver: questObserver(userId: userId), gate: claimGate(userId: userId))
  }

  /// MỘT bộ quan sát nhiệm vụ cho mỗi tài khoản (`<QuestAutoClaim />` gắn ở gốc
  /// app RN): nhiệm vụ đã xong → tự nhận thưởng (Koa đợt 1); nhiệm vụ THẤY vừa
  /// xong → giờ thói quen — chính `noteDone` của RN;
  /// `HabitHours` tự bỏ nhiệm vụ ngoài `CLOCK_TRUSTED`. Đổi người → bản cũ
  /// đóng, bản mới bắt đầu từ mốc trống.
  func questObserver(userId: String) -> QuestObserver? {
    if let o = questObserverCache, o.userId == userId { return o }
    questObserverCache?.close()
    questObserverCache = nil
    guard let backend else { return nil }
    let goals = StepsGoalStore(store: UserDefaultsStore(), userId: userId)
    let o = QuestObserver(
      userId: userId, source: SupabaseMascotSource(backend: backend), stepsGoal: { goals.goal },
      economy: SupabaseMascotEconomy(backend: backend),
      gate: claimGate(userId: userId),
      onClaimed: { [weak self] claimed in
        guard self?.session.session?.userId == userId else { return }
        self?.noteKoaReward(
          userId: userId, amount: claimed.amount, seen: claimed.seen, quest: claimed.quest, allDone: claimed.allDone)
      },
      onQuestDone: { [weak self, habitHours] quest, hour in
        // Chỉ khi phiên vẫn là của người này: giờ của người vừa rời đi không
        // được ghi lại sau `habitHours.clear()`.
        guard self?.session.session?.userId == userId else { return }
        habitHours.noteDone(quest, hour: Double(hour), userId: userId)
      })
    questObserverCache = o
    return o
  }

  /// Phiên của `userId` kết thúc: lượt đọc về muộn của nó không ghi gì nữa.
  func closeQuestObserver(userId: String) {
    guard let o = questObserverCache, o.userId == userId else { return }
    o.close()
    questObserverCache = nil
  }

  /// Giấc ngủ — 7 ngày (#527): `sleep_logs` + mục tiêu ngủ của hồ sơ; xoá một
  /// đêm rồi dựng lại `daily_logs`.
  func makeSleepInsights(userId: String) -> SleepInsightsBook? {
    guard let rows, let backend else { return nil }
    return SleepInsightsBook(userId: userId, store: rows, remover: SupabaseSleepLogRemover(backend: backend))
  }

  /// Vận động (#527): 14 ngày `daily_logs.steps` + mục tiêu bước theo tài khoản.
  /// Tiến bộ theo trạng thái (#527, mock bản 10): 7 ngày daily_logs, 4 tuần cân, hồ sơ.
  func makeProgressStatus(userId: String, today: LocalDate) -> ProgressStatusBook? {
    rows.map { ProgressStatusBook(userId: userId, today: today, store: $0) }
  }

  func makeStepsBook(userId: String, today: LocalDate) -> StepsBook? {
    rows.map {
      StepsBook(userId: userId, today: today, store: $0, goals: StepsGoalStore(store: UserDefaultsStore(), userId: userId))
    }
  }

  /// Hiệu chỉnh mục tiêu (#527): 35 ngày cân + 14 ngày calo / đạm + hồ sơ.
  func makeSmartGoals(userId: String, today: LocalDate) -> SmartGoalsBook? {
    rows.map {
      SmartGoalsBook(
        userId: userId, today: today, store: $0,
        memory: CalorieAdviceMemory(userId: userId, store: UserDefaultsStore()))
    }
  }

  /// Số đo cơ thể (#527): 24 lần đo `body_measurements` mới nhất.
  /// Thẻ Cân nặng của phân đoạn Cơ thể (tab Tập luyện, 14/10): `weight_logs`
  /// qua kho hàng chung + cân mục tiêu trên máy.
  func makeWeightTrend(userId: String) -> WeightTrendBook? {
    rows.map { WeightTrendBook(userId: userId, store: $0, defaults: UserDefaultsStore()) }
  }

  func makeMeasurements(userId: String) -> MeasurementsBook? {
    rows.map { MeasurementsBook(userId: userId, store: $0) }
  }

  /// Ảnh tiến trình (#527): bảng `progress_photos` + bucket riêng tư; cân / vòng
  /// eo cho tấm so sánh đọc qua `RowStore`.
  /// Đo cơ thể bằng AI trong Ảnh tiến trình (04/11): đọc `body_checks`, gọi `body-check`.
  func makeBodyChecks(userId: String) -> BodyChecksBook? {
    guard let rows, let edge else { return nil }
    return BodyChecksBook(userId: userId, store: rows, edge: edge)
  }

  func makeProgressPhotos(userId: String) -> ProgressPhotosBook? {
    guard let backend else { return nil }
    return ProgressPhotosBook(userId: userId, remote: SupabaseProgressPhotos(backend: backend), store: rows)
  }

  /// Cửa hàng Koa (#527): sổ xu + tủ đồ; mua qua `buy_mascot_item`, nhận bộ qua
  /// `claim_quest_reward`.
  func makeMascotShop(userId: String) -> MascotShopBook? {
    guard let backend else { return nil }
    let book = MascotShopBook(
      userId: userId, source: SupabaseMascotSource(backend: backend),
      wardrobe: SupabaseMascotWardrobe(backend: backend), economy: SupabaseMascotEconomy(backend: backend),
      gate: claimGate(userId: userId))
    // KOA-T57: khoá theo hạng đọc Gains đã có (cùng người), không bắt đầu ở hạng 0.
    if let now = koaGainsNow, now.userId == userId { book.gains = now.state }
    return book
  }

  /// Feed Cộng đồng (#527, lát 1): đọc `community_*` qua RLS, ảnh minh hoạ ở
  /// bucket công khai `community-art`.
  func makeCommunityFeed(userId: String) -> CommunityFeedBook? {
    guard let backend else { return nil }
    return CommunityFeedBook(userId: userId, remote: SupabaseCommunity(backend: backend))
  }

  /// Bảng kiểm duyệt Cộng đồng (#915, giai đoạn 1): hàng đợi báo cáo / kháng
  /// nghị qua RPC `mod_*`. Chỉ hỏi vai trò khi mở bảng — người thường không
  /// thấy lối vào, không một lời gọi dữ liệu quản trị nào rời máy.
  func makeModeration(userId: String) -> ModerationBook? {
    guard let backend else { return nil }
    return ModerationBook(userId: userId, remote: SupabaseModeration(backend: backend))
  }

  /// Quản trị Cộng đồng (#915, giai đoạn 2): người dùng / vai trò / nhật ký /
  /// thư viện ảnh qua RPC `admin_*`. Chỉ admin mới tải dữ liệu.
  func makeAdmin(userId: String) -> AdminBook? {
    guard let backend else { return nil }
    return AdminBook(userId: userId, remote: SupabaseModeration(backend: backend))
  }

  /// Hộp thư góp ý admin (Lát 2, Kiệt duyệt 14/12/2026): RPC `admin_feedback_*`, ảnh qua link
  /// ký tạm. Lối vào ở Cài đặt chỉ hiện với admin.
  func makeFeedbackInbox(userId: String) -> FeedbackInboxBook? {
    guard let backend else { return nil }
    return FeedbackInboxBook(userId: userId, remote: SupabaseFeedbackAdmin(backend: backend))
  }

  /// Vận hành cho admin (Kiệt 14/12/2026): bảng tình trạng, tra cứu tài khoản, hoàn lượt AI qua RPC
  /// `admin_user_ai` / `admin_refund_ai_call` / `admin_ops_health`. Lối vào chỉ hiện với admin.
  func makeAdminOps(userId: String) -> AdminOpsBook? {
    guard let backend else { return nil }
    return AdminOpsBook(userId: userId, remote: SupabaseAdminOps(backend: backend))
  }

  /// "Báo cáo của tôi" (#915, giai đoạn 2): báo cáo của chính mình qua RPC
  /// `community_my_reports()`.
  func makeMyReports(userId: String) -> MyReportsBook? {
    guard let backend else { return nil }
    return MyReportsBook(userId: userId, remote: SupabaseCommunity(backend: backend))
  }

  /// Hồ sơ cộng đồng của mình (#527, lát 2): `community_profiles` (upsert theo
  /// `user_id`) + số buổi tập / bữa ăn để mở khoá linh vật.
  func makeCommunityProfile(userId: String) -> CommunityProfileBook? {
    guard let backend else { return nil }
    return CommunityProfileBook(userId: userId, remote: SupabaseCommunity(backend: backend))
  }

  /// Một bài + bình luận (#527, lát 3): `community_posts` / `community_comments`
  /// / `community_comment_mentions` / `community_mutes` qua RLS; gửi online.
  func makeCommunityPost(userId: String, postId: String) -> CommunityPostBook? {
    guard let backend else { return nil }
    return CommunityPostBook(userId: userId, postId: postId, remote: SupabaseCommunity(backend: backend))
  }

  /// Hồ sơ cộng đồng của một người (#527, lát 5): hồ sơ / theo dõi / bài theo
  /// loại / thống kê / huy hiệu / tắt tiếng / chặn / báo cáo qua RLS + RPC.
  func makeCommunityUser(userId: String, targetId: String) -> CommunityUserBook? {
    guard let backend else { return nil }
    return CommunityUserBook(userId: userId, targetId: targetId, remote: SupabaseCommunity(backend: backend))
  }

  /// Thử thách cộng đồng (#527, lát 14): tổng quan / lịch sử qua RPC, tham
  /// gia / rời qua RLS, nhận thưởng qua `claim_community_challenge`.
  func makeCommunityChallenges(userId: String) -> CommunityChallengesBook? {
    guard let backend else { return nil }
    return CommunityChallengesBook(userId: userId, remote: SupabaseCommunity(backend: backend))
  }

  /// Chia sẻ một công thức (#527, lát 13): bữa 30 ngày + món + khẩu phần gốc,
  /// RPC `share_recipe*`.
  /// Bản ghi bữa / buổi đã đăng lên Cộng đồng (`useMySharedSessions`) — lối
  /// "Chia sẻ lên Cộng đồng" của thẻ bữa. Không đọc được → `nil` (chưa biết
  /// thì chưa hiện lối, như RN).
  func sharedPostSourceIds(userId: String) async -> Set<String>? {
    guard let backend else { return nil }
    return (try? await SupabaseCommunity(backend: backend).sharedSessionIds(me: userId)).map(Set.init)
  }

  func makeCommunityShareRecipe(userId: String, mealId: String?) -> CommunityShareRecipeBook? {
    guard let backend else { return nil }
    return CommunityShareRecipeBook(userId: userId, picked: mealId, remote: SupabaseCommunity(backend: backend))
  }

  /// Chia sẻ tiến trình (#527, lát 12): bài có tạ 90 ngày qua `historySource`
  /// (chỉ đọc), xem trước + đăng qua RPC.
  func makeCommunityShareProgress(userId: String) -> CommunityShareProgressBook? {
    guard let backend else { return nil }
    return CommunityShareProgressBook(userId: userId, remote: SupabaseCommunity(backend: backend), history: historySource)
  }

  /// Chia sẻ một buổi tập (#527, lát 11): buổi 30 ngày qua `historySource`
  /// (chỉ đọc), ảnh thư viện, RPC `share_workout*`.
  func makeCommunityShareWorkout(userId: String, sessionId: String?) -> CommunityShareWorkoutBook? {
    guard let backend else { return nil }
    return CommunityShareWorkoutBook(
      userId: userId, picked: sessionId, remote: SupabaseCommunity(backend: backend), history: historySource)
  }

  /// Quyền riêng tư Cộng đồng (#527, lát 10): cài đặt riêng, chặn / tắt
  /// tiếng, xoá mọi bài — qua RLS.
  func makeCommunityPrivacy(userId: String) -> CommunityPrivacyBook? {
    guard let backend else { return nil }
    return CommunityPrivacyBook(userId: userId, remote: SupabaseCommunity(backend: backend))
  }

  /// Hộp thông báo Cộng đồng (#527, lát 9): thông báo + hồ sơ + tên thử thách,
  /// đánh dấu đã đọc qua RPC.
  /// Xoá tài khoản qua `delete-account` (App Store 5.1.1(v)).
  var accountDeleter: (any AccountDeleter)? { backend.map { SupabaseAccountDeleter(backend: $0) } }

  /// Tài khoản có gói trả phí (plus / max) — đọc `current_tier()` (server ghi,
  /// máy chỉ đọc). Cùng luật mất mạng với `currentTier()`. Bản Debug: `ASCND_FAKE_TIER=plus`
  /// để thử giao diện gói trả phí khi chưa bán gói nào.
  func isPaid() async -> Bool {
    #if DEBUG
      if let fake = ProcessInfo.processInfo.environment["ASCND_FAKE_TIER"] { return fake != "free" }
    #endif
    return await currentTier() != .free
  }

  /// Gói hiện tại qua `current_tier()` — cùng nguồn với `isPaid()`, nhưng trả
  /// đủ ba gói để màn paywall và hàng Cài đặt hiện đúng tên gói.
  func currentTier() async -> PurchaseTier {
    // Chủ của lượt đọc, chốt TRƯỚC `await`: đổi tài khoản giữa chừng thì
    // gói của người cũ không được ghi vào gương của người mới.
    let userId = session.session?.userId
    let tier: PurchaseTier
    #if DEBUG
      if let fake = ProcessInfo.processInfo.environment["ASCND_FAKE_TIER"] {
        tier = PurchaseTier(serverValue: fake) ?? .free
        PlanAccess.shared.apply(
          serverTier: tier,
          storeConfigured: StoreProductConfig(infoDictionary: Bundle.main.infoDictionary ?? [:]).isConfigured,
          userId: userId)
        return tier
      }
    #endif
    if let backend, let raw = try? await SupabaseTier(backend: backend).current() {
      tier = PurchaseTier(serverValue: raw) ?? .free
      if let userId, session.session?.userId == userId { PlanAccess.shared.remember(tier, userId: userId) }
    } else {
      // Mất mạng không phải mất gói: giữ câu trả lời gần nhất của server, tối đa một tuần.
      tier = PlanAccess.shared.remembered(userId: userId)
    }
    // Gương khoá tính năng đi theo gói server vừa đọc (Phase 0-D): mua /
    // khôi phục xong, coordinator đọc lại tier qua đây nên khoá mở ngay.
    // Phiên đã sang người khác trong lúc đọc thì bỏ lượt ghi này; lượt làm
    // mới của người mới (đổi phiên, `ASCNDApp`) sẽ đọc gói của chính họ.
    if session.session?.userId == userId {
      PlanAccess.shared.apply(
        serverTier: tier,
        storeConfigured: StoreProductConfig(infoDictionary: Bundle.main.infoDictionary ?? [:]).isConfigured,
        userId: userId)
    }
    return tier
  }

  /// Đọc gói server vào `PlanAccess` khi mở app / đổi phiên. Chưa đăng nhập
  /// thì gói là Free và khoá chỉ bật khi cửa hàng đã cấu hình.
  func refreshPlanAccess() async {
    guard session.session?.userId != nil else {
      PlanAccess.shared.apply(
        serverTier: .free,
        storeConfigured: StoreProductConfig(infoDictionary: Bundle.main.infoDictionary ?? [:]).isConfigured,
        userId: nil)
      return
    }
    _ = await currentTier()
  }

  /// Nghe giao dịch StoreKit đẩy về trong nền (gia hạn, chờ duyệt xong, hoàn
  /// tiền): xác minh với server rồi mới cho finish. Chạy một lần mỗi lần mở
  /// app; không chạy trong UI test; chưa cấu hình product ID thì không chạy.
  func startTransactionObserving() {
    guard !observingTransactions, !Self.uiTest else { return }
    guard StoreProductConfig(infoDictionary: Bundle.main.infoDictionary ?? [:]).isConfigured else { return }
    observingTransactions = true
    Task { [weak self] in
      guard let self else { return }
      await storeKit.observeTransactions { [weak self] attempt in
        guard let self else { return .keepForRetry }
        return await self.verifyStoreUpdate(attempt)
      }
    }
  }

  /// Gửi xác minh lại mọi giao dịch StoreKit chưa finish (Devin #920): gọi khi mở app, đổi phiên, có mạng
  /// lại, về tiền cảnh. Chưa đăng nhập thì thôi — giao dịch chờ tới khi chính chủ đăng nhập.
  func reconcilePurchases() {
    guard !Self.uiTest, session.session?.userId != nil else { return }
    guard StoreProductConfig(infoDictionary: Bundle.main.infoDictionary ?? [:]).isConfigured else { return }
    Task { [weak self] in
      guard let self else { return }
      await storeKit.reconcileUnfinished { [weak self] attempt in
        guard let self else { return .keepForRetry }
        return await self.verifyStoreUpdate(attempt)
      }
    }
  }

  private func verifyStoreUpdate(_ attempt: PurchaseAttempt) async -> UpdateDisposition {
    guard let userId = session.session?.userId, let coordinator = makePurchaseCoordinator() else {
      return .keepForRetry
    }
    return await coordinator.verifyUpdate(attempt, userId: userId)
  }

  private func makePurchaseCoordinator() -> PurchaseCoordinator? {
    guard let edge else { return nil }
    let config = StoreProductConfig(infoDictionary: Bundle.main.infoDictionary ?? [:])
    return PurchaseCoordinator(
      config: config,
      client: storeKit,
      verifier: EdgePurchaseVerifier(edge: edge),
      tierSource: ClosurePurchaseTierSource(read: { [weak self] in
        guard let self else { return .free }
        return await self.currentTier()
      }))
  }

  /// Controller cho màn paywall — `nil` khi chưa đăng nhập hoặc chưa có
  /// backend (preview, đã đăng xuất): hàng Gói khi ấy không hiện.
  func makePurchaseController() -> PurchaseController? {
    guard let userId = session.session?.userId, let coordinator = makePurchaseCoordinator() else { return nil }
    let config = StoreProductConfig(infoDictionary: Bundle.main.infoDictionary ?? [:])
    return PurchaseController(coordinator: coordinator, config: config, userId: userId)
  }

  func makeCommunityInbox(userId: String) -> CommunityInboxBook? {
    guard let backend else { return nil }
    return CommunityInboxBook(userId: userId, remote: SupabaseCommunity(backend: backend))
  }

  /// Tìm người / công thức / bài (#527, lát 8): RPC tìm + theo dõi qua RLS.
  func makeCommunitySearch(userId: String, mode: CommunitySearch.Mode) -> CommunitySearchBook? {
    guard let backend else { return nil }
    return CommunitySearchBook(userId: userId, mode: mode, remote: SupabaseCommunity(backend: backend))
  }

  /// Thư viện Đã lưu (#527, lát 7): dòng lưu của mình + bài qua RLS.
  func makeCommunitySaved(userId: String) -> CommunitySavedBook? {
    guard let backend else { return nil }
    return CommunitySavedBook(userId: userId, remote: SupabaseCommunity(backend: backend))
  }

  /// Thích / lưu / menu bài (#527, lát 6): ghi thẳng server qua RLS + RPC.
  /// "Thử workout" (#527, lát 15): ghi `community_post_tries`; template do
  /// `PlanEditor.copyShared` của luồng tập tạo (màn truyền vào).
  func makeCommunityTry(userId: String) -> CommunityTryBook? {
    guard let backend else { return nil }
    return CommunityTryBook(userId: userId, remote: SupabaseCommunity(backend: backend)) { UUID().uuidString.lowercased() }
  }

  func makeCommunityPostActions(userId: String) -> CommunityPostActions? {
    guard let backend else { return nil }
    return CommunityPostActions(userId: userId, remote: SupabaseCommunity(backend: backend))
  }

  func didBecomeActive() {
    // Kết nối cũ có thể đã chết khi app ở nền / máy ngủ — mở kết nối mới (28/10).
    backend?.resetConnections()
    // Quay lại tiền cảnh: đo lại đường mạng, dò lại internet ngay.
    network.resume(Self.netPath(monitor.currentPath))
    sync.resume()
    Task { [widgets] in await widgets.refresh() }
    if let userId = session.session?.userId { Task { await publishMealWidget(userId: userId) } }
    autoSyncHealth()
    // Lần dò AI lúc mở app có thể đã hỏng vì mạng — dò lại (bỏ qua nếu đã có).
    Task { await probeAI() }
  }

  /// `useAutoHealthSync`: về tiền cảnh, đã hỏi quyền, cách lần trước ≥ 15 phút;
  /// xong thì widget đọc số mới.
  func autoSyncHealth() {
    if Self.uiTest { return }
    let user = session.session?.userId
    Task { [health, widgets] in
      await health.autoSync(userId: user, lang: Self.appLang)
      await widgets.refresh()
    }
    startHealthObserving()
  }

  /// Đồng bộ nền (18/10): Health báo có dữ liệu mới → đồng bộ rồi làm mới widget,
  /// kể cả khi app đang đóng. Chỉ khi đã kết nối; gọi lại nhiều lần cũng chỉ bật một.
  func startHealthObserving() {
    Task { [weak self, health, widgets] in
      await health.startObserving(
        userId: { self?.session.session?.userId }, lang: { Self.appLang },
        onSynced: { await widgets.refresh() })
    }
  }

  /// Ngôn ngữ chữ của app đang hiện — tên buổi tập từ đồng hồ theo nó. Theo iPhone
  /// (23/10): ngôn ngữ mà iOS chọn cho app (`preferredLocalizations`).
  static var appLang: String {
    let code = AppLanguage.shared.code ?? Bundle.main.preferredLocalizations.first ?? "en"
    return code.hasPrefix("vi") ? "vi" : code.hasPrefix("es") ? "es" : "en"
  }

  /// `Application Support/ascnd.sqlite`. Bảo vệ "tới lần mở khoá đầu tiên":
  /// app ở nền (nút ±15 của Island, vòng sync) vẫn đọc được sau khi máy khoá.
  /// Chế độ UI test (Maestro, `-uiTestFakeBackend`) — luôn `false` ở bản Release.
  static var uiTest: Bool {
    #if DEBUG
      UITestMode.isOn
    #else
      false
    #endif
  }

  private static var uiTestAuth: (any AuthAPI)? {
    #if DEBUG
      UITestMode.isOn ? UITestAuth() : nil
    #else
      nil
    #endif
  }

  private static var uiTestProber: (any ReachabilityProber)? {
    #if DEBUG
      UITestMode.isOn ? UITestReachabilityProber() : nil
    #else
      nil
    #endif
  }

  private static func databasePath() throws -> String {
    let fm = FileManager.default
    let dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    try fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dir.path)
    return dir.appendingPathComponent("ascnd.sqlite").path
  }

  /// MỘT định nghĩa "có mạng" cho cả app — vòng sync và dải báo đọc cùng một
  /// phép đo (luật 4 của `tools/net-status.mjs`): đường mạng của `NWPath` +
  /// phép dò internet của NetInfo (`NetworkObserver`, #530).
  private func applyNetwork(connected: Bool?, reachable: Bool?) {
    let usable = NetReachability.isUsable(connected: connected, internetReachable: reachable)
    let cameBack = usable && !sync.online
    sync.setOnline(usable)
    ReadRetry.shared.setOnline(usable)
    if cameBack, let userId = session.session?.userId {
      Task { await retryPendingQuests(userId: userId) }
      reconcilePurchases()
    }
    net.apply(connected: connected, internetReachable: reachable)
    if cameBack { NotificationCenter.default.post(name: .connectionReturned, object: nil) }
  }

  /// `NWPath` → loại đường mạng của `RNCConnectionState`.
  nonisolated static func netPath(_ path: NWPath) -> NetPath {
    guard path.status == .satisfied else { return NetPath(kind: .none, isExpensive: path.isExpensive) }
    let kind: NetPath.Kind =
      path.usesInterfaceType(.wifi) ? .wifi
      : path.usesInterfaceType(.cellular) ? .cellular
      : path.usesInterfaceType(.wiredEthernet) ? .ethernet
      : .other
    return NetPath(kind: kind, isExpensive: path.isExpensive)
  }

  /// "Thử lại" của dải báo (`retryNow`): ĐO lại đường mạng và dò lại internet,
  /// không tự tuyên bố đã có mạng.
  ///
  /// Đường mạng báo chưa có (audit vòng 5, 28/10): NWPathMonitor có lúc không báo
  /// lại "có mạng" sau khi mạng chập chờn — app kẹt "Offline", "Thử lại" đọc lại
  /// đúng đường cũ, chỉ mở lại app mới hết (mở lại = monitor mới). Nên thay monitor
  /// mới: nó báo đường hiện tại ngay khi chạy, qua `pathChanged` như thường.
  func retryNetwork() {
    backend?.resetConnections()
    let current = monitor.currentPath
    let s = network.refresh(Self.netPath(current))
    applyNetwork(connected: s.connected, reachable: s.reachable)
    if current.status != .satisfied { restartNetworkMonitor() }
  }

  private func restartNetworkMonitor() {
    monitor.pathUpdateHandler = nil
    monitor.cancel()
    monitor = NWPathMonitor()
    startNetworkMonitor()
  }

  /// App vào nền: huỷ phép dò đang bay mà không đổi trạng thái (iOS cắt mạng
  /// của app ở nền — một phép dò bị cắt không phải bằng chứng mất mạng).
  func didEnterBackground() {
    network.suspend()
  }

  private func startNetworkMonitor() {
    let m = monitor
    m.pathUpdateHandler = { [weak self, weak m] path in
      let next = Self.netPath(path)
      Task { @MainActor in
        // Monitor cũ đã bị thay (`restartNetworkMonitor`): bỏ lượt báo muộn của nó.
        guard let self, let m, self.monitor === m else { return }
        self.network.pathChanged(next)
      }
    }
    m.start(queue: DispatchQueue(label: "ascnd.network"))
  }
}

/// Thiếu cấu hình Supabase (Backend.xcconfig): không đăng nhập được, nói rõ.
private struct UnconfiguredAuth: AuthAPI {
  struct NotConfigured: Error {}
  func currentSession() async throws -> AuthSession? { nil }
  func stateChanges() -> AsyncStream<(AuthEvent, AuthSession?)> { AsyncStream { $0.finish() } }
  func signUp(email: String, password: String, name: String) async throws { throw NotConfigured() }
  func updatePassword(_ password: String) async throws { throw NotConfigured() }
  func signIn(email: String, password: String) async throws { throw NotConfigured() }
  func signInWithApple(identityToken: String, rawNonce: String) async throws { throw NotConfigured() }
  func resetPassword(email: String) async throws { throw NotConfigured() }
  func signOut() async throws {}
}

private struct UnconfiguredHistory: TrainingHistory {
  func sessionTimes(userId: String, since: EpochMillis) async throws -> [EpochMillis] { [] }
}

private struct UnconfiguredPerformance: PerformanceSource {
  struct NotConfigured: Error {}
  func sessions(userId: String, since: EpochMillis) async throws -> [SessionHistoryRow] { throw NotConfigured() }
}

private struct UnconfiguredHistorySource: HistorySource {
  struct NotConfigured: Error {}
  func sessions(userId: String, since: EpochMillis) async throws -> [JSONValue] { throw NotConfigured() }
}

private struct UnconfiguredRecords: RecordHistory {
  struct NotConfigured: Error {}
  func recentSessionSets(userId: String, limit: Int) async throws -> [JSONValue] { throw NotConfigured() }
}

private struct UnconfiguredExercises: ExerciseSource {
  struct NotConfigured: Error {}
  func exercises(userId: String) async throws -> [LibraryExercise] { throw NotConfigured() }
}

private struct UnconfiguredGuides: ExerciseGuideSource {
  struct NotConfigured: Error {}
  func guideRows(userId: String, id: String?) async throws -> [GuideExerciseRow] { throw NotConfigured() }
  func guideContent(exerciseId: String) async throws -> [GuideContentRow] { throw NotConfigured() }
  func guideMedia(exerciseId: String) async throws -> [MediaRow] { throw NotConfigured() }
}

private struct UnconfiguredOnboarding: OnboardingStatusSource, OnboardingWriter {
  struct NotConfigured: Error {}
  func onboardingCompleted(userId: String) async throws -> Bool? { throw NotConfigured() }
  func completeOnboarding(userId: String, row: JSONValue) async throws { throw NotConfigured() }
}

private struct UnconfiguredProfile: ProfileSource, ProfileWriter {
  struct NotConfigured: Error {}
  func profile(userId: String) async throws -> JSONValue? { throw NotConfigured() }
  func update(userId: String, row: JSONValue) async throws { throw NotConfigured() }
}

private struct UnconfiguredTemplates: TemplateSource {
  struct NotConfigured: Error {}
  func fetch(userId: String) async throws -> TemplateSnapshot { throw NotConfigured() }
}

/// Không có backend thì không gửi được — coi như mất mạng, hàng đợi giữ nguyên.
private struct UnconfiguredRemote: RemoteWriter {
  func send(_ entry: OutboxEntry) async throws(WriteFailure) { throw .offline }
}

extension AppServices {
  /// Giấc / bữa của hôm nay còn trong hàng chờ — để thẻ Hôm nay tính "xong" ngay
  /// cả lúc mất mạng (audit 28/10), như nước đã làm.
  func todayPending(userId: String, today: LocalDate) -> TodayDay.Pending {
    TodayDay.pending(sync.outbox.unsent(for: userId), userId: userId, today: today, in: .current)
  }
}

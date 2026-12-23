import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thân tab Hôm nay khi có phiên (#527) — bản thiết kế Today đã duyệt
/// (`docs/design/today`):
/// tiêu đề lớn + ngày (chuỗi ngày, avatar), khối ngày (Koa + năm ống), thẻ
/// buổi tập mang dòng sẵn sàng (`plan`, do `TodayView` vẽ), "Your day",
/// "More about today", rồi thẻ Apple Health.
///
/// Chỉ là nối dây: sổ dựng ở `AppServices`, một lần mỗi phiên (cây của tab
/// dựng lại theo `.id(userId)`), đóng khi phiên kết thúc. Thiếu cấu hình
/// Supabase thì sổ là `nil` và thẻ không hiện.
struct TodayExtras<Plan: View>: View {
  let userId: String
  /// Avatar → Cài đặt; `nil` thì không có avatar.
  var onOpenSettings: (() -> Void)?
  /// "Ghi" ở dòng Buổi tập → màn ghi buổi tay (`/log-workout`); `nil` thì nút không làm gì.
  var onLogWorkout: (() -> Void)?
  /// Thẻ buổi tập hôm nay + nút chính (`TodayView`).
  /// Nhận dòng sẵn sàng để đặt trong thẻ buổi tập (bản thiết kế Today).
  /// Nhịp "kéo để tải lại" của trang.
  var refreshTick = 0
  /// Tên buổi của hôm nay (dòng Buổi tập của "Your day"); `nil` = chưa lên lịch.
  var planName: String?
  /// "Bắt đầu buổi tập" (sang tab Tập luyện) — màn quay lại của Koa (đợt 2).
  var onStartWorkout: (() -> Void)?
  /// Mở kế hoạch tuần (Daily Plan: "Lên lịch tuần", "Xem lịch tuần"). `nil` = không có màn ấy.
  var onChoosePlan: (() -> Void)?
  /// Nhận dòng sẵn sàng để đặt trong thẻ buổi tập.
  @ViewBuilder var plan: (_ readiness: TodayReadinessRow?) -> Plan

  /// Trang đang rộng cỡ nào (iPhone / iPad dựng / iPad ngang, iPhone Duo mở).
  @Environment(\.pageWidth) private var page
  /// Màn quay lại sau ≥ 3 ngày lỡ lịch (đợt 2).
  @State private var comeback: KoaComeback?
  @State private var showsPause = false
  /// Đổi khi người dùng trả lời thẻ đầu tuần, để thẻ ẩn ngay.
  @State private var weekCoachAnswers = 0
  /// Đổi khi người dùng bỏ qua lời gợi ý Tạm nghỉ, để thẻ ẩn ngay.
  @State private var swapNudgeAnswers = 0
  @Environment(AppServices.self) private var services
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.weightUnit) private var unit
  @State private var readiness: ReadinessBook?
  @State private var biometrics: BiometricsBook?
  /// Tải tập luyện (Kiệt 11/12: chuyển từ Tiến bộ sang Hôm nay, một dòng ở "Thêm về hôm nay").
  @State private var training: TrainingCardBook?
  @State private var showsTraining = false
  @State private var awards: AwardsBook?
  @State private var mascot: MascotRoomController?
  /// Tủ đồ Koa (Koa đợt 1): Koa ở Hôm nay mặc đúng đồ đang mặc trong phòng —
  /// CÙNG sổ với phòng, nên thay đồ ở phòng là Koa ngoài này đổi theo.
  @State private var shop: MascotShopBook?
  /// Ngày đã đọc xong lần đầu: thưởng chuỗi tự về SAU đó là việc vừa làm (mừng),
  /// còn lúc mở app thì không diễn lại.
  @State private var dayLoaded = false
  /// Koa của ngày lần gần nhất — đẩy lại ra widget khi đồ đang mặc đổi.
  @State private var lastKoa: TodayDayBlock.KoaState?
  /// Điểm 7 ngày qua — chỉ để dòng sẵn sàng hiện điểm gần nhất khi hôm nay chưa có
  /// (cùng quyết định với Trợ lý, `AssistantSummary.shown`).
  @State private var trend: ReadinessTrendBook?
  /// Ba vòng hoạt động (RN `ActivityRingsCard`).
  @State private var activity: ActivityRingsBook?
  @State private var showsActivity = false
  /// Cân hôm nay cho hàng "Cân nặng" (`todo-card.tsx: weight → /log-weight`).
  @State private var weight: WeightLogger?
  /// "Như hôm qua" trên dòng Bữa ăn (17/10): sổ ghi bữa hôm nay, chỉ để đọc các
  /// bữa hôm qua và chép một chạm.
  @State private var meals: MealLogger?
  /// "Ghi cả ngày" (18/10): form một lần cho mọi việc còn thiếu.
  /// Mở "Ghi hôm nay" bằng micro (bắt đầu nghe ngay).
  /// Bữa kế tiếp theo kế hoạch ăn cho ô Bữa (19/10).
  @State private var planNext: String?
  /// Giấc đêm qua do Apple Health điền (không phải ghi tay) — ô Ngủ ghi "Apple Health".
  @State private var sleepFromHealth = false
  @State private var showsWeight = false
  @State private var showsBiometrics = false
  @State private var showsRoom = false

  #if DEBUG
    private var benchRoomReady: Bool {
      guard KoaDirectorDriver.bench != nil, let mascot, case .ready = mascot.phase else { return false }
      return true
    }

    private func openRoomForBench() {
      guard benchRoomReady, !showsRoom else { return }
      roomSource = "room"
      showsRoom = true
    }
  #endif
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  /// Mục Thông báo (16/10): hộp cộng đồng + thử thách cộng đồng chưa nhận.
  @State private var inbox: CommunityInboxBook?
  @State private var communityChallenges: CommunityChallengesBook?
  /// Tin nhắc việc đã xem (`NoticeSeen`).
  @State private var seenNotices: Set<String> = []
  /// Gói trả phí → thỉnh thoảng hiện "ASCND Intelligence" ở logo đầu trang.
  @State private var paid = false
  @State private var showsAwards = false
  @State private var showsReadiness = false
  @Environment(DeepLinkInbox.self) private var links: DeepLinkInbox?
  /// Chuyển cảnh zoom: màn con phóng ra từ dòng / Koa vừa chạm.
  @Namespace private var zoom
  @State private var roomSource = "koa"
  @State private var readinessSource = "readiness"
  @State private var biometricsSource = "bio"
  @State private var showsSteps = false
  /// Tín hiệu bữa / ngủ / sinh trắc / cân của hôm nay cho thẻ việc.
  @State private var todo: ReminderTodayBook?
  @State private var logging: TodayTodo?
  /// "+250 ml" của khối ngày.
  /// Nước của Today là CÙNG sổ với tab Dinh dưỡng (`NutritionBooks` của phiên)
  /// — ly thêm ở đây hiện ngay ở kia và ngược lại; chỉ khi không có (preview)
  /// thì Today tự dựng sổ riêng và tự đóng.
  @Environment(NutritionBooks.self) private var nutrition: NutritionBooks?
  @State private var ownWater: WaterBook?
  private var water: WaterBook? { nutrition?.water ?? ownWater }
  /// Thẻ tăng tải → Tiến bộ từng bài (Kiệt 01/11).
  @State private var showsOverload = false
  /// Màn ghi mở từ ô "Hôm nay của bạn" (id nguồn zoom); `nil` = mở từ chỗ khác, trượt lên như cũ.
  @State private var tileSource: String?
  @State private var waterNote: String?
  @State private var waterTaps = 0
  /// Tăng sau mỗi lần đọc lại ngày / ghi nhanh — Insight đọc lại theo.
  @State private var dayVersion = 0
  /// Camera món ăn / mã vạch mở thẳng từ thẻ Bữa; món tìm được chờ ở `scanned`
  /// tới khi camera đóng hẳn, rồi mở màn ghi bữa điền sẵn.
  /// Giờ ngủ quen cho nút "Ghi 23:00–7:00" trên thẻ Giấc ngủ.
  @State private var sleepHabit: (bed: SleepLog.Clock, wake: SleepLog.Clock)?
  /// Giờ dậy thật đêm qua (giấc chính hôm nay) và giờ dậy quen (`nil` khi chưa đủ đêm — khác
  /// `sleepHabit`, vốn rơi về 7:00), cho thứ tự thẻ (`DayTileOrder`).
  @State private var wakeToday: SleepLog.Clock?
  @State private var usualWake: SleepLog.Clock?
  /// Giờ tập quen của đúng thứ hôm nay, học từ các buổi đã ghi (`DayTileOrder.workoutHour`).
  @State private var weekdayWorkoutHour: Double?
  /// App vừa ở nền: lần ra tiền cảnh kế tiếp là một lần ghé mới (`KoaMomentsStore.forgetLaunch`).
  @State private var leftApp = false
  @State private var scanningFood = false
  @State private var scanningBarcode = false
  /// Giữ bằng tham chiếu (11/12): nội dung sheet được dựng từ một bản chụp cũ của view, đọc mảng
  /// `@State` ở đó ra 0 món — màn ghi bữa mở với khay trống. Lớp giữ chung luôn cho số món mới nhất.
  @State private var scanned = ScannedMeal()
  /// Tấm nhập lượng nước tuỳ chỉnh từ thẻ Nước.
  @State private var showsWaterAmount = false
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  @State private var built = false
  /// Việc chính của hôm nay (GĐ1) — `nil` khi không có `WorkoutFlow` (preview).
  @Environment(WorkoutFlow.self) private var flow: WorkoutFlow?
  @State private var dailyPlan: DailyPlanSource?
  /// Đang ghi một phương án của thẻ việc chính (dời / nghỉ / nhẹ hơn).
  @State private var planBusy = false
  /// Thí nghiệm có chủ đích đang chạy (E1, 30/11): một dòng dưới việc chính.
  @State private var koaTrial: KoaTrialState?
  @State private var planFailed = false
  /// Thứ tự thẻ "Hôm nay của bạn" đang hiện; chỉ đổi khi người dùng không nhìn (`settleDayOrder`).
  @State private var dayOrder: [DayCheckIn.Item] = []

  /// Koa, việc chính, đau cơ.
  @ViewBuilder private var mainBlocks: some View {
    // Ba việc đầu tiên cho người mới (15/10) — tự ẩn khi xong / sau 7 ngày.
    if isCurrentSession {
      TodayStartCard(
        userId: userId,
        signals: mascot.flatMap {
          TodayDay.merging($0.signals, localWaterMl: nil, pending: services.todayPending(userId: $0.userId, today: $0.today))
        },
        // Buổi tập theo lịch (Kiệt 22/10): cùng buổi với Tập luyện, không ghi riêng.
        onMeal: { logging = .meal }, onWorkout: onStartWorkout)
    }
    if let mascot, case .loading = mascot.phase {
      // Bóng đúng cỡ khối ngày (RN `TodaySkeleton part="hero"`) — không để
      // trang nhảy khi dữ liệu về, không vẽ một ngày "0 of 5" giả.
      RoundedRectangle(cornerRadius: 30, style: .continuous)
        .fill(DS.Color.foreground.swiftUI.opacity(0.05))
        .frame(height: dailyPlan != nil ? 72 : 300)
        .accessibilityLabel(Text(String(localized: "today.loading")))
    } else if let mascot, case .failed = mascot.phase {
      // RN `LoadFailed`: nói là không đọc được và cho thử lại.
      VStack(spacing: DS.Spacing.sm) {
        Text(String(localized: "async.loadFailed"))
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Button(String(localized: "common.retry")) { Task { await mascot.load() } }
          .buttonStyle(.dsPillSecondary)
          .frame(minHeight: 44)
      }
      .frame(maxWidth: .infinity)
      .padding(DS.Spacing.lg)
      .todayCard()
    }
    if let mascot, case .ready = mascot.phase {
      TodayDayBlock(
        room: mascot, localWaterMl: localWaterMl,
        onAct: act, onOpenRoom: { roomSource = "koa"; showsRoom = true }, zoom: zoom,
        profile: profile?.profile, riskHour: KoaToday.riskHour(services.habitHours, userId: userId),
        equipped: shop?.inventory.filter(\.equipped).map(\.itemKey) ?? [], reward: services.koaReward,
        onKoa: { state in publishKoa(state, mascot) }, planName: planName, compact: dailyPlan != nil)
        .todayEntrance(1)
        // Màu vầng sáng theo ĐÚNG việc kế tiếp Koa đang nói (trước tính riêng, nên ngày nghỉ vẫn sáng màu buổi tập).
        .preference(key: TodayAccentPreference.self, value: lastKoa?.next)
        // Rung NGAY lúc chạm nước (RN `Haptics.light()` trong `onPress`).
        .dsHaptic(.button, trigger: waterTaps)
      if let waterNote {
        Text(verbatim: waterNote)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    if let flow, let pause = services.koaPause(userId: userId, today: flow.today.today) {
      KoaPauseCard(pause: pause, today: flow.today.today, build: services.koaBuild) {
        Telemetry.capture(.pauseEndedEarly, KoaAnalytics.pauseEndedEarlyProps(pause, today: flow.today.today))
        services.setKoaPause(pause.ended(on: flow.today.today), userId: userId)
        dailyPlan?.recompute(services: services, flow: flow)
      }
      .todayEntrance(2)
    }
    // Evidence-Based Planning D4 (04/12): không còn thẻ gợi ý Tạm nghỉ riêng khi đổi buổi lần hai — lối Tạm nghỉ
    // nằm trong thẻ việc chính ("Tạm nghỉ vài ngày…"). `KoaSwapNudge` giữ code, không gọi.
    if let dailyPlan, let flow {
      // GĐ1: MỘT việc chính + lý do + phương án; rồi Tuần của Koa (lịch thật).
      // Các thẻ khác nằm sau việc chính, vuốt sang (Kiệt duyệt mock 28/10): thẻ đầu tuần
      // (04/11, Kiệt: "gộp lại như thẻ progressive overload"), rồi "Tăng tải hôm nay".
      let backs = stackBacks(dailyPlan, flow)
      if backs.isEmpty {
        planHero(dailyPlan, flow, hint: nil)
          .todayEntrance(2)
      } else {
        let hero = planHero(dailyPlan, flow, hint: nil)
        TodayOverloadStack(
          backs: backs, mainPeek: hero.title ?? "", mainAction: hero.primary ?? "",
          onMainAction: { primary(dailyPlan.result.action) },
          onOpenLoad: flow.insights == nil ? nil : { showsOverload = true },
          zoom: zoom
        ) { withHint in
          planHero(dailyPlan, flow, hint: withHint ? stackHint(backs) : nil)
        }
        .todayEntrance(2)
      }
      // E1 (30/11, Kiệt duyệt mock `koa-trial.html`): thí nghiệm đang chạy — một dòng + câu hỏi về hôm qua.
      // M8 (04/12, D4 / D8): Hôm nay chỉ ba vùng và Koa Lab chờ duyệt lại — thẻ hỏi hằng ngày ẩn khi lời mời tắt.
      // Trạng thái đã lưu giữ nguyên (không xoá); ngày không trả lời là "chưa biết", nên kết luận ở Tiến bộ sẽ là
      // "chưa đủ dữ liệu", không bao giờ "có hiệu ứng" (`KoaTrialTests.suppressedTrialNeverClaimsAnEffect`).
      if KoaTrial.offerEnabled, let trial = koaTrial {
        KoaTrialTodayCard(state: trial, today: flow.today.today) { day, did in
          var s = trial
          s.answers[day] = did
          KoaTrialStore.save(s, userId: userId)
          koaTrial = s
        }
      }
      // D4 (04/12): thẻ Insight (`TodayCoachSection`) rời Hôm nay — một engine nhắc thứ hai cạnh Daily Plan
      // (nói "tập nhẹ" theo điểm, nói thiếu đạm khi chưa ghi bữa). Code giữ nguyên, không gọi.
    } else {
      // Thẻ buổi tập ngay dưới khối ngày, mang dòng sẵn sàng.
      VStack(alignment: .leading, spacing: DS.Spacing.md) { plan(readinessRow) }
        .todayEntrance(2)
    }
    // D4 / D6 (04/12): thẻ "Hỏi Koa" rời Hôm nay (chat chung sắp ngừng). `TodayAskKoaCard` giữ code, không gọi.
    // RDY-02: chip đau cơ / ốm một chạm ngay dưới việc chính — một chạm là
    // điểm + kế hoạch đổi thật; đã trả lời hôm nay thì thu gọn, không hỏi lặp.
    TodaySorenessChip(userId: userId, refreshTick: refreshTick) {
      Task { await reloadDay() }
    }
    .todayEntrance(3)
    // Hai cột: bốn thẻ bên phải cao hơn hẳn, nên hàng "Thêm" về cột trái cho cân.
    if page == .wide { moreBlock }
  }

  /// "Hôm nay của bạn" và "Thêm về hôm nay".
  @ViewBuilder private var dayBlocks: some View {
    if let mascot, case .ready = mascot.phase {
      // "Hôm nay của bạn" (18/10, mock A): thay danh sách "Ngày của bạn".
      TodayDayCard(
        tiles: dayTiles(mascot), planNext: planNext,
        onExtraWorkout: onLogWorkout,
        quickWater: water == nil ? nil : (
          label: SpokenLogDisplay.water(waterStepMl, unit: services.preferences.volumeUnit),
          add: { act(.water) },
          custom: { showsWaterAmount = true }),
        quickSleep: quickSleepChip,
        mealQuick: { q in
          // Chụp / Mã vạch: mở THẲNG camera, không qua màn ghi bữa (Kiệt 22/10);
          // có món rồi mới mở màn ghi với món điền sẵn.
          switch q {
          case .mealPhoto: scanningFood = true
          case .mealScan: scanningBarcode = true
          default: logging = q
          }
        },
        weighIn: weighInRow,
        onTap: tapItem, onWeight: { showsWeight = true }, zoom: zoom)
        .todayEntrance(3)
        .onAppear { settleDayOrder() }
        .onDisappear { settleDayOrder() }
    }
    if page != .wide { moreBlock }
    // Huy chương gần đây ở tab Tiến bộ (GĐ3, Kiệt 21/10: không lặp giữa hai tab).
  }

  /// Apple Health chỉ ở Cài đặt (18/10, chủ dự án): Hôm nay không có thẻ Health —
  /// đồng bộ tự chạy (mở app + nền), người dùng không phải nghĩ tới nó.
  /// Không còn hàng nào thì không để tiêu đề "Thêm về hôm nay" đứng một mình (05/12).
  @ViewBuilder private var moreBlock: some View {
    if !moreRows.isEmpty {
      TodayMore(rows: moreRows, zoom: zoom)
        .todayEntrance(4)
    }
  }

  var body: some View {
    VStack(spacing: DS.Spacing.md) {
      header
        .todayEntrance(0)
      // iPad, iPhone Duo mở: việc chính bên trái, "Hôm nay của bạn" bên phải (22/12). iPhone: một cột như cũ.
      PageColumns { mainBlocks } trailing: { dayBlocks }
    }
    // Bữa / nước / ngủ đi qua outbox: hàng đợi vơi đi (server đã nhận) thì đọc
    // lại ngày — như `invalidateQueries` sau `onSettled` của RN.
    .onChange(of: services.sync.pendingCount) { old, new in
      if new < old {
        Task {
          // Đợi hết lượt gửi: `daily_logs` chỉ dựng lại cuối lượt (xem `NutritionTab`).
          await services.sync.settle(atMost: .seconds(5))
          await reloadDay()
        }
      }
    }
    // "Ghi hôm nay" (19/10): một màn cho cả nói, gõ và chip "như thường lệ".
    .sheet(item: $comeback) { c in
      KoaComebackView(comeback: c, planName: planName) {
        Telemetry.capture(.comebackSession)
        comeback = nil
        onStartWorkout?()
      }
      // Cao vừa nội dung (04/12): detent nửa màn cố định để thừa khoảng trống trên / dưới.
      .mediumSheet()
    }
    .sheet(isPresented: $showsPause) {
      if let flow {
        KoaPauseSheet(today: flow.today.today) { days in
          Telemetry.capture(.pauseStarted, KoaAnalytics.pauseStartedProps(days: days))
          services.setKoaPause(KoaPause(from: flow.today.today, days: days), userId: userId)
          dailyPlan?.recompute(services: services, flow: flow)
        }
      }
    }
    .fullScreenCover(isPresented: $scanningFood, onDismiss: openScanned) {
      ScanFoodView { foods in
        scanned.foods = foods
        scanned.saveAtOnce = true
      }
    }
    .fullScreenCover(isPresented: $scanningBarcode, onDismiss: openScanned) {
      ScanBarcodeView { food in
        scanned.foods = [food.mealFood(id: UUID().uuidString.lowercased())]
        scanned.saveAtOnce = false
      }
    }
    .sheet(isPresented: $showsWaterAmount) {
      WaterManualSheet(unit: services.preferences.volumeUnit) { amount in
        showsWaterAmount = false
        Task { await addWater(ml: Water.toMl(amount, services.preferences.volumeUnit)) }
      }
    }
    .sheet(item: $logging, onDismiss: {
      scanned.foods = []
      scanned.saveAtOnce = false
      tileSource = nil
      Task { await reloadDay() }
    }) { item in
      switch item {
      case .meal: LogMealView(userId: userId, prefill: scanned.foods, saveAtOnce: scanned.saveAtOnce).todayZoom(ifFrom: tileSource, in: zoom)
      case .mealPhoto: LogMealView(userId: userId, start: .photo)
      case .mealScan: LogMealView(userId: userId, start: .scan)
      // "Nhập" (Kiệt 20/12): gõ tên món ngay — không có thì "Không thấy đúng món?" mở tấm tự nhập.
      case .mealManual: LogMealView(userId: userId, start: .search)
      case .sleep:
        LogSleepView(makeLogger: { services.makeSleepLogger(userId: userId) }).todayZoom(ifFrom: tileSource, in: zoom)
      case .bio: LogBiometricsView(makeLogger: { services.makeBiometricLogger(userId: userId) })
      case .water:
        if let water {
          // Có nút Đóng (Kiệt 05/12: "thẻ này k có nút đóng") — kéo xuống vẫn đóng được.
          NavigationStack {
            WaterView(book: water)
              .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                  Button(String(localized: "common.close")) { logging = nil }
                    .accessibilityIdentifier("water.close")
                }
              }
          }
            .presentationDragIndicator(.visible)
            .todayZoom(ifFrom: tileSource, in: zoom)
        }
      case .workout, .weight: EmptyView()
      }
    }
    .navigationDestination(isPresented: $showsOverload) {
      if let flow, let insights = flow.insights {
        ExerciseInsightView(insights: insights, today: flow.today).todayZoom("overload", in: zoom)
      }
    }
    .navigationDestination(isPresented: $showsSteps) {
      if let steps = services.makeStepsBook(userId: userId, today: Self.today()) { StepsView(book: steps) }
    }
    .navigationDestination(isPresented: $showsAwards) {
      if let awards { AwardsView(book: awards, lang: services.preferences.lang) }
    }
    #if DEBUG
      // đo hiệu năng Koa (`-koaBench`): tự mở phòng khi dữ liệu Koa đã sẵn sàng
      .task(id: benchRoomReady) { openRoomForBench() }
    #endif
    .navigationDestination(isPresented: $showsRoom) {
      if let mascot {
        MascotRoomView(room: mascot, awards: awards, sharedShop: shop)
          .todayZoom(roomSource, in: zoom)
      }
    }
    .sheet(isPresented: $showsReadiness) {
      if let readiness {
        NavigationStack {
          ScrollView {
            ReadinessCardView(
              book: readiness, lang: services.preferences.lang,
              onOpenBiometrics: biometrics == nil ? nil : {
                showsReadiness = false
                showsBiometrics = true
              },
              onOpenTraining: training == nil ? nil : {
                showsReadiness = false
                showsTraining = true
              },
              startExpanded: true)
          }
          .background(DS.Color.background.swiftUI)
          .toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button(String(localized: "common.close")) { showsReadiness = false }
            }
          }
        }
        .presentationDetents([.large])
        .fullSheet()
        .presentationBackground(.regularMaterial)
        .todayZoom(readinessSource, in: zoom)
      }
    }
    .sheet(isPresented: $showsWeight) {
      LogWeightView(makeLogger: { services.makeWeightLogger(userId: userId) }) {
        Task { await weight?.load() }
      }
      .onDisappear { Task { await reloadDay() } }
      .todayZoom("weight", in: zoom)
    }
    .navigationDestination(isPresented: $showsActivity) {
      if let activity {
        ActivityRingsView(book: activity, stepsTarget: mascot?.stepsGoal ?? DailySignals.defaultStepsGoal)
          .todayZoom("activity", in: zoom)
      }
    }
    .navigationDestination(isPresented: $showsBiometrics) {
      if let biometrics { BiometricsView(book: biometrics).todayZoom(biometricsSource, in: zoom) }
    }
    .navigationDestination(isPresented: $showsTraining) {
      if let training { TrainingCardView(book: training, acwr: todayAcwr).todayZoom("training", in: zoom) }
    }
    .loadTask {
      koaTrial = KoaTrialStore.load(userId: userId)
      guard !built else { return }
      built = true
      let today = Self.today()
      services.noteKoaVisit(userId: userId, today: today)
      readiness = services.makeReadinessBook(userId: userId, date: today)
      biometrics = services.makeBiometricsBook(userId: userId)
      training = services.makeTrainingCard(userId: userId)
      awards = services.makeAwardsBook(userId: userId)
      mascot = services.makeMascotRoom(userId: userId, today: today)
      shop = services.makeMascotShop(userId: userId)
      trend = services.makeReadinessTrend(userId: userId, today: today)
      activity = services.makeActivityRings(userId: userId, today: today)
      weight = services.makeWeightLogger(userId: userId)
      todo = services.makeReminderToday(userId: userId)
      if let flow {
        // Tính NGAY từ kế hoạch đang có (cache) — không đợi các nguồn khác đọc xong.
        let source = DailyPlanSource(userId: userId)
        source.sleptShort = sleptShort
        source.recompute(services: services, flow: flow)
        dailyPlan = source
      }
      inbox = services.makeCommunityInbox(userId: userId)
      // GĐ2: thử thách cộng đồng ẩn (QĐ 5) — hộp thông báo không nhắc thử thách.
      communityChallenges = nil
      seenNotices = NoticeSeen.load(userId: userId)
      Task { paid = await services.isPaid() }
      if nutrition == nil { ownWater = services.makeWaterBook(userId: userId) }
      // Màn đầu trước, cùng lúc; chỉ việc chính chờ Koa và Gains.
      await together(
        {
          await loadKoaAndPlan()
          // Ngay sau việc chính: hồ sơ về sau mốc này thì việc chính tính lại (`onChange` của mục tiêu đạm).
          dayLoaded = true
        },
        { await todo?.refresh() },
        { await weight?.load() },
        { await loadMeals() },
        { await loadPlanNext() },
        { await shop?.load() },
        { if let nutrition { await nutrition.loadOnce() } else { await ownWater?.load() } },
        { await readiness?.load() })
      await together(
        { await trend?.load() }, { await activity?.load() }, { await biometrics?.load() }, { await training?.load() })
      await focusChecks()
      await loadNotifications()
    }
    .onChange(of: refreshTick) { _, _ in
      Task {
        await reloadDay()
        await focusChecks()
        await loadNotifications()
      }
    }
    // Chạm Koa ở widget là tới Koa (22/12, đề xuất 5.4).
    .onChange(of: services.koaRoomRequested && mascot != nil, initial: true) { _, ready in
      guard ready else { return }
      services.koaRoomRequested = false
      roomSource = "koa"
      showsRoom = true
    }
    // Màn tập vừa đóng: xét huy chương ngay, không đợi lần mở app sau (22/12, đề xuất 3.4).
    .onChange(of: services.workoutOnScreen) { _, open in
      if !open { Task { await focusChecks() } }
    }
    // Lượt tự đồng bộ (ra tiền cảnh, AppServices) xong sau lần đọc của màn.
    .onReceive(NotificationCenter.default.publisher(for: .healthSynced)) { _ in
      Task { await reloadAfterHealthSync() }
    }
    // Koa đợt 1: xu nhiệm vụ tự về (bộ quan sát của app) → đọc lại ví, báo lên cấp.
    .onChange(of: services.koaReward?.id) { _, _ in
      guard let mascot, services.koaReward?.userId == userId else { return }
      Task {
        await mascot.refreshWallet()
      }
    }
    // Koa ló lên ở tab khác mặc đúng đồ đang mặc.
    .onChange(of: questDayKey) { _, _ in syncRestDay() }
    .onChange(of: planTrigger, initial: true) { _, _ in
      noteTrainingHours()
      dailyPlan?.sleptShort = sleptShort
      if let flow { dailyPlan?.recompute(services: services, flow: flow) }
      syncRestDay()
    }
    // Hồ sơ về SAU lượt đọc đầu (audit vòng 5): đạm còn thiếu cần mục tiêu đạm của hồ
    // sơ — thiếu thì Daily Plan chọn "Xem tiến bộ", có thì "Ghi bữa sau tập". Không
    // đọc lại thì thẻ việc chính đổi qua lại giữa hai lần mở app tuỳ cái nào về trước.
    .onChange(of: profile?.profile.map { NutritionToday.macroTargets($0).protein }) { _, _ in
      guard dayLoaded else { return }
      Task { await reloadDailyPlan() }
    }
    .onChange(of: shop?.inventory, initial: true) { _, rows in
      guard let rows else { return }
      services.koaEquipped = rows.filter(\.equipped).map(\.itemKey)
      // Tủ đồ về sau câu của Koa: widget vẽ lại Koa với đúng đồ đang mặc.
      if let lastKoa, let mascot { publishKoa(lastKoa, mascot) }
    }
    // Nhắc chuỗi của Koa (đợt 2B) cần chuỗi hiện tại.
    .onChange(of: mascot?.streak, initial: true) { _, value in
      guard let value, let mascot, case .ready = mascot.phase else { return }
      services.koaStreak = (userId, value)
    }
    .onChange(of: services.sync.online) { _, online in
      // Sang ngày mới lúc mất mạng: số liệu hôm nay chưa đọc được thì đọc lại ngay.
      if online, let mascot, mascot.signalsMissing { Task { await mascot.load() } }
      // Có mạng lại: thưởng tuần nhận hỏng lúc mất mạng thì nhận ngay.
      guard online, services.koaWeek(userId: userId)?.claim == .failed else { return }
      Task { await claimKoaWeek() }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        // Trở lại sau khi rời app là một lần ghé mới: mốc đã nói thì thôi nhắc (1.3). Quên lúc TRỞ LẠI, không phải lúc
        // rời: iOS còn vẽ màn ở nền, quên sớm thì mốc kế tiếp thành "đã nhắc" mà chưa ai thấy.
        if leftApp { KoaMomentsStore.forgetLaunch() }
        leftApp = false
        foreground()
      }
      if phase == .background {
        leftApp = true
        settleDayOrder()
      }
    }
    // Để app mở qua nửa đêm: Hôm nay phải sang ngày mới ngay (24/10).
    .onNewDay { foreground() }
    // Đóng khi phiên không còn là của người này (đăng xuất / đổi tài khoản) —
    // KHÔNG ở `onDisappear`: nó chạy cả khi đẩy màn con hay đổi tab, và sổ đã
    // đóng thì không mở lại.
    .onChange(of: isCurrentSession) { _, current in
      guard !current else { return }
      readiness?.close()
      biometrics?.close()
      awards?.close()
      mascot?.close()
      shop?.close()
      trend?.close()
      activity?.close()
      weight?.close()
      meals?.close()
      todo?.close()
      ownWater?.close()
    }
  }

  // MARK: - More about today

  /// Hôm nay để LÀM (15/10, chủ dự án chọn "Chia rõ"): ba vòng, phòng linh vật.
  /// Sinh trắc học, giấc ngủ, tập luyện, xu hướng, tổng kết tuần — những thứ để
  /// HIỂU — ở tab Tiến bộ. GĐ3 (Kiệt 21/10): thực phẩm bổ sung chỉ còn ở
  /// Dinh dưỡng › Thêm.
  /// Thẻ "Hỏi Koa" chỉ khi Koa Coach có trên máy chủ.
  private var askKoa: Bool { services.isAIDeployed(.coach) }

  /// Lý do thẻ "Hỏi Koa" giữ chỗ (KOA-T08); `nil` = hiện đầy đủ hoặc ẩn (chưa deploy).
  private var askKoaPlaceholder: TodayAskKoaCard.Unavailable? {
    switch services.aiState(.coach) {
    case .unknown: .offline
    case .unhealthy: .unhealthy
    case .available, .missing: nil
    }
  }

  private var moreRows: [TodayMore.Row] {
    var rows: [TodayMore.Row] = []
    // Ba vòng (RN `ActivityRingsCard`): số vòng đã đóng hôm nay.
    if let activity, let m = activity.model(body: energyBody, stepsTarget: mascot?.stepsGoal ?? DailySignals.defaultStepsGoal) {
      rows.append(.init(
        id: "activity", title: String(localized: "ar.title"), value: "\(m.closed)/\(m.rings.count)",
        action: { showsActivity = true }))
    }
    // Phòng Koa (buddy room): D4 (04/12) gỡ hàng này vì chạm Koa ở dải đầu trang cũng mở phòng — nhưng lối
    // chạm-vào-Koa không ai thấy, phòng coi như mất (Kiệt 05/12: "fix lỗi bị mất thẻ buddy room"). Trả lại hàng.
    if let mascot, case .ready = mascot.phase {
      rows.append(.init(
        id: "room", title: String(localized: "mr.title"),
        value: String(localized: "mr.gains.points \(mascot.gains.points)"),
        action: { roomSource = "room"; showsRoom = true }))
    }
    // Tải tập luyện và Sinh trắc học: chuyển từ lưới công cụ của Tiến bộ sang đây (Kiệt 11/12).
    if training != nil {
      rows.append(.init(
        id: "training", title: String(localized: "assistant.tool.training"), value: trainingValue.text,
        tint: trainingValue.tint, action: { showsTraining = true }))
    }
    if biometrics != nil {
      rows.append(.init(
        id: "bio", title: String(localized: "assistant.tool.bio"), value: biometricsValue,
        action: { biometricsSource = "bio"; showsBiometrics = true }))
    }
    return rows
  }

  /// ACWR engine đã ghi cho hôm nay (`daily_logs.acwr`), từ thẻ sẵn sàng.
  private var todayAcwr: Double? {
    if case .ready(let day) = readiness?.phase { day.acwr } else { nil }
  }

  /// Kết luận của thẻ Tập luyện, có màu vùng (Kiệt duyệt mock 20/12): "Ổn định" / "Tăng nhanh" /
  /// "Hơi ít"…; chưa có buổi nào có gắng sức tự ghi → "Thiếu RPE" (vàng: cần làm gì đó); còn thiếu
  /// lịch sử → số buổi 7 ngày, không màu. Chưa đọc xong / chưa tập → "—".
  private var trainingValue: (text: String, tint: Color?) {
    let goal: TrainingCard.Goal = profile?.loaded == true ? .loaded(profile?.profile?.goal) : .unloaded
    guard let card = training?.card(acwr: todayAcwr, goal: goal), card.weekSessions > 0 else { return ("—", nil) }
    if card.judged { return (TrainingCardView.zoneShort(card.zone), ReadinessCardView.toneColor(card.zone.tone)) }
    if card.monthSessions > 0, card.monthRated == 0 {
      return (String(localized: "tc.short.needEffort"), ReadinessCardView.toneColor(.yellow))
    }
    return (card.weekSessions == 1 ? String(localized: "tc.sessions.one") : String(localized: "tc.sessions \(card.weekSessions)"), nil)
  }

  /// Lần đo mới nhất: nhịp tim (bpm), không có thì HRV (ms); chưa đo thì "—".
  private var biometricsValue: String {
    guard case .ready(let samples) = biometrics?.phase else { return "—" }
    if let hr = samples.last(where: { $0.hr != nil })?.hr { return "\(Int(hr.rounded())) \(String(localized: "unit.bpm"))" }
    if let hrv = samples.last(where: { $0.hrvRmssd != nil })?.hrvRmssd { return "\(Int(hrv.rounded())) ms" }
    return "—"
  }

  /// Nước trên máy của ĐÚNG ngày phòng Koa đang đọc: qua nửa đêm sổ nước và phòng sang ngày mới không cùng lúc,
  /// và số của hôm qua không được cộng vào hôm nay (1.1, 22/12).
  private var localWaterMl: Int? {
    guard let water, water.loaded, let mascot, water.date == mascot.today else { return nil }
    return water.totalMl
  }

  /// Tín hiệu của ngày gồm nước trên máy và việc còn trong hàng đợi.
  private func daySignals(_ room: MascotRoomController) -> DailySignals? {
    TodayDay.merging(
      room.signals, localWaterMl: localWaterMl, pending: services.todayPending(userId: room.userId, today: room.today))
  }

  /// Hồ sơ năng lượng cho kcal ước lượng của vòng Move (`energyProfileFrom`).
  private var energyBody: SessionEnergy.Body? {
    SessionEnergy.body(profile: profile?.profile, today: Self.today())
  }

  /// RN chạy hai việc này mỗi lần Today có focus (`useCheckAwards`,
  /// `useUpdateChallengeProgress`): huy chương vừa đủ điều kiện được trao và
  /// ăn mừng ngay, thử thách tuần nhích theo tuần đã tập — không đợi người
  /// dùng mở màn Thử thách. Cả hai an toàn khi chạy lại (`ref_key` cố định).
  private func focusChecks() async {
    let lang = services.preferences.lang
    await awards?.load()
    // `enqueueAward` của `useCheckAwards`: màn ăn mừng ở gốc app
    // (`CelebrationHost`), cùng đường với màn Huy chương.
    for key in awards?.takeUncelebrated() ?? [] {
      guard let def = Awards.def(key) else { continue }
      let text = AwardText.text(key, lang: lang)
      services.celebrations.enqueue(
        title: text?.title ?? key, description: text?.desc ?? "", icon: def.icon, tier: def.tier.rawValue,
        awardKey: key)
    }
  }

  /// Dòng sẵn sàng của thẻ buổi tập; chạm → thẻ sẵn sàng RN ở dạng mở.
  private var readinessRow: TodayReadinessRow? {
    guard let readiness else { return nil }
    return TodayReadinessRow(
        book: readiness, lang: services.preferences.lang,
        recent: (trend?.points ?? []).filter { $0.date < readiness.date }.map { ($0.date, Int($0.value.rounded())) },
        onOpen: {
          // Hiểu điểm là việc của Trợ lý (15/10, "Chia rõ"); không có hộp link
          // (preview) thì mở thẻ phân tích tại chỗ như trước.
          if let links { links.receive(.tab(.assistant)) } else {
            readinessSource = "readiness"
            showsReadiness = true
          }
        },
        zoom: zoom)
  }

  /// Nút của khối ngày / chạm ống: ngủ, bữa → màn ghi; nước → +250 ml ngay;
  /// buổi tập → buổi THEO LỊCH hôm nay ở Tập luyện (Kiệt 22/10: ô Buổi tập đồng nhất
  /// với lịch, không ghi riêng lẻ); bước đến từ Apple Health, không có nút.
  private func act(_ q: MascotRules.Quest) {
    switch q {
    case .sleep: logging = .sleep
    case .meal: logging = .meal
    case .workout: onStartWorkout?()
    case .water:
      waterTaps += 1
      Task { await addWater() }
    case .steps, .recovery: break
    }
  }

  /// Một chạm thêm mức nhanh đầu tiên của đơn vị (250 ml / 8 oz).
  private var waterStepMl: Int { Water.stepMl(services.preferences.volumeUnit) }

  /// Nút "Ghi 23:00–7:00" của thẻ Giấc ngủ. Chỉ mời khi giờ dậy quen đã qua — trước đó
  /// đêm nay chưa xong (audit 25/10).
  private var quickSleepChip: (label: String, log: () -> Void)? {
    guard let h = sleepHabit, SleepLog.wakePassed(h.wake, ref: SystemWallClock().nowMillis(), in: .current) else {
      return nil
    }
    let range = "\(ClockText.text(h.bed))–\(ClockText.text(h.wake))"
    return (label: String(localized: "day.sleep.quick \(range)"), log: { Task { await quickSleep() } })
  }

  /// Ghi nhanh giấc đêm qua theo giờ quen (Kiệt 22/10).
  private func quickSleep() async {
    guard let sleep = services.makeSleepLogger(userId: userId) else { return }
    await sleep.loadUsual()
    let outcome = await sleep.quickLog(online: services.sync.online)
    sleep.close()
    switch outcome {
    case .saved, .queued:
      AccessibilityNotification.Announcement(String(localized: "sleepLog.saved")).post()
      await reloadDay()
    default:
      logging = .sleep
    }
  }

  /// Camera đã đóng: có món thì mở màn ghi bữa với món ấy (xem rồi Lưu).
  private func openScanned() {
    guard !scanned.foods.isEmpty else { return }
    logging = .meal
  }

  private func addWater(ml: Int? = nil) async {
    guard let water else { return }
    waterNote = nil
    do {
      _ = try await water.add(amountMl: ml ?? waterStepMl, online: services.sync.online)
      AccessibilityNotification.Announcement(String(localized: "today.water.added")).post()
      dayVersion += 1
    } catch {
      waterNote = String(localized: "async.error.generic")
    }
  }

  /// Sau một lần ghi: đọc lại những gì thẻ việc, năng lượng và điểm sẵn sàng hiện.
  /// Sổ ghi bữa mới cho hôm nay (mỗi sổ chép được một lần; qua ngày thì "hôm
  /// qua" đổi theo).
  /// Ra tiền cảnh / qua nửa đêm: qua nửa đêm thì đổi ngày; không thì đọc lại
  /// điểm (đồng bộ Apple Health / ghi buổi ở nơi khác có thể vừa dựng lại hôm nay).
  private func foreground() {
    guard let readiness else { return }
    services.noteKoaVisit(userId: userId, today: Self.today())
    Task {
      let today = Self.today()
      // Koa và bốn thẻ sang ngày mới trước nhất (1.1, 22/12: trước vẫn giữ ngày hôm qua tới khi mở lại app)
      let newDay = mascot.map { $0.today != today } ?? false
      if newDay {
        // app để mở qua đêm: sang ngày cũng là một lần ghé mới
        KoaMomentsStore.forgetLaunch()
        weekdayWorkoutHour = nil
        await mascot?.move(to: today)
      }
      await together(
        { if today != readiness.date { await readiness.move(to: today) } else { await readiness.load() } },
        { await ownWater?.clockTick() },
        {
          await together({ if !newDay { await mascot?.load() } }, { await loadGains() })
          syncRestDay()
          if newDay { await reloadDailyPlan() }
        },
        { await todo?.refresh() },
        { await trend?.move(to: today) },
        { await activity?.load(today: today) },
        { await loadMeals() },
        { if newDay { await loadPlanNext() } })
      if newDay { settleDayOrder() }
      await focusChecks()
      await loadNotifications()
    }
  }

  /// Koa (tín hiệu ngày, xu) và Gains cùng lúc, rồi mới tới việc chính: nó cần giấc ngủ đêm qua, vóc dáng và lịch sử tập.
  private func loadKoaAndPlan() async {
    await together({ await mascot?.load() }, { await loadGains() })
    // Gains về trước tín hiệu ngày thì loại ngày tính lúc ấy chưa biết hôm nay đã tập hay chưa.
    syncRestDay()
    await reloadDailyPlan()
  }

  private func loadMeals() async {
    meals?.close()
    let l = services.makeMealLogger(userId: userId, date: nil, mealType: nil)
    meals = l
    await together({ await l?.loadRecents() }, { await loadNight() }, { await loadUsualTraining() })
  }

  /// Nguồn của giấc đêm qua cho ô Ngủ (cùng lượt đọc với màn ghi giấc ngủ).
  private func loadNight() async {
    guard let sleep = services.makeSleepLogger(userId: userId) else { return }
    await sleep.load()
    await sleep.loadUsual()
    sleepFromHealth = sleep.healthNight != nil
    sleepHabit = sleep.habit
    wakeToday = sleep.wakeToday
    usualWake = sleep.usual?.wake
    sleep.close()
  }

  private func loadUsualTraining() async {
    let today = Self.today()
    if let rows = await services.loadWorkoutTimes(userId: userId, today: today) {
      weekdayWorkoutHour = DayTileOrder.workoutHour(sessions: rows, on: today, in: .current)
    }
    noteTrainingHours()
  }

  /// Giờ tập của hôm nay cho mọi nơi (`AppServices.trainingClock`): giờ đặt trong lịch tuần, giờ quen của đúng thứ này.
  private func noteTrainingHours() {
    guard let flow else { return }
    let today = flow.today.today
    services.koaTrainingHours = (
      userId, today, DayTileOrder.plannedWorkoutHour(flow.today.library, on: today), weekdayWorkoutHour)
  }

  /// Đêm qua ngủ ít (cùng ngưỡng với mặt mệt của Koa): thẻ việc chính mời bản nhẹ hơn (2.1).
  private var sleptShort: Bool {
    #if DEBUG
      if KoaToday.forced?.reason == .shortSleep { return true }
    #endif
    guard let mascot, let slept = daySignals(mascot)?.sleepMinutes else { return false }
    return slept > 0 && slept < KoaMood.shortSleepMinutes
  }

  private func reloadDay() async {
    // Thẻ "Hôm nay của bạn" đọc từ `mascot` (tín hiệu ngày): đọc nó TRƯỚC và vẽ lại ngay. Trước 18/12
    // nó đứng sau bữa gần đây / giấc ngủ / giờ tập / kế hoạch / việc — ghi giấc xong thẻ chờ cả
    // chuỗi ấy mới đổi (Kiệt: "thẻ giấc ngủ khi log thì phản hồi chậm").
    await mascot?.load()
    dayVersion += 1
    // Phần còn lại cùng lúc: việc chính chỉ chờ Gains, không chờ cả chuỗi.
    await together(
      {
        await loadGains()
        await reloadDailyPlan()
      },
      { await loadMeals() },
      { await loadPlanNext() },
      { await todo?.refresh() },
      { if let nutrition { await nutrition.refresh() } else { await ownWater?.refresh() } },
      { await readiness?.load() },
      { await biometrics?.load() },
      { await training?.load() },
      // Buổi vừa ghi đổi phút của vòng Tập luyện.
      { await activity?.load(today: Self.today()) })
    dayVersion += 1
  }

  /// Tuần của Koa theo lịch đã áp — cùng nguồn với dải và với lượt nhận thưởng.
  private var koaWeekState: KoaWeek.State? {
    guard let flow else { return nil }
    return KoaWeek.state(
      today: flow.today.today, library: flow.today.library, trained: flow.today.trained,
      paused: services.koaPausedDay(userId: flow.today.userId, today: flow.today.today), walkOnly: KoaWeek.walkOnly(services.koaGainsHistory?.days))
  }

  // MARK: - Thẻ đầu tuần (KoaWeekCoach, 03/11)

  private struct WeekCoach {
    let monday: LocalDate
    let kind: KoaWeekCoach.Kind
    let lastWeek: KoaWeekCoach.LastWeek
    let highlight: ExerciseCompare.Item?
    let targets: [OverloadPlan.Item]
  }

  private func weekCoachKey(_ monday: LocalDate) -> String { "koa.weekcoach.\(userId).\(monday)" }

  private func answerWeekCoach(_ monday: LocalDate) {
    if AppServices.uiTest {
      WeekCoachUITest.answers.insert(weekCoachKey(monday))
    } else {
      UserDefaults.standard.set(true, forKey: weekCoachKey(monday))
    }
    weekCoachAnswers += 1
  }

  /// Thẻ đầu tuần, nằm sau việc chính (`stackBacks`).
  private func weekCoachCard(_ flow: WorkoutFlow) -> KoaWeekCoachCard? {
    guard let coach = weekCoach(flow) else { return nil }
    return KoaWeekCoachCard(
      kind: coach.kind, lastWeek: coach.lastWeek, highlight: coach.highlight, targets: coach.targets,
      cue: services.trainingCue(userId: userId), build: services.koaBuild,
      accept: {
        answerWeekCoach(coach.monday)
        // Lưu lựa chọn rồi dựng lại buổi hôm nay đã tải sẵn (Devin #1001), sau đó mới tính lại việc chính.
        Task {
          switch coach.kind {
          // KOA-T04 (Kiệt 21/11): tạ giảm thật theo hệ số trên thẻ.
          case .light(let f): await flow.setLighterWeek(through: coach.monday.adding(days: 6), loadFactor: f)
          // KOA-T23 (Kiệt 19/11: "nối thật vào buổi sau"): mục tiêu tăng tải vào các buổi tuần này.
          case .progress: await flow.setProgressWeek(coach.targets)
          case .steady, .paused: break
          }
          dailyPlan?.recompute(services: services, flow: flow)
        }
      },
      keep: { answerWeekCoach(coach.monday) })
  }

  /// Thẻ nằm sau việc chính, theo thứ tự (04/11): thẻ đầu tuần — sống vài ngày, chờ một câu
  /// trả lời — rồi "Tăng tải hôm nay". Việc chính đang tải: chưa chồng gì.
  private func stackBacks(_ dailyPlan: DailyPlanSource, _ flow: WorkoutFlow) -> [TodayOverloadStack<TodayPlanHero>.Back] {
    guard dailyPlan.result.action != .loading else { return [] }
    var backs: [TodayOverloadStack<TodayPlanHero>.Back] = []
    if let coach = weekCoachCard(flow) { backs.append(.coach(coach)) }
    if let overload = overloadItems(dailyPlan.result, flow) { backs.append(.load(overload)) }
    return backs
  }

  /// Dòng "vuốt để xem" của bản đo khung — thẻ trên không vẽ nó, dải của thẻ sau nằm vào chỗ ấy.
  private func stackHint(_ backs: [TodayOverloadStack<TodayPlanHero>.Back]) -> (text: String, up: Bool) {
    for case .load(let items) in backs {
      let ups = items.filter(\.advice.isUp).count
      if ups > 0 { return (String(localized: "ov.hint.ready \(ups)"), true) }
    }
    return (String(localized: "ov.hint.none"), false)
  }

  private func weekCoach(_ flow: WorkoutFlow) -> WeekCoach? {
    _ = weekCoachAnswers
    let today = flow.today.today
    guard let library = flow.today.library else { return nil }
    let monday = today.weekStart
    let answered = AppServices.uiTest
      ? WeekCoachUITest.answers.contains(weekCoachKey(monday)) : UserDefaults.standard.bool(forKey: weekCoachKey(monday))
    // KOA-T23 (Kiệt 19/11): đang Tạm nghỉ thì thẻ nói lời nhẹ nhàng (trước đây biến mất), một lần mỗi tuần.
    if services.koaPause(userId: userId, today: today) != nil {
      guard !answered else { return nil }
      return WeekCoach(
        monday: monday, kind: .paused, lastWeek: .init(planned: 0, done: 0), highlight: nil, targets: [])
    }
    // Tuần trước trừ ngày Tạm nghỉ: tuần nghỉ có chủ đích không thành "lỡ buổi" → tuần nhẹ sai.
    let last = KoaWeek.state(
      today: today.adding(days: -7), library: library, trained: flow.today.trained,
      paused: services.koaPausedDay(userId: flow.today.userId, today: today), walkOnly: KoaWeek.walkOnly(services.koaGainsHistory?.days))
    let lastWeek = KoaWeekCoach.LastWeek(planned: last?.target ?? 0, done: last?.done ?? 0)
    guard KoaWeekCoach.shows(today: today, lastWeek: lastWeek, answered: answered),
      let insights = flow.insights, insights.loaded
    else { return nil }
    var seen = Set<String>()
    var templates: [WorkoutTemplate] = []
    for i in 0..<7 {
      let d = monday.adding(days: i)
      if d >= today, let t = library.plan(for: d, today: today).template, seen.insert(t.id).inserted { templates.append(t) }
    }
    var names = Set<String>()
    let targets = templates.flatMap { t in
      OverloadPlan.items(
        template: t, insight: { insights.insight(for: $0) }, last: { insights.history(for: $0).last },
        previous: { insights.history(for: $0).dropLast().last }, stepKg: OverloadPlan.stepKg(unit))
    }.filter { names.insert($0.name).inserted }
    let lastMonday = monday.adding(days: -7)
    let compared = targets.compactMap { ExerciseCompare.item(insights.history(for: $0.name)) }
      .filter { $0.last.date >= lastMonday && $0.last.date < monday }
    // Ngày lịch kể từ buổi gần nhất (mất tập) — định nghĩa chung `calendarDaysOff` (D3).
    let daysOff = services.koaGainsNow.flatMap { $0.userId == userId ? $0.state : nil }?.calendarDaysOff(today: today) ?? 0
    return WeekCoach(
      monday: monday,
      kind: KoaWeekCoach.decide(
        lastWeek: lastWeek, daysOff: daysOff, targets: targets,
        caution: services.trainingCaution(userId: userId, today: today)),
      lastWeek: lastWeek, highlight: ExerciseCompare.headline(compared),
      targets: KoaWeekCoach.shownTargets(targets))
  }

  // MARK: - Gợi ý Tạm nghỉ khi đổi buổi lần thứ hai (03/11)

  private func swapNudgeKey(_ today: LocalDate) -> String {
    "koa.swapnudge.\(userId).\(WeeklyChallenges.weekStart(today))"
  }

  @ViewBuilder private func swapNudge(_ flow: WorkoutFlow) -> some View {
    let today = flow.today.today
    let _ = swapNudgeAnswers
    if mascot?.questDay == .extraSwap, services.koaPause(userId: userId, today: today) == nil,
      !UserDefaults.standard.bool(forKey: swapNudgeKey(today))
    {
      KoaSwapNudge(
        build: services.koaBuild, pause: { showsPause = true },
        dismiss: {
          UserDefaults.standard.set(true, forKey: swapNudgeKey(today))
          swapNudgeAnswers += 1
        })
      .todayEntrance(2)
    }
  }

  // MARK: - Việc chính (Daily Plan, GĐ1)

  private func reloadDailyPlan() async {
    guard let dailyPlan, let flow else { return }
    await dailyPlan.reloadData(services: services, profile: profile?.profile, flow: flow)
    noteComeback(dailyPlan.result)
    await claimKoaWeek()
  }

  /// Tuần của Koa (GĐ2): đủ tuần thì nhận +50 xu, một lần mỗi tuần. Nhận bù tuần
  /// trước nếu đủ tuần lúc mất mạng; nhận hỏng thì thử lại khi có mạng
  /// (`onChange(of: services.sync.online)`), không chờ lần mở app sau.
  private func claimKoaWeek() async {
    guard let week = services.koaWeek(userId: userId) else { return }
    var coins = 0
    if let flow {
      let lastWeek = KoaWeek.state(
        today: flow.today.today.adding(days: -7), library: flow.today.library, trained: flow.today.trained,
        paused: services.koaPausedDay(userId: flow.today.userId, today: flow.today.today), walkOnly: KoaWeek.walkOnly(services.koaGainsHistory?.days))
      coins += await week.claimMissed(lastWeek) ?? 0
    }
    // Chỉ lượt VỪA nhận mới mới mừng (KOA-T05) — `.justClaimed` còn giữ để thẻ hiện,
    // không phải tín hiệu mừng lại mỗi lần tải lại Hôm nay.
    coins += await week.claimIfComplete(koaWeekState) ?? 0
    guard coins > 0 else { return }
    services.noteKoaReward(userId: userId, amount: coins, seen: dayLoaded, source: KoaWeek.key)
    await mascot?.refreshWallet()
  }

  /// Thứ làm kết quả đổi mà không cần đọc lại server: kế hoạch, buổi, Gains.
  private var planTrigger: PlanTrigger? {
    guard let flow else { return nil }
    return PlanTrigger(
      library: flow.today.library, trained: flow.today.trained, today: flow.today.today,
      phase: flow.session?.phase, gains: services.koaGainsNow?.state, sleptShort: sleptShort)
  }

  struct PlanTrigger: Equatable {
    let library: TemplateSnapshot?
    let trained: Set<LocalDate>
    let today: LocalDate
    let phase: WorkoutSessionController.Phase?
    let gains: KoaGains.State?
    let sleptShort: Bool
  }

  private func primary(_ action: DailyPlan.Action) {
    switch action {
    case .loading: break
    case .resume: onStartWorkout?()
    case .start:
      // Buổi bù (29/11): chạm Bắt đầu = đồng ý dời buổi lỡ sang hôm nay, như dời tay, rồi tập.
      guard let flow, case .makeUp(let from) = dailyPlan?.result.reason else { onStartWorkout?(); return }
      Task {
        planBusy = true
        planFailed = false
        defer { planBusy = false }
        do {
          try await flow.plan?.postpone(date: from, to: flow.today.today)
          Telemetry.capture(.reflowAccepted)
        } catch {
          planFailed = true
          return
        }
        dailyPlan?.recompute(services: services, flow: flow)
        onStartWorkout?()
      }
    case .comeback:
      // Bản gợi ý theo số ngày nghỉ; đã chọn một bản rồi thì giữ bản ấy.
      guard let flow, let days = dailyPlan?.result.reason.returningDays,
        !flow.today.lighterToday, !flow.today.shortToday
      else { onStartWorkout?(); return }
      let variant: TodayVariant = switch DailyPlan.comebackStep(daysOff: days) {
      case .asBefore: .full
      case .lighter: .lighter
      case .short: .short
      }
      Task {
        planBusy = true
        defer { planBusy = false }
        if variant != .full { _ = await flow.setVariantToday(variant) }
        onStartWorkout?()
      }
    case .setUpWeek, .nextSession: onChoosePlan?()
    case .postWorkoutMeal: logging = .meal
    case .progress, .recovery:
      roomSource = "koa"
      showsRoom = true
    case .logFree: onLogWorkout?()
    }
  }

  private func alternative(_ alt: DailyPlan.Alternative, _ flow: WorkoutFlow) {
    switch alt {
    case .lighter:
      Task {
        planBusy = true
        defer { planBusy = false }
        // Chỉ buổi CHƯA chạm mới đổi được; buổi đang dở giữ nguyên.
        _ = await flow.setLighterToday(true)
        onStartWorkout?()
      }
    case .postpone(let to):
      runPlanEdit { try await flow.plan?.postpone(date: flow.today.today, to: to) }
    case .makeRest:
      runPlanEdit { try await flow.plan?.makeRest(date: flow.today.today) }
    case .logFree: onLogWorkout?()
    case .viewSession: onStartWorkout?()
    case .viewPlan: onChoosePlan?()
    case .keepPlan:
      DailyPlanSource.declineReflow(userId: userId, on: flow.today.today)
      Telemetry.capture(.reflowDeclined)
      dailyPlan?.recompute(services: services, flow: flow)
    case .fullSession:
      Task {
        planBusy = true
        defer { planBusy = false }
        _ = await flow.setVariantToday(.full)
        onStartWorkout?()
      }
    }
  }

  private func runPlanEdit(_ edit: @escaping () async throws -> Void) {
    Task {
      planBusy = true
      planFailed = false
      defer { planBusy = false }
      do {
        try await edit()
      } catch {
        planFailed = true
      }
      if let flow { dailyPlan?.recompute(services: services, flow: flow) }
    }
  }

  /// "Quay lại" (luật ④) thay màn quay lại dạng sheet (Kiệt 21/10): đo một lần mỗi
  /// đợt nghỉ, không hiện thêm màn nào.
  private func noteComeback(_ result: DailyPlan.Result) {
    guard case .comeback = result.action, let s = services.koaGainsNow?.state,
      let key = KoaSchedule.comebackKey(s)
    else { return }
    let seen = "ascnd_koa_comeback.\(userId)"
    guard UserDefaults.standard.string(forKey: seen) != key else { return }
    UserDefaults.standard.set(key, forKey: seen)
    Telemetry.capture(.comebackShown, ["days": String(min(s.missedDays, 30))])
  }

  // MARK: - Đầu trang

  /// Đầu trang như RN (`(tabs)/index.tsx`): logo ASCND; phải là chuông Thông báo
  /// (16/10, thay viên chuỗi ngày) và avatar (→ Cài đặt). Không có dòng thứ / ngày
  /// (chủ dự án, 13/10).
  private var header: some View {
    HStack(alignment: .center, spacing: DS.Spacing.sm) {
      BrandLockup(paid: paid)
      Spacer(minLength: 0)
      headerActions
    }
  }

  /// Chuông và avatar chung một viên kính, như nhóm nút trên thanh công cụ của hệ thống.
  private var headerActions: some View {
    HStack(spacing: 0) {
      // Chuông thay viên chuỗi ngày (16/10, chủ dự án); chuỗi vẫn ở phòng Koa, và
      // chuỗi sắp đứt thành một tin nhắc việc trong Thông báo.
      if let inbox {
        let notices = AppNotice.of(mascot)
        let current = NoticeSeen.keys(
          notices: notices, challengeIds: communityChallenges?.pending.map(\.id) ?? [], day: "\(Self.today())")
        NavigationLink {
          CommunityInboxView(book: inbox, challenges: communityChallenges, notices: notices) { _ in
            roomSource = "room"
            showsRoom = true
          }
          // Mở màn = đã xem mọi tin nhắc việc đang có (tin cộng đồng đánh dấu qua RPC).
          .onAppear {
            seenNotices.formUnion(current)
            NoticeSeen.save(seenNotices, userId: userId)
          }
        } label: {
          // Chấm chỉ khi có tin CHƯA ĐỌC (16/10, chủ dự án).
          NotificationBell(dot: inbox.hasNew || !current.isSubset(of: seenNotices))
        }
        .buttonStyle(TodayPressStyle())
      }
      if let onOpenSettings {
        AccountAvatar(
          initials: AccountInitials.of(name: profile?.profile?.name, email: services.session.session?.email),
          action: onOpenSettings)
      }
    }
    .todayGlass(cornerRadius: 22, solid: reduceTransparency)
  }

  /// Chấm trên chuông: thông báo cộng đồng + thử thách đạt mà chưa nhận.
  private func loadNotifications() async {
    let lang = AppServices.appLang
    await inbox?.load(lang: lang)
    await communityChallenges?.load(lang: lang)
  }

  private var isCurrentSession: Bool { services.session.session?.userId == userId }

  /// Sau một lượt đồng bộ Apple Health: điểm, xu hướng VÀ các ống của Koa
  /// (bước chân đọc từ `daily_logs` qua phòng linh vật) — trước đây ống bước
  /// không đọc lại nên giữ số cũ tới lần ra tiền cảnh sau (15/10).
  // MARK: - Hôm nay của bạn (18/10)

  private func dayStates(_ room: MascotRoomController) -> [DayCheckIn.Item: DayCheckIn.State] {
    let s = daySignals(room)
    let goal = room.stepsGoal
    func done(_ q: MascotRules.Quest) -> Bool { s?.done(q, stepsGoal: goal) ?? false }
    return DayCheckIn.states(
      sleepDone: done(.sleep), mealDone: done(.meal), waterMl: s?.waterMl ?? 0,
      waterTargetMl: TodayDay.waterTarget(s), workoutDone: done(.workout) || KoaMood.planTrained(dailyPlan?.result),
      // ốm / tạm nghỉ vào ngày có lịch tập: hôm nay là ngày nghỉ, không phải việc còn thiếu (1.2)
      workoutPlanned: planName != nil && !KoaMood.planRests(dailyPlan?.result))
  }

  private func dayTiles(_ room: MascotRoomController) -> [TodayDayCard.Tile] {
    let states = dayStates(room)
    let s = daySignals(room)
    let num = { (v: Double) in v.formatted(.number.precision(.fractionLength(0)).locale(.app)) }
    let todo = String(localized: "day.tile.todo")
    let sleepMin = Int((s?.sleepMinutes ?? 0).rounded())
    let sleep = states[.sleep] == .done
      ? (sleepMin > 0 ? String(localized: "today.d.sleep \(sleepMin / 60) \(sleepMin % 60)") : String(localized: "today.tube.done"))
      : todo
    let yMeals = meals?.yesterdayMeals ?? []
    // Kèm mục tiêu như thẻ Nước (Kiệt 20/12: "thêm kcal mục tiêu nữa để người dùng nhìn thông tin
    // nhanh hơn khi lười"): "720 / 2.600 kcal".
    let kcalTarget = NutritionToday.calorieTarget(profile?.profile)
    let meal = states[.meal] == .done
      ? "\(num(s?.kcal ?? 0)) / \(num(kcalTarget)) kcal"
      : yMeals.isEmpty ? todo : String(localized: "day.tile.yesterday \("\(num(yMeals.reduce(0) { $0 + $1.kcal })) kcal")")
    let yWater = water.flatMap { DayCheckIn.yesterdayWaterMl($0.week, today: Self.today()) }
    let unit = services.preferences.volumeUnit
    let waterText = states[.water] == .done || states[.water] == .partial
      ? Water.progressLabel(ml: s?.waterMl ?? 0, targetMl: TodayDay.waterTarget(s), unit, locale: .app)
      : yWater.map { String(localized: "day.tile.yesterday \(SpokenLogDisplay.water($0, unit: unit))") } ?? todo
    let workout: String
    switch states[.workout] {
    case .done: workout = String(localized: "today.tube.done")
    case .rest: workout = String(localized: "day.tile.restDay")
    default: workout = planName ?? todo
    }
    let tiles: [TodayDayCard.Tile] = [
      .init(
        item: .sleep, state: states[.sleep] ?? .todo,
        detail: sleepFromHealth && states[.sleep] == .done ? "\(sleep) · \(String(localized: "hs.title"))" : sleep),
      // Một bữa chưa phải "xong" (Kiệt 18/12): dưới mục tiêu calo thì "✓ Đã ghi" như thẻ Nước.
      .init(
        item: .meal, state: states[.meal] ?? .todo, detail: meal,
        belowGoal: (s?.kcal ?? 0) < kcalTarget),
      .init(
        item: .water, state: states[.water] ?? .todo, detail: waterText,
        belowGoal: (s?.waterMl ?? 0) < TodayDay.waterTarget(s)),
      .init(item: .workout, state: states[.workout] ?? .todo, detail: workout),
    ]
    // Kiệt 30/11: thứ tự theo lịch riêng + giờ thực (`DayTileOrder`), nhưng chỉ ĐỔI khi người
    // dùng không nhìn (`settleDayOrder`): log xong thẻ ở yên chỗ để còn bấm tiếp.
    let order = dayOrder.count == tiles.count ? dayOrder : desiredDayOrder(room)
    return order.compactMap { item in tiles.first { $0.item == item } }
  }

  /// Thứ tự thẻ nên có lúc này (`DayTileOrder`). Giờ dậy: giờ dậy thật đêm qua (giấc chính hôm
  /// nay) → giờ dậy quen của các đêm đã ghi → giờ dậy tự lưu trong hồ sơ → 7:00. Giờ tập: đồng hồ chung
  /// với Koa (`AppServices.trainingClock`, 2.3).
  private func desiredDayOrder(_ room: MascotRoomController) -> [DayCheckIn.Item] {
    let s = daySignals(room)
    let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
    var now = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60
    #if DEBUG
      if let h = UITestMode.dayHour { now = h }
    #endif
    let p = profile?.profile
    let hour = { (c: SleepLog.Clock) in Double(c.hour) + Double(c.minute) / 60 }
    let wake = wakeToday.map(hour) ?? usualWake.map(hour)
      ?? (p?.sleepTargetWaketimeSet == true ? DayTileOrder.hour(p?.sleepTargetWaketime) : nil)
      ?? DayTileOrder.defaultWakeHour
    // Giờ đặt cho đúng thứ này trong lịch tuần thắng mọi giờ khác (Kiệt 03/12).
    let clock = services.trainingClock(userId: room.userId, today: room.today)
    let workout = Double(clock.hour) + Double(clock.minute) / 60
    return DayTileOrder.order(.init(
      now: now, wake: wake, workout: workout,
      states: dayStates(room), waterMl: s?.waterMl ?? 0, waterTargetMl: TodayDay.waterTarget(s),
      kcal: s?.kcal ?? 0, kcalTarget: NutritionToday.calorieTarget(p)))
  }

  /// Áp thứ tự mới lúc người dùng không nhìn thẻ: thẻ hiện ra (mở trang / quay lại tab /
  /// lần mở sau), thẻ khuất (rời trang / đổi tab) và app vào nền.
  private func settleDayOrder() {
    guard let mascot, case .ready = mascot.phase else { return }
    dayOrder = desiredDayOrder(mascot)
  }

  /// Ô ghi cân trong thẻ: luôn hiện (Kiệt 03/12, thay thanh "Kể cho Koa…").
  private var weighInRow: (detail: String, done: Bool)? {
    let kg = weight?.todayKg
    let weighed = todo?.signals.weighed ?? (kg != nil)
    let line = kg.map { "\(OnboardingRuler.fixed1(unit.display($0), locale: .app)) \(unit.label)" }
      ?? (weighed ? String(localized: "today.tube.done") : String(localized: "today.d.weight.none"))
    return (line, weighed)
  }

  private func tapItem(_ item: DayCheckIn.Item) {
    // Bữa / Ngủ / Nước mở từ ô: màn ghi phóng ra từ ô ấy. Buổi tập đi đường riêng (mở buổi tập).
    tileSource = item == .workout ? nil : "tile.\(item)"
    switch item {
    case .sleep: act(.sleep)
    case .meal: act(.meal)
    // Thẻ Nước mở màn Nước (chọn lượng); "+ 8 oz" trên thẻ mới là ghi nhanh.
    case .water: logging = .water
    case .workout: act(.workout)
    }
  }

  /// Bữa kế tiếp của kế hoạch ăn hôm nay (chưa ghi), cho ô Bữa.
  private func loadPlanNext() async {
    guard let p = await TodayMealPlan.load(services, userId: userId), let meal = p.openMeals.first else {
      planNext = nil
      return
    }
    let foods = p.planned(meal).map(\.name).joined(separator: ", ")
    planNext = String(localized: "day.plan.next \(DiaryView.mealName(meal)) \(foods)")
  }

  private func planHero(
    _ dailyPlan: DailyPlanSource, _ flow: WorkoutFlow, hint: (text: String, up: Bool)?
  ) -> TodayPlanHero {
    TodayPlanHero(
      result: dailyPlan.result, lighterOn: flow.today.lighterToday, lighterLoad: flow.today.loadFactorToday,
      shortOn: flow.today.shortToday, builtMinutes: Self.builtMinutes(flow),
      lastSession: services.koaGainsNow?.state.lastSession, busy: planBusy, failed: planFailed,
      overloadHint: hint, onPrimary: { primary(dailyPlan.result.action) }, onAlternative: { alternative($0, flow) },
      onPause: dailyPlan.result.action.session == nil ? nil : { showsPause = true },
      evidence: dailyPlan.input.flatMap { PlanEvidence.explain(dailyPlan.result, input: $0) },
      sleep: KoaMood.SleepWindow(profile: profile?.profile),
      postponeTo: dailyPlan.input.flatMap { $0.canReschedule ? $0.postponeTo : nil }, sleptShort: sleptShort)
  }

  /// Bài của buổi hôm nay + tăng tải (`OverloadPlan`). `nil` (chỉ còn thẻ việc chính):
  /// không phải ngày tập theo lịch / đang tập dở, buổi tập nhẹ / ngắn, phân tích chưa
  /// tải, hay chưa bài nào từng được ghi.
  private func overloadItems(_ r: DailyPlan.Result, _ flow: WorkoutFlow) -> [OverloadPlan.Item]? {
    let session: DailyPlan.Session
    switch r.action {
    case .start(let s), .resume(let s): session = s
    default: return nil
    }
    guard !flow.today.lighterToday, !flow.today.shortToday, let insights = flow.insights, insights.loaded,
      let template = flow.today.library?.templates.first(where: { $0.id == session.templateId })
    else { return nil }
    var low = false
    if case .lowRecovery = r.reason { low = true }
    let items = OverloadPlan.items(
      template: template, insight: { insights.insight(for: $0) }, last: { insights.history(for: $0).last },
      previous: { insights.history(for: $0).dropLast().last }, stepKg: OverloadPlan.stepKg(unit), lowRecovery: low)
    return items.contains { $0.advice != .notEnough(sessions: 0) } ? items : nil
  }

  /// Widget Koa (đợt 2C): CÙNG Koa, câu và con số "xong hôm nay" như trang này.
  private func publishKoa(_ state: TodayDayBlock.KoaState, _ room: MascotRoomController) {
    lastKoa = state
    let states = dayStates(room)
    let progress = DayCheckIn.progress(states)
    let checks = DayCheckIn.Item.allCases.map { item -> String in
      switch states[item] {
      case .done: "done"
      case .rest: "rest"
      // đã uống một ít thì chưa phải xong
      case .partial, .todo, nil: "todo"
      }
    }
    services.koaWidget.publish(.init(
      userId: userId, mascotId: services.preferences.mascotSelected,
      // ảnh "ban ngày" của widget còn dùng tới sáng mai: không vẽ Koa buồn ngủ vào đó
      emotion: state.emotion == .drowsy ? .idle : state.emotion,
      equipped: shop?.inventory.filter(\.equipped).map(\.itemKey) ?? [], line: state.line,
      next: state.next.map(TodayDayBlock.action), done: progress.done, total: progress.total,
      streak: room.streak.count, day: room.today, weekDone: koaWeekState?.done,
      weekTarget: koaWeekState?.target, checks: checks,
      nextQuest: state.next, level: room.level, build: room.gains.rank, gains: room.gains.points,
      sleep: KoaMood.SleepWindow(profile: profile?.profile), reason: state.reason, allDone: state.allDone,
      askUntil: KoaSchedule.askEnds(
        services.trainingClock(userId: userId, today: room.today), sleep: KoaMood.SleepWindow(profile: profile?.profile)),
      waterMl: Int((daySignals(room)?.waterMl ?? 0).rounded()),
      waterTargetMl: Int(TodayDay.waterTarget(daySignals(room)).rounded(.up))))
    if let w = koaWeekState {
      let changed = services.koaWeekNow.map { $0.done != w.done || $0.target != w.target || $0.weekStart != w.weekStart } ?? true
      services.koaWeekNow = (userId, w.weekStart, w.done, w.target)
      // Widget Phong độ đọc cùng số — vẽ lại khi tuần đổi.
      if changed { services.dailyPlanChanged() }
    }
  }

  /// Gains (#527 đợt 1): vóc dáng / hạng của Koa từ lịch sử tập, cho mọi Koa của
  /// người dùng (`services.koaBuild`) và cho màn kết thúc buổi tập.
  private func loadGains() async {
    guard let mascot else { return }
    syncRestDay()
    guard let r = await services.loadKoaGains(userId: userId) else { return }
    // Lượt đọc chạy riêng (không huỷ theo màn) → có thể về sau khi đăng xuất / đổi tài khoản:
    // không ghi hạng của phiên cũ vào dịch vụ dùng chung (vóc dáng Koa của tài khoản kế tiếp).
    guard services.session.session?.userId == userId else { return }
    mascot.gains = r.state
    // KOA-T57: cửa hàng dùng chung (phòng, Hôm nay) đổi theo Gains vừa đọc — không khoá nhầm ở hạng 0.
    shop?.gains = r.state
    services.koaBuild = r.state.rank
    services.koaGainsNow = (userId, r.state, r.week)
    services.koaLastSessionAt = r.lastSessionAt
    noteSchedule(r.state)
    let kinds = await services.loadKoaLogDays(userId: userId)
    guard services.session.session?.userId == userId else { return }
    services.koaGainsHistory = .init(days: r.days, week: r.week, logged: Set(kinds.keys), logKinds: kinds)
    announceRank(r.state.rank)
    if await services.syncKoaPause(userId: userId), let dailyPlan, let flow {
      dailyPlan.recompute(services: services, flow: flow)
    }
    await services.syncKoaPauseLog(userId: userId)
    await services.loadKoaDust(userId: userId)
  }

  /// Số phút của buổi hôm nay theo đúng các hiệp sẽ tập — CÙNG nguồn với thẻ ở Tập luyện
  /// (`WorkoutsHomeView.planRows`), để hai nơi không ghi hai số phút khác nhau cho một buổi.
  static func builtMinutes(_ flow: WorkoutFlow) -> (templateId: String, minutes: Int)? {
    let plan = flow.session?.plan ?? flow.today.plan?.sessionPlan
    let rows = flow.session?.rows ?? plan?.rows ?? []
    guard let id = plan?.templateId, !rows.isEmpty else { return nil }
    return (id, WorkoutHome.minutes(WorkoutHome.lines(rows)))
  }

  /// Buổi của hôm nay hay lý do của kế hoạch đổi (ốm, tạm nghỉ) thì tính lại loại ngày.
  private var questDayKey: [String] {
    let reason: DailyPlan.Reason? = dailyPlan?.result.reason
    return [planName ?? "", reason.map { String(describing: $0) } ?? ""]
  }

  /// Loại ngày cho nhiệm vụ của Koa: theo lịch, theo buổi đã tập, và theo ốm / tạm nghỉ của kế hoạch hôm nay.
  private func syncRestDay() {
    let day = QuestDay.of(
      library: flow?.today.library, date: flow?.today.today ?? LocalDate(SystemWallClock().nowMillis(), in: .current),
      trainedToday: (mascot?.signals?.workoutCount ?? 0) > 0 || flow?.today.templatesDoneToday.isEmpty == false
        || KoaMood.planTrained(dailyPlan?.result), plan: dailyPlan?.result)
    mascot?.questDay = day
    services.questObserver(userId: userId)?.questDay = day
  }

  /// Đợt 2: mất pump (đo một lần mỗi đợt nghỉ) và màn quay lại (một lần mỗi đợt nghỉ).
  private func noteSchedule(_ s: KoaGains.State) {
    // Có Daily Plan (GĐ1): quay lại hiện ngay trên thẻ việc chính (`noteComeback`).
    guard dailyPlan == nil, let key = KoaSchedule.comebackKey(s) else { return }
    let seen = "ascnd_koa_comeback.\(userId)"
    guard UserDefaults.standard.string(forKey: seen) != key else { return }
    UserDefaults.standard.set(key, forKey: seen)
    let peak = KoaGains.rank(s.peak)
    comeback = KoaComeback(
      id: key, missedDays: s.missedDays, rebuilding: s.rebuilding,
      peakRank: peak, toRegain: max(0, KoaGains.thresholds[peak] - s.points))
    Telemetry.capture(.comebackShown)
  }

  /// Koa lên hạng vóc dáng: ăn mừng một lần (mốc nhớ theo tài khoản trên máy).
  private func announceRank(_ rank: Int) {
    let key = "ascnd_koa_rank.\(userId)"
    let before = UserDefaults.standard.object(forKey: key) as? Int
    UserDefaults.standard.set(rank, forKey: key)
    guard let before, rank > before, rank < MascotRules.ranks.count else { return }
    Telemetry.capture(.koaRankUp, ["rank": MascotRules.ranks[rank].key])
    let told = services.koaRankTold
    services.koaRankTold = nil
    guard told != rank else { return }
    let r = MascotRules.ranks[rank]
    let lang = services.preferences.lang
    services.celebrations.enqueue(
      title: String(localized: "mr.rankUp \(r.name(lang))"), description: String(localized: "koa.gains.rankUp"),
      icon: "trophy", tier: MascotRules.celebrationTier(r.key), rank: rank)
  }

  private func reloadAfterHealthSync() async {
    await together(
      { await readiness?.load() }, { await trend?.load() }, { await mascot?.load() }, { await loadGains() })
    syncRestDay()
  }

  private static func today() -> LocalDate { LocalDate(SystemWallClock().nowMillis(), in: .current) }
}

/// "Huy chương gần đây" (`RecentAwardsCard`, `today-widgets-2.tsx` @ fac9ac2;
/// 15/10 — chủ dự án: "không thấy mục huy chương ở đâu cả"): ba huy chương
/// mới nhất — CÙNG đĩa với màn Huy chương (`MedalDisc`, tra danh mục để có
/// dáng / mốc của hôm nay), tên + mô tả hai dòng, tên hạng màu kim loại; "Xem
/// tất cả" mở màn Huy chương.
///
/// Khác RN (tốt hơn): RN ẩn thẻ khi chưa có huy chương nào — nên người mới
/// không biết mục này tồn tại. Ở đây là một hàng "0/N huy chương" dẫn tới màn.
struct RecentAwardsCard: View {
  let book: AwardsBook
  let lang: AppPreferences.Lang
  let openAll: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Màu hạng đọc trên nền: tối thì dùng màu sáng (trước đây luôn màu nền sáng, "Bạch kim" tím gần chìm trên thẻ tối).
  @Environment(\.colorScheme) private var colorScheme

  private var recent: [EarnedAward] {
    Array(Awards.recent(book.earned.values).prefix(3))
  }

  var body: some View {
    if case .ready = book.phase {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        Button(action: openAll) {
          // Chữ lớn (AX): tiêu đề, số huy chương và "Xem tất cả" cùng hàng thì "CHƯƠNG" gãy "CHƯƠN / G".
          // Xếp tiêu đề một dòng, phần còn lại một dòng dưới (audit UI 18/12).
          let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
          row {
            HStack(spacing: 6) {
              Image(systemName: "trophy.fill").font(.caption).foregroundStyle(MedalDisc.gold)
                .accessibilityHidden(true)
              Text(String(localized: "aw.recent"))
                .font(DS.TextStyle.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(1.2)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 6) {
              Text(verbatim: "\(book.earnedCount)/\(Awards.catalogue.count)")
                .font(DS.TextStyle.mono(.caption))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              Text(String(localized: "aw.viewAll"))
                .font(DS.TextStyle.footnote.weight(.semibold))
                .foregroundStyle(DS.Color.foreground.swiftUI)
              Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .accessibilityHidden(true)
            }
          }
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "aw.recent")))
        .accessibilityValue(Text(verbatim: "\(book.earnedCount)/\(Awards.catalogue.count)"))
        if recent.isEmpty {
          Text(String(localized: "aw.none"))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        } else {
          ForEach(recent, id: \.key) { row($0) }
        }
      }
      .padding(DS.Spacing.card)
      .frame(maxWidth: .infinity, alignment: .leading)
      .todayCard()
    }
  }

  private func row(_ e: EarnedAward) -> some View {
    let def = Awards.def(e.key)
    let text = AwardText.text(e.key, lang: lang)
    let title = text?.title ?? e.title ?? e.key
    let desc = text?.desc ?? e.description ?? ""
    let tier = def?.tier ?? .bronze
    return HStack(spacing: DS.Spacing.sm) {
      MedalDisc(
        type: def?.type ?? "weight", tier: tier, icon: def?.icon ?? "trophy",
        requirement: def?.requirement, earned: true)
        .frame(width: 44, height: 44)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title)
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
        if !desc.isEmpty {
          Text(verbatim: desc)
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(2)
        }
      }
      Spacer(minLength: 0)
      Text(Self.tierName(tier))
        .font(DS.TextStyle.caption.weight(.bold))
        .foregroundStyle(MedalDisc.onSurface(tier, dark: colorScheme == .dark))
    }
    .accessibilityElement(children: .combine)
  }

  static func tierName(_ t: Awards.Tier) -> String {
    switch t {
    case .bronze: String(localized: "aw.tier.bronze")
    case .silver: String(localized: "aw.tier.silver")
    case .gold: String(localized: "aw.tier.gold")
    case .platinum: String(localized: "aw.tier.platinum")
    }
  }
}

/// UI test: câu trả lời cho thẻ đầu tuần chỉ sống trong một lần mở app, để flow chạy lại được.
@MainActor
private enum WeekCoachUITest {
  static var answers: Set<String> = []
}

/// Món camera / mã vạch chờ mở màn ghi bữa (xem `TodayExtras.scanned`).
private final class ScannedMeal {
  var foods: [MealLog.Food] = []
  /// Camera món ăn: lưu luôn (Kiệt 11/12). Mã vạch: mở để xem phần ăn.
  var saveAtOnce = false
}

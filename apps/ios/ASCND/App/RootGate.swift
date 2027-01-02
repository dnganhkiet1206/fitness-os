import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn nào theo phiên (#273, polish #302): đang đọc phiên → chờ; chưa đăng
/// nhập → đăng nhập; đã đăng nhập → app. Đọc phiên hỏng là "chưa đăng nhập",
/// không kẹt ở màn chờ (`SessionStore.start`, như `use-auth.tsx`).
///
/// Polish #302:
/// - transition mượt giữa các phase (opacity, tôn trọng Reduce Motion);
/// - không flash sai màn khi loading (dùng DSLoadingView);
/// - đổi tài khoản dựng lại cả cây (`.id(userId)`) — không state cũ sống sót.
struct RootGate: View {
  @Environment(AppServices.self) private var services
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    #if DEBUG
      if DebugFlowView.enabled {
        DebugFlowView()
      } else if KoaWardrobeDump.enabled {
        KoaWardrobeDump()
      } else if let total = KoaRestPreview.total {
        // màn nghỉ có Koa không cần đăng nhập (`SIMCTL_CHILD_ASCND_DEBUG_KOA_REST=<giây>`, `…_T=<ms>` để dừng)
        KoaRestPreview(total: total)
      } else if let scene = KoaReactionPreview.scene {
        // mock phản ứng toàn màn hình (`SIMCTL_CHILD_ASCND_DEBUG_KOA_REACTION=set|record|done`)
        KoaReactionPreview(scene: scene)
      } else if DebugFlowView.koaSheet {
        // soát Koa lớn không cần đăng nhập (`SIMCTL_CHILD_ASCND_DEBUG_KOA=1`)
        NavigationStack { KoaSheetView() }
      } else {
        gated
      }
    #else
      gated
    #endif
  }

  private var gated: some View {
    Group {
      switch services.session.phase {
      case .loading:
        DSLoadingView(message: String(localized: "rootgate.loading"))
          .transition(.opacity)
      case .signedOut:
        AuthView()
          .transition(.opacity)
      case .signedIn(let s):
        // `id`: đổi tài khoản dựng lại cả cây — không state nào của người trước
        // (tab đang mở, màn tập, ô đang gõ) sống sót sang người sau.
        // Cổng onboarding (#527 1.3, `_layout.tsx:292`) đứng TRƯỚC phiên app:
        // chưa xong onboarding thì luồng tập / tab chưa dựng.
        OnboardingGateView(userId: s.userId) {
          SignedInScope(userId: s.userId) {
            RootTabView()
          }
        }
        .id(s.userId)
        .transition(.opacity)
      }
    }
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: phaseKey)
    // Link email auth (#527 deep link lát 1): ngoài cây theo phiên, để mở
    // phiên (đăng nhập → app) không dựng lại màn đặt mật khẩu mới.
    .sheet(
      isPresented: Binding(
        get: { services.session.authLink != nil },
        set: { if !$0 { services.session.dismissAuthLink() } })
    ) {
      AuthLinkSheet()
    }
  }

  /// Key để SwiftUI biết khi nào phase đổi → chạy transition.
  private var phaseKey: String {
    switch services.session.phase {
    case .loading: "loading"
    case .signedOut: "signedOut"
    case .signedIn(let s): "signedIn:\(s.userId)"
    }
  }
}

/// Mọi thứ sống theo một phiên đăng nhập. Hiện là luồng tập (#272): dựng một
/// lần ở đây, mọi màn nhận qua `environment` — không màn nào tự dựng
/// controller, nên Today, màn tập và Summary luôn nhìn cùng một buổi.
private struct SignedInScope<Content: View>: View {
  let userId: String
  @ViewBuilder let content: Content
  @Environment(AppServices.self) private var services
  @Environment(RestTimerController.self) private var rest
  @Environment(\.scenePhase) private var scenePhase
  @Environment(DeepLinkInbox.self) private var links: DeepLinkInbox?
  @State private var flow: WorkoutFlow?
  /// Hồ sơ của ĐÚNG tài khoản này — nguồn đơn vị tạ (#527 1.9-A). Dựng lại
  /// cùng phiên (`.id(userId)`), nên không bao giờ mang đơn vị người trước.
  @State private var profile: ProfileBook?
  /// Nước uống + thực phẩm bổ sung của phiên (#527 Phase 3): tab Dinh dưỡng
  /// hiện chúng, kế hoạch nhắc nhở đọc chúng.
  @State private var nutrition: NutritionBooks?
  /// Cân / bữa ăn / ngủ / sinh trắc hôm nay cho kế hoạch nhắc nhở (#527
  /// A-NEXT-4). Chưa đọc được thì lời nhắc vẫn đặt, như RN.
  @State private var reminderToday: ReminderTodayBook?
  @State private var buddies: BuddyBook?

  var body: some View {
    Group {
      if let flow {
        content.environment(flow)
          .environment(\.weightUnit, weightUnit)
          // Cùng MỘT hồ sơ cho đơn vị tạ và cho màn sửa hồ sơ: lưu xong thì
          // màn tập đổi đơn vị ngay, không đợi lượt đọc lại.
          .environment(profile)
          .environment(nutrition)
          .environment(buddies)
          .background { if let buddies { BuddySync(flow: flow, book: buddies) } }
      } else {
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    // load-task: gốc của phiên, chỉ rời màn khi đăng xuất; lúc ấy phải dừng để không ghi bản nhớ của người vừa đi.
    .task {
      let f = services.makeWorkoutFlow(userId: userId, rest: rest)
      f.setWeightUnit(weightUnit)
      let friends = services.makeBuddies(userId: userId)
      friends?.onStarted = { BuddyAlerts.post($0) }
      buddies = friends
      flow = f
      services.watch.attach(flow: f, rest: rest)
      let books = NutritionBooks(
        water: services.makeWaterBook(userId: userId), supplements: services.makeSupplementBook(userId: userId))
      nutrition = books
      // Lớp Trạng thái xong một khoá "đã uống" → đọc lại danh sách của server
      // (`refresh: [listKey, ['daily_log']]` của RN).
      services.stateWriter.environment.onSettled = { [weak books] key in
        if key.hasPrefix("supplement:") { Task { await books?.supplements?.refresh() } }
      }
      reminderToday = services.makeReminderToday(userId: userId)
      // "Đang kết nối lại" thoát khi lượt tải của phiên này xong. Giữ `weak`:
      // phiên đã đóng thì không còn gì để chờ. Không gỡ ở `onDisappear` — cây
      // của người mới có thể đã đăng ký trước khi cây cũ gỡ xong.
      services.net.busyProbe = { [weak f] in f?.isBusy ?? false }
      await services.forgetOtherAccounts(keeping: userId)
      // Sau `forgetOtherAccounts`: bản nhớ hồ sơ chỉ đọc được khi phiên đã là
      // của người này. Đơn vị từ bản nhớ (không mạng) có TRƯỚC khi buổi tập
      // dựng (#527 1.9-D) — mở lại app, ô tạ hiện lb ngay, không nháy kg; đọc
      // server song song với luồng tập.
      let book = services.makeProfileBook(userId: userId)
      profile = book
      // Hồ sơ cũng là một lượt tải của phiên (RN: query `profile` trong
      // `isFetching`). Đăng ký lại cùng probe, thêm hồ sơ — vẫn `weak`.
      services.net.busyProbe = { [weak f, weak book] in
        (f?.isBusy ?? false) || (book?.isRefreshing ?? false)
      }
      await book.loadCached()
      f.setWeightUnit(weightUnit)
      async let units: Void = book.refresh()
      // Sau `forgetOtherAccounts` như hồ sơ: bản nhớ của hai sổ chỉ đọc được
      // khi phiên đã là của người này.
      async let food: Void = books.loadOnce()
      await f.start()
      // Lịch tuần chọn ở onboarding (đợt 3): áp khi kế hoạch đã đọc; "Tập buổi đầu
      // ngay" → mở tab Tập luyện.
      if await StarterPlan.applyIfPending(userId: userId, flow: f) { links?.receive(.tab(.workouts)) }
      await units
      await food
      // Sau `forgetOtherAccounts`, như hai sổ trên.
      await reminderToday?.refresh()
      // Nhiệm vụ ngày: lượt đọc đầu của phiên chỉ đặt mốc (#527 A-NEXT-7).
      await services.questObserver(userId: userId)?.refresh()
    }
    // Apple Health vừa ghi nước thẳng lên server: ô Nước và trang Nước đọc lại, khỏi lệch với Hôm nay.
    .onReceive(NotificationCenter.default.publisher(for: .healthSynced)) { _ in
      Task { await nutrition?.refreshWater() }
    }
    // Kế hoạch nhắc nhở theo những gì hôm nay đã biết (`useReminderSync` của
    // RN, gắn ở Today): đổi gì — đã tập, đủ nước, uống hết thực phẩm bổ sung,
    // lịch tập vừa đọc — thì dựng lại và đặt lại nếu khác lần trước. Không xin
    // quyền: bật nhắc nhở vẫn là quyết định ở màn Nhắc nhở.
    .task(id: reminderContext) {
      if let ctx = reminderContext { await services.reminders.sync(ctx) }
    }
    // Phiên kết thúc (đăng xuất, đổi tài khoản → `.id` đổi): huỷ lượt làm mới
    // đang bay, để nó không ghi cache của người vừa rời đi.
    .onDisappear {
      flow?.close()
      buddies?.close()
      services.watch.detach(flow: flow)
      reminderToday?.close()
      services.closeQuestObserver(userId: userId)
    }
    // Transition opacity (#302) giữ cây cũ thêm một nhịp sau khi phase đổi;
    // `onDisappear` chỉ chạy khi gỡ xong. Đóng ngay lúc phiên không còn là
    // của `userId` này, để lượt làm mới của người cũ không ghi cache sau
    // `forgetOtherAccounts` của người mới. `close()` gọi lại là vô hại.
    .onChange(of: isCurrentSession) { _, current in
      if !current {
        flow?.close()
        buddies?.close()
        nutrition?.close()
        reminderToday?.close()
        services.closeQuestObserver(userId: userId)
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { foreground() }
    }
    // Để app mở qua nửa đêm: cùng lượt như ra tiền cảnh; widget sang ngày
    // mới cùng app.
    .onNewDay {
      foreground()
      Task { [widgets = services.widgets] in await widgets.refresh() }
    }
    // Màn tập đọc và gõ theo đơn vị của tài khoản (#527 1.9-B): controller đổi
    // chữ trong ô về kg theo đúng đơn vị màn đang hiện. Hồ sơ chưa nạp → kg,
    // như RN `useUnits`.
    .onChange(of: weightUnit, initial: true) { _, unit in
      flow?.setWeightUnit(unit)
    }
    // Hàng đợi vừa gửi xong (cân / bữa ghi lúc mất mạng đã lên server):
    // đọc lại, như `invalidateQueries` sau khi phát lại của RN.
    // Cân online vừa được server nhận: chỉ hỏi lại `weight_logs` (#527 A-NEXT-5).
    .onChange(of: services.weightSaved) { _, _ in
      if let reminderToday { Task { await reminderToday.refresh([.weighed]) } }
    }
    // Nhật ký sửa / xoá món đã được server nhận và dựng lại ngày: chỉ hỏi lại
    // `daily_logs`, và chỉ khi ngày ấy là hôm nay (#527 A-NEXT-6).
    .onChange(of: services.mealDiaryRebuilt) { _, pulse in
      if let pulse, let reminderToday { Task { await reminderToday.changed(on: pulse.day, [.meal]) } }
      if let pulse { observeQuests(after: pulse.day) }
    }
    .onChange(of: services.sync.pendingCount) { old, new in
      // Nhiệm vụ ngày (#527 A-NEXT-7): buổi tập / bữa / nước đều qua hàng đợi —
      // gửi xong là lúc server có, như `invalidateQueries` sau khi ghi của RN.
      // `daily_logs` chỉ dựng lại cuối lượt gửi: đợi hết lượt rồi mới đọc (13/12).
      guard new < old else { return }
      Task {
        await services.sync.settle(atMost: .seconds(5))
        if let reminderToday { await reminderToday.refresh() }
        observeQuests()
      }
    }
    .onChange(of: services.sync.online) { _, online in
      // Có mạng lại (`refetchOnReconnect` của baseline).
      if online, let flow { Task { await flow.reconnected() } }
      // #161: gửi các ý "đã uống" còn chờ (`onlineManager.subscribe` của RN).
      if online { services.stateWriter.flush() }
      // Hồ sơ cũng là một query của RN (`['profile', id]`, `refetchOnReconnect`
      // chung): đổi đơn vị tạ ở máy khác lúc máy này offline thì có mạng lại
      // là thấy, không đợi lần ra tiền cảnh sau. Lượt đọc này được busy-probe
      // đếm (`ProfileBook.isRefreshing`), nên dải "đang kết nối lại" chờ nó.
      if online, let profile { Task { await profile.refresh() } }
    }
  }

  private var weightUnit: WeightUnit { WeightUnit(profile: profile?.profile) }

  /// Ra tiền cảnh, hay qua nửa đêm khi app đang mở: "hôm nay" có thể đã đổi.
  private func foreground() {
    // Dữ liệu cũ hơn một phút thì làm mới (`focusManager` của baseline).
    if let flow { Task { await flow.becameActive() } }
    // Đổi đơn vị ở máy khác: ra tiền cảnh thì đọc lại hồ sơ.
    if let profile { Task { await profile.refresh() } }
    // Qua nửa đêm: sổ dinh dưỡng sang ngày mới, và kế hoạch nhắc nhở của
    // ngày mới được đặt (cùng ngữ cảnh mà khác "bây giờ").
    Task {
      await nutrition?.becameActive()
      // Ra tiền cảnh là lúc RN đọc lại các query của Hôm nay
      // (`refetchOnWindowFocus`): cân / bữa / ngủ / sinh trắc ghi ở nơi
      // khác (máy khác, Apple Health) tới kế hoạch ở đây.
      await reminderToday?.refresh()
      if let ctx = reminderContext { await services.reminders.sync(ctx) }
      await services.questObserver(userId: userId)?.refresh()
    }
  }

  /// Một lượt đọc nhiệm vụ ngày; `after` = ngày vừa đổi ở nơi khác — chỉ hôm nay
  /// mới đổi được nhiệm vụ.
  private func observeQuests(after day: LocalDate? = nil) {
    guard let observer = services.questObserver(userId: userId) else { return }
    if let day, day != observer.today { return }
    Task { await observer.refresh() }
  }

  /// "Hôm nay đã biết gì" cho kế hoạch nhắc nhở; `nil` khi luồng tập chưa dựng.
  private var reminderContext: ReminderContext? {
    guard let flow else { return nil }
    let today = flow.today
    return .today(
      today.today, trained: today.trained, routine: today.library?.routine,
      waterTotalMl: nutrition?.water?.totalMl, waterTargetMl: profile?.profile?.waterTargetMl,
      supplements: nutrition?.supplements?.items, library: today.library)
      .with(reminderToday?.signals ?? .unread)
      .koa(habits: services.habitHours, userId: userId, profile: profile?.profile, streak: services.koaStreak)
      .gains(services.koaGainsNow, userId: userId, lang: services.preferences.lang)
      .paused(services.koaPause(userId: userId, today: today.today), today: today.today)
      .cue(services.trainingCue(userId: userId), lang: services.preferences.lang)
      .caution(services.trainingCaution(userId: userId, today: today.today))
  }

  private var isCurrentSession: Bool {
    if case .signedIn(let s) = services.session.phase { return s.userId == userId }
    return false
  }
}

// MARK: - Preview

#Preview("RootGate — loading") {
  RootGate()
    .environment(AppServices())
}

// Reduce Motion không dựng được bằng preview: `accessibilityReduceMotion` là
// EnvironmentValues chỉ đọc (theo cài đặt hệ thống). Kiểm bằng Accessibility
// Inspector / bật Reduce Motion trên máy.

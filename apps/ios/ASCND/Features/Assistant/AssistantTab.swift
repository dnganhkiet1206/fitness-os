import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Đích của tab Tiến bộ (trước là Trợ lý).
enum AssistantRoute: Hashable {
  case chat, steps, training, biometrics, sleep, goals, measure, photos, memory, trends, tools
  /// "Dinh dưỡng 7 ngày" từ trang nhóm Dinh dưỡng (04/12: biểu đồ đạm chỉ còn ở màn này).
  case nutrition
  /// GĐ3: huy chương, Cộng đồng (bỏ khỏi thanh tab).
  case awards, community
  /// Hành trình của Koa, từ dòng Koa ở đầu tab (22/12).
  case journey
  /// Tiến bộ theo trạng thái (mock bản 10): chi tiết một nhóm. Cân nặng & số đo mở từ hàng
  /// "Cơ thể" của Kết quả (Kiệt 12/11 bỏ hàng trùng ở mục Thêm).
  case group(ProgressStatus.Group)
}

/// Tab Tiến bộ — GĐ3 (Kiệt duyệt 21/10, mock `gd3-four-areas.html`): tab Trợ lý
/// (#527 Phase 6, `(tabs)/assistant.tsx` @ fac9ac2) gộp thêm Koa / Gains, Tuần của
/// Koa, Cơ thể (từ Tập luyện), huy chương; Cộng đồng còn một dòng ở cuối. Phần
/// "Tóm tắt" cũ thành mục Hồi phục. Coach mở từ thẻ "Hỏi Koa" ở Hôm nay (dải Ghi nhanh đã gỡ 03/12).
///
/// Thiết kế v2 (15/10): xem `AssistantSummaryViews.swift`. Tóm tắt dùng các dòng
/// của `AssistantBrief`; chip hỏi nhanh ở màn chat trống; bốn ô chỉ số + bảng 7
/// ngày (`MetricPanelView`) ở màn "Xu hướng 7 ngày"; lưới đủ công cụ ở "Tất cả
/// công cụ".
///
/// "Insight hôm nay" (`ai-smart-nudges`) ở Hôm nay (`TodayCoachSection`, GĐ3).
///
/// Chưa có (PARTIAL): thẻ nguồn Health, aura / glass; lưới
/// công cụ chỉ có những màn đã port (tổng kết tuần, vận động, sinh trắc học,
/// giấc ngủ, coach nhớ gì) — RN còn Quét thực phẩm.
///
/// Cuộc trò chuyện thuộc PHIÊN như RN (`useCoachChat` ở trên router): dựng một
/// lần trong cây của tài khoản này (cây dựng lại theo `.id(userId)`), sống qua
/// lượt đổi tab và lượt đẩy / lùi màn chat, đóng khi phiên đổi.
struct AssistantTab: View {
  @Environment(WorkoutFlow.self) private var flow
  @Environment(AppServices.self) private var services
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(ProfileBook.self) private var profileBook: ProfileBook?
  /// Phòng thí nghiệm của Koa (29/11): phát hiện đủ chắc, hay `nil` (không hiện gì).
  @State private var koaLab: KoaLab.Finding?
  /// E1 (30/11): thí nghiệm có chủ đích đang chạy, và kết luận khi đã hết kỳ.
  @State private var koaTrial: KoaTrialState?
  @State private var koaTrialVerdict: KoaTrial.Verdict?
  /// Chi tiết nhóm zoom ra từ đúng mảng chữ A vừa chạm (Kiệt duyệt mock 22/10); mở từ
  /// thẻ kết quả thì chuyển cảnh thường.
  @Namespace private var heroZoom
  @State private var zoomGroup: ProgressStatus.Group?
  /// Hàng "Thêm" vừa chạm: trang của nó phóng ra từ hàng ấy (03/12); mở từ chỗ khác thì đẩy thường.
  @State private var moreSource: AssistantRoute?
  /// "Hỏi Koa" (Hôm nay, thông báo): mở thẳng màn chat (về `false` khi đã nhận).
  var openCoach: Binding<Bool> = .constant(false)
  /// Link `ascnd://community` (và bài / người trong Cộng đồng): mở thẳng Cộng đồng.
  var openCommunity: Binding<Bool> = .constant(false)
  /// Chat vừa đóng (rời màn chat) — RootTabView đưa về tab đã mở chat.
  var onCoachClosed: () -> Void = {}
  @State private var path: [AssistantRoute] = []
  @State private var chat: CoachChat?
  @State private var signal: AssistantSignalBook?
  @State private var memory: CoachMemoryBook?
  @State private var biometrics: BiometricsBook?
  @State private var metrics: MetricHistoryBook?
  @State private var steps: StepsBook?
  @State private var sleep: SleepInsightsBook?
  /// Thẻ tập luyện đầy đủ (RN `TrainingCard`) — chuyển từ "Xem thêm" của Hôm nay
  /// (15/10, "Chia rõ": Hôm nay để làm, Trợ lý để hiểu).
  @State private var training: TrainingCardBook?
  @State private var goals: SmartGoalsBook?
  @State private var measure: MeasurementsBook?
  @State private var photos: ProgressPhotosBook?
  /// GĐ3: huy chương.
  @State private var awards: AwardsBook?
  @State private var showAbout = false
  /// Tiến bộ theo trạng thái: 7 ngày daily_logs, 4 tuần cân, mục tiêu hồ sơ.
  @State private var progress: ProgressStatusBook?
  @State private var built = false
  /// Ghi nhanh từ thẻ (15/10): ngủ / bữa.
  @State private var logging: AssistantLog?
  enum AssistantLog: String, Identifiable {
    case sleep, meal, weight, plan
    var id: String { rawValue }
  }

  var body: some View {
    NavigationStack(path: $path) {
      ScrollView {
        // v2 (15/10, chủ dự án duyệt mock theo Apple Health mới): tóm tắt trước —
        // thẻ Sẵn sàng có nhãn chữ, Điểm nổi bật mỗi mảng một câu, Dành cho bạn,
        // ô hỏi coach; bảng 7 ngày và đủ công cụ nằm sau một lần chạm.
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          header
          // Mock bản 10 (Kiệt duyệt 22/10): chữ A của logo, 6 nhóm, mỗi nhóm một chữ
          // trạng thái; thẻ cân nặng đầy đủ chuyển vào "Thêm → Cân nặng & số đo".
          if let results = progressResults {
            // Nhỏ lại một chút (Kiệt 22/10): 300 → 260.
            ProgressHero(results: results, onTap: { g in
              zoomGroup = g
              path.append(.group(g))
            }, zoom: heroZoom)
              .frame(maxWidth: 260)
              .frame(maxWidth: .infinity)
              .padding(.top, DS.Spacing.sm)
            ProgressLegend()
            focusBlock(results)
            // Chỉ khi Gains của đúng tài khoản này đã về: không bao giờ hiện hạng của người khác hay số 0 giả.
            if let g = services.koaGainsNow, g.userId == flow.today.userId {
              ProgressKoaRow(state: g.state, lang: lang) { path.append(.journey) }
            }
            if let trial = koaTrial, let verdict = koaTrialVerdict {
              KoaTrialResultCard(pair: trial.pair, verdict: verdict) {
                KoaTrialStore.save(nil, userId: flow.today.userId)
                withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
                  koaTrial = nil
                  koaTrialVerdict = nil
                }
              }
            } else if let koaLab {
              KoaLabCard(
                finding: koaLab,
                onHide: {
                  let userId = flow.today.userId
                  KoaLabCard.hide(koaLab.pair, userId: userId, on: Self.today())
                  withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { self.koaLab = nil }
                },
                // D8 (04/12): không mời thí nghiệm mới cho tới khi Kiệt duyệt lại Koa Lab.
                onTry: koaTrial != nil || !KoaTrial.offerEnabled ? nil : {
                  let s = KoaTrialState.begin(koaLab.pair, today: Self.today(), seed: UInt64.random(in: 1...UInt64.max))
                  KoaTrialStore.save(s, userId: flow.today.userId)
                  Telemetry.capture(.koaTrialStarted)
                  koaTrial = s
                })
            }
            let shown = ProgressStatus.ordered(results).filter { $0.level != .insufficient }
            if !shown.isEmpty {
              sectionHeader("ps.results", trailing: attentionLine(results), info: true)
              ProgressResultsList(results: shown) { r in
                zoomGroup = nil
                path.append(.group(r.group))
              }
            }
            let missing = results.filter { $0.level == .insufficient }
            if !missing.isEmpty {
              sectionTitle("ps.missing")
              // Chưa có lịch tập là việc đầu tiên của người mới: có nút như các hàng khác (22/12).
              ProgressMissingCard(results: missing, canPlan: flow.plan != nil) { g in
                switch g {
                case .training: logging = .plan
                case .nutrition: logging = .meal
                case .body: logging = .weight
                default: logging = .sleep
                }
              }
            }
          } else if case .failed = progress?.phase {
            Text("ps.failed").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
          }
          sectionTitle("progress.more")
          VStack(spacing: 0) {
            if awards != nil {
              Button { openMore(.awards) } label: {
                WorkoutsHomeView.toolRow(
                  "trophy", String(localized: "aw.title"), sub: awardsLine, tint: DS.Color.readinessYellow.swiftUI)
              }
              .buttonStyle(.plain)
              .matchedTransitionSource(id: "more.awards", in: heroZoom)
              Divider().padding(.leading, 58).opacity(0.6)
            }
            // Tổng kết tuần chuyển sang nút tròn của tab Performance (Kiệt 03/12).
            // Kiệt 05/12: trang "Tất cả công cụ" chỉ còn hai ô, nằm riêng nên ít ai ghé — đưa thẳng
            // từng công cụ ra danh sách này (trang cũ giữ code, không còn lối vào).
            ForEach(availableTools) { t in
              Button { openMore(t.route) } label: {
                WorkoutsHomeView.toolRow(t.symbol, t.label, sub: t.hint, tint: t.tint)
              }
              .buttonStyle(.plain)
              .matchedTransitionSource(id: "more.\(t.idName)", in: heroZoom)
              .accessibilityIdentifier("progress.tool.\(t.idName)")
              Divider().padding(.leading, 58).opacity(0.6)
            }
            if CommunityGate.isOpen {
              Button { openMore(.community) } label: {
                WorkoutsHomeView.toolRow(
                  "person.2", String(localized: "tab.community"), sub: nil, tint: DS.Color.metricRose.swiftUI)
              }
              .buttonStyle(.plain)
              .matchedTransitionSource(id: "more.community", in: heroZoom)
            } else {
              // Khoá (30/11): chỉ báo đang phát triển, không bấm được.
              WorkoutsHomeView.toolRow(
                "hammer", String(localized: "tab.community"), sub: String(localized: "community.locked.sub"),
                tint: DS.Color.mutedForeground.swiftUI)
                .opacity(0.6)
                .accessibilityIdentifier("progress.community.locked")
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
          .todayCard()
          // Apple Health chỉ ở Cài đặt (15/10, chủ dự án: "chỉ để apple health trong
          // cài đặt các tab khác gỡ").
        }
        .padding(DS.Spacing.md)
      }
      // Nền như các tab khác (15/10, chủ dự án: "lớp aura phía sau làm xấu quá") —
      // thay bốn quầng màu trôi.
      .background { TodayAmbient(accent: nil) }
      // Trước mọi sheet / màn con (01/11): màn mở ra không thừa hưởng kéo để làm mới.
      .refreshable { await refreshAll() }
      .sheet(item: $logging, onDismiss: {
        Task {
          await signal?.load()
          await metrics?.load(kcalTarget: kcalTarget)
          await progress?.load()
        }
      }) { item in
        switch item {
        case .sleep: LogSleepView(makeLogger: { services.makeSleepLogger(userId: flow.today.userId) })
        case .meal: LogMealView(userId: flow.today.userId)
        case .plan: WeekPlanSheet(flow: flow)
        case .weight:
          LogWeightView(makeLogger: { services.makeWeightLogger(userId: flow.today.userId) }) { logging = nil }
        }
      }
      .navigationTitle(Text("tab.progress"))
      .ascndPage()
      // Tiêu đề lớn đã nằm trong nội dung — thanh điều hướng ẩn như các tab khác
      // (15/10, audit: tiêu đề nhỏ trôi đè lên thẻ khi cuộn).
      .toolbar(.hidden, for: .navigationBar)
      .statusBarScrim()
      // Có zoom từ chữ A: chặn vuốt-về ở trang gốc như Hôm nay (lỗi iOS 26, #636).
      .background { RootSwipeGuard() }
      .navigationDestination(for: AssistantRoute.self) { route in
        switch route {
        case .chat:
          if let chat {
            // Ô hỏi ở đáy — không có thanh nào chồng lên (dải Ghi nhanh đã gỡ 03/12).
            CoachChatView(
              chat: chat, lang: lang, suggestions: signal?.suggestions ?? [], signal: signal?.signal,
              logged: signal?.logged, onLogged: { await signal?.load() })
          }
        case .steps:
          if let steps { StepsView(book: steps) }
        case .training:
          if let training {
            TrainingCardView(book: training, acwr: signal?.signal.acwr)
              .todayZoom(ifFrom: moreSource == .training ? "more.training" : nil, in: heroZoom)
          }
        case .biometrics:
          if let biometrics {
            BiometricsView(book: biometrics)
              .todayZoom(ifFrom: moreSource == .biometrics ? "more.biometrics" : nil, in: heroZoom)
          }
        case .sleep:
          if let sleep { SleepInsightsView(book: sleep, lang: lang, onChanged: { Task { await refreshAll() } }) }
        case .nutrition:
          InsightsScreen(userId: flow.today.userId)
        case .goals:
          if let goals { SmartGoalsView(book: goals) }
        case .measure:
          if let measure { MeasurementsView(book: measure) }
        case .photos:
          if let photos { ProgressPhotosView(book: photos) }
        case .memory:
          if let memory { CoachMemoryView(book: memory) }
        case .trends:
          if let metrics { trendsScreen(metrics, top: nil) }
        case .journey: KoaJourneyView()
        case .awards:
          if let awards {
            AwardsView(book: awards, lang: lang).todayZoom(ifFrom: moreSource == .awards ? "more.awards" : nil, in: heroZoom)
          }
        case .group(let g):
          if let r = progressResults?.first(where: { $0.group == g }) {
            if zoomGroup == g {
              groupScreen(r).todayZoom("ps.\(g.rawValue)", in: heroZoom)
            } else {
              groupScreen(r)
            }
          }
        case .community:
          CommunityScreen(pushed: true)
            .todayZoom(ifFrom: moreSource == .community ? "more.community" : nil, in: heroZoom)
        case .tools:
          ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
              Text("assistant.alltools").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
              tools
            }
            .padding(DS.Spacing.md)
          }
          .ascndPage()
          .todayZoom(ifFrom: moreSource == .tools ? "more.tools" : nil, in: heroZoom)
        }
      }
    }
    .task {
      guard !built else { return }
      let userId = flow.today.userId
      let today = Self.today()
      chat = services.makeCoachChat(userId: userId)
      signal = services.makeAssistantSignal(userId: userId, today: today)
      memory = services.makeCoachMemory(userId: userId)
      biometrics = services.makeBiometricsBook(userId: userId)
      metrics = services.makeMetricHistory(userId: userId, today: today)
      steps = services.makeStepsBook(userId: userId, today: today)
      sleep = services.makeSleepInsights(userId: userId)
      training = services.makeTrainingCard(userId: userId)
      goals = services.makeSmartGoals(userId: userId, today: today)
      measure = services.makeMeasurements(userId: userId)
      photos = services.makeProgressPhotos(userId: userId)
      awards = services.makeAwardsBook(userId: userId)
      progress = services.makeProgressStatus(userId: userId, today: today)
      built = true
      Task { await awards?.load() }
      Task { await progress?.load() }
      Task {
        koaTrial = KoaTrialStore.load(userId: userId)
        guard let data = await services.loadKoaLabData(userId: userId, today: today, profile: profileBook?.profile) else { return }
        koaLab = KoaLab.finding(data, today: today, hidden: KoaLabCard.hidden(userId: userId))
        // Thí nghiệm đã hết kỳ → kết luận (③a / ③b của mock E1).
        if let t = koaTrial {
          let samples = data[t.pair] ?? []
          let known = Dictionary(samples.map { ($0.date, $0.condition) }, uniquingKeysWith: { a, _ in a })
          let v = t.verdict(samples: samples, known: known, today: today)
          if case .running = v {} else { koaTrialVerdict = v }
        }
      }
      await signal?.load()
      // Sau tín hiệu: phân tích calo cần mục tiêu calo của hồ sơ.
      await metrics?.load(kcalTarget: kcalTarget)
    }
    // RN học khi app vào nền (`AppState` → `background`): đó mới là lúc cuộc
    // trò chuyện thật sự "xong".
    // `initial`: lần đầu tab dựng (chưa từng mở) cũng nhận lời mời.
    .onChange(of: path) { old, new in
      if old.contains(.chat), !new.contains(.chat) { onCoachClosed() }
    }
    .onChange(of: openCoach.wrappedValue, initial: true) { _, go in
      guard go else { return }
      openCoach.wrappedValue = false
      if path != [.chat] { path = [.chat] }
    }
    .onChange(of: openCommunity.wrappedValue, initial: true) { _, go in
      guard go else { return }
      openCommunity.wrappedValue = false
      guard CommunityGate.isOpen else { return }
      if path != [.community] { path = [.community] }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { chat?.appBackgrounded() }
      // Ra tiền cảnh: số hôm nay có thể đã đổi (ghi bữa / đồng bộ Health), hoặc
      // đã qua nửa đêm — lời chào, tóm tắt và chip đọc lại.
      if phase == .active { moveToToday() }
    }
    .onNewDay { moveToToday() }
    .onReceive(NotificationCenter.default.publisher(for: .healthSynced)) { _ in
      Task { await reloadAfterHealthSync() }
    }
    .onChange(of: isCurrentSession) { _, current in
      guard !current else { return }
      chat?.close()
      signal?.close()
      memory?.close()
      biometrics?.close()
      metrics?.close()
      steps?.close()
      sleep?.close()
      training?.close()
      goals?.close()
      measure?.close()
      photos?.close()
      awards?.close()
      progress?.close()
    }
  }

  private var lang: AppPreferences.Lang { services.preferences.lang }

  /// `calorieTargetFor(profile)` của tín hiệu hôm nay (mặc định 2200).
  private var kcalTarget: Double { signal?.signal.kcalTarget ?? 2200 }

  /// Sau một lượt đồng bộ Apple Health (giờ chỉ ở Cài đặt, hoặc tự chạy khi ra
  /// tiền cảnh): tín hiệu, ô chỉ số và insight hôm nay đọc lại.
  /// Kéo để làm mới — tab và trang chi tiết nhóm cùng một lượt.
  /// Màn "Xu hướng": yếu tố điểm hồi phục, bốn ô chỉ số và bảng 7 ngày. `top`: khối trạng thái khi mở
  /// từ hàng Hồi phục của Kết quả.
  private func trendsScreen(_ metrics: MetricHistoryBook, top: AnyView?) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        // Vào từ hàng "Hồi phục" thì tiêu đề là "Hồi phục", như các nhóm khác (22/12).
        Text(top == nil ? "assistant.trends" : "ps.g.recovery").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
        if let top { top }
        // Vì sao điểm như vậy (15/10, audit — Apple Health: chạm điểm xem yếu tố).
        ReadinessFactors(
          makeBook: { services.makeReadinessBook(userId: flow.today.userId, date: readinessDate) }, lang: lang,
          onOpenTraining: training == nil ? nil : { path.append(.training) },
          onOpenBiometrics: biometrics == nil ? nil : { path.append(.biometrics) })
        // D6 (04/12): trò chuyện chung đã ngừng — không còn nút "Hỏi Koa" từ biểu đồ.
        MetricPanelView(book: metrics, signal: signal, lang: lang, onAsk: nil)
      }
      .padding(DS.Spacing.md)
    }
    .ascndPage()
  }

  /// Hàng Kết quả / chữ A: Vận động, Giấc ngủ, Dinh dưỡng, Hồi phục mở THẲNG màn đầy đủ, trạng thái và
  /// lời khuyên ở đầu (Kiệt 04/12: "Vào thẳng màn đầy đủ" — bỏ biểu đồ lặp xong, trang nhóm chỉ còn
  /// vài dòng chữ). Tập luyện, Cơ thể (có nội dung riêng) và nhóm mà màn đầy đủ chưa dựng được: trang nhóm.
  @ViewBuilder private func groupScreen(_ r: ProgressStatus.Result) -> some View {
    // Không có dòng số: màn đầy đủ đã có ô số ấy (đạm TB, giờ ngủ TB, bước TB).
    let head = ProgressStatusHeader(result: r, numbers: false)
    switch r.group {
    case .steps where steps != nil:
      StepsView(book: steps!, top: AnyView(head))
    case .sleep where sleep != nil:
      SleepInsightsView(book: sleep!, lang: lang, top: AnyView(head), onChanged: { Task { await refreshAll() } })
    case .recovery where metrics != nil:
      trendsScreen(metrics!, top: AnyView(head))
    case .nutrition:
      InsightsScreen(
        userId: flow.today.userId,
        top: AnyView(VStack(alignment: .leading, spacing: DS.Spacing.md) {
          head
          if let s = progressSnapshot { ProgressNutritionRows(s: s, kcal: false) }
        }))
    default:
      ProgressGroupView(
        result: r, snapshot: progressSnapshot, week: trainingWindow,
        openTrends: metrics == nil ? nil : { path.append(.trends) },
        openSteps: steps == nil ? nil : { path.append(.steps) },
        openSleep: sleep == nil ? nil : { path.append(.sleep) },
        openNutrition: { path.append(.nutrition) },
        refresh: refreshAll)
    }
  }

  private func refreshAll() async {
    await progress?.load()
    await signal?.load()
    await metrics?.load(kcalTarget: kcalTarget)
  }

  private func reloadAfterHealthSync() async {
    await signal?.load()
    await metrics?.load(kcalTarget: kcalTarget)
  }

  private func moveToToday() {
    let today = Self.today()
    Task {
      await signal?.move(to: today)
      await progress?.move(to: today)
      await metrics?.move(to: today, kcalTarget: kcalTarget)
      await steps?.move(to: today)
      await goals?.move(to: today)
    }
  }

  private static func today() -> LocalDate { LocalDate(SystemWallClock().nowMillis(), in: .current) }

  private var isCurrentSession: Bool {
    services.session.session?.userId == flow.today.userId
  }

  // MARK: - Đầu trang

  private var header: some View {
    // Bỏ dòng "Tuần 19 – 25 tháng 10" ở trên tiêu đề (Kiệt 22/10).
    VStack(alignment: .leading, spacing: 0) {
      Text("tab.progress")
        .font(.largeTitle.bold())
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .accessibilityAddTraits(.isHeader)
    }
  }

  // MARK: - Tiến bộ theo trạng thái (mock bản 10)

  /// Tập luyện ở "Kết quả" theo 7 ngày gần nhất, không theo tuần lịch (Kiệt 17/12). Tuần của Koa
  /// (thưởng) vẫn theo tuần lịch ở phòng Koa / Hôm nay.
  private var trainingWindow: KoaWeek.State? {
    ProgressStatus.trainingWindow(
      today: flow.today.today, library: flow.today.library, trained: flow.today.trained,
      paused: services.koaPausedDay(userId: flow.today.userId, today: flow.today.today), walkOnly: KoaWeek.walkOnly(services.koaGainsHistory?.days))
  }

  private var progressSnapshot: ProgressStatusBook.Snapshot? {
    if case .ready(let s) = progress?.phase { return s }
    return nil
  }

  private var progressResults: [ProgressStatus.Result]? {
    let goal = Double(StepsGoalStore(store: UserDefaultsStore(), userId: flow.today.userId).goal)
    return progress?.results(training: ProgressStatus.training(trainingWindow, today: flow.today.today), stepsGoal: goal)
  }

  private func attentionLine(_ results: [ProgressStatus.Result]) -> String? {
    let n = results.filter { $0.level == .attention }.count
    guard n > 0 else { return nil }
    return n == 1 ? String(localized: "ps.attentionCount.one") : String(localized: "ps.attentionCount \(n)")
  }

  /// "7 ngày qua" (trước 17/12: "Tuần này"): nhóm cần chú ý quan trọng nhất (luật, không AI).
  @ViewBuilder private func focusBlock(_ results: [ProgressStatus.Result]) -> some View {
    // Hụt nhất trước (cùng thứ tự với hàng Kết quả, Kiệt 11/12); có nhóm "Tốt" thì nói cả phần ổn.
    let focus = ProgressResultsList.sorted(results).filter { $0.level == .attention }.map(\.group)
    let good = results.filter { $0.level == .good }.map { ProgressStyle.name($0.group).lowercased() }
    let near = ProgressResultsList.sorted(results).filter { $0.level == .near }.map { ProgressStyle.name($0.group).lowercased() }
    let text: String = if focus.isEmpty, !near.isEmpty {
      // Chỉ còn nhóm hụt ít (Kiệt 11/12): khích lệ, không "đáng chú ý".
      String(localized: "ps.focus.near \(near.formatted(.list(type: .and).locale(.app)))")
    } else if let first = focus.first, !good.isEmpty {
      String(localized: "ps.focus.mixed \(good.formatted(.list(type: .and).locale(.app))) \(ProgressStyle.name(first).lowercased())")
    } else if let first = focus.first {
      focus.count > 1
        ? String(localized: "ps.focus.two \(ProgressStyle.name(first)) \(ProgressStyle.name(focus[1]).lowercased())")
        : String(localized: "ps.focus.one \(ProgressStyle.name(first))")
    } else if results.allSatisfy({ $0.level == .insufficient }) {
      String(localized: "ps.focus.empty")
    } else {
      String(localized: "ps.focus.good")
    }
    VStack(alignment: .leading, spacing: 4) {
      Text("ps.week").font(DS.TextStyle.sized(22, .bold)).tracking(-0.3)
        .accessibilityAddTraits(.isHeader)
      Text(verbatim: text)
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.top, DS.Spacing.xs)
  }

  /// "Mới nhất: Tuần lửa · 29/29" (Kiệt 11/12) — huy chương vừa nhận nói nhiều hơn một con số.
  private var awardsLine: String? {
    guard case .ready = awards?.phase, let awards else { return nil }
    let count = "\(awards.earnedCount)/\(Awards.catalogue.count)"
    guard let latest = Awards.recent(awards.earned.values).first(where: { $0.earnedAt != nil }),
      let title = AwardText.text(latest.key, lang: lang)?.title ?? latest.title
    else { return count }
    return String(localized: "ps.awards.latest \(title) \(count)")
  }

  /// "Về các kết quả này" + lời nhắc y tế (như Health).
  private var about: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("ps.about.title").font(DS.TextStyle.headline)
      Text("ps.about.body").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Text("ps.about.medical").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func sectionHeader(_ key: LocalizedStringKey, trailing: String?, info: Bool = false) -> some View {
    HStack(alignment: .firstTextBaseline) {
      sectionTitle(key)
      // "Về các kết quả này" thu vào nút ⓘ (Kiệt 11/12) thay vì đoạn dài cuối trang.
      if info {
        Button { showAbout = true } label: {
          Image(systemName: "info.circle")
            .font(.body.weight(.medium))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(height: 24)
        .accessibilityLabel(Text("ps.about.title"))
        .sheet(isPresented: $showAbout) {
          about
            .padding(DS.Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .presentationDetents([.height(280)])
            .presentationDragIndicator(.visible)
        }
      }
      Spacer(minLength: 0)
      if let trailing {
        Text(verbatim: trailing).font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
  }

  /// Ngày của bảng yếu tố: hôm nay nếu có điểm, không thì ngày gần nhất có điểm.
  private var readinessDate: LocalDate {
    if signal?.signal.readiness == nil, case .ready(let a) = metrics?.phase, metrics?.kind == .readiness,
      let latest = AssistantSummary.latest(a.bars)
    {
      return latest.date
    }
    return Self.today()
  }

  /// Mở trang của một hàng "Thêm" — trang phóng ra từ hàng vừa chạm (03/12).
  private func openMore(_ route: AssistantRoute) {
    moreSource = route
    path.append(route)
  }

  private func sectionTitle(_ key: LocalizedStringKey) -> some View {
    Text(key)
      .font(DS.TextStyle.sized(20, .bold)).tracking(-0.3)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .padding(.top, DS.Spacing.sm)
      .accessibilityAddTraits(.isHeader)
  }

  // MARK: - Công cụ

  private struct Tool: Identifiable {
    let route: AssistantRoute
    /// `progress.tool.<idName>` — ảnh và kiểm "Tất cả công cụ".
    let idName: String
    let symbol: String
    let tint: Color
    let label: String
    let hint: String
    var id: AssistantRoute { route }
  }

  /// Đã có trên trang Tiến bộ: Vận động và Giấc ngủ là hàng Kết quả (màn đầy đủ mở từ
  /// chi tiết nhóm). Lưới phụ chỉ còn chỗ chưa hiện. Tổng kết tuần ở tab Performance (Kiệt 03/12).
  /// Tải tập luyện và Sinh trắc học đã sang "Thêm về hôm nay" ở Hôm nay (Kiệt 11/12) — route và màn giữ nguyên.
  private static let shownOnFeed: Set<AssistantRoute> = [.steps, .sleep, .training, .biometrics]

  /// Công cụ của Trợ lý. Số đo / Ảnh tiến trình / Hiệu chỉnh mục tiêu đã có ở
  /// Tập luyện → Cơ thể — bỏ khỏi đây (15/10, audit toàn app: phần cơ thể bị chia
  /// đôi); màn và route vẫn giữ.
  private var availableTools: [Tool] {
    var out: [Tool] = []
    // Tổng kết tuần và trí nhớ coach cần edge function AI — ẩn khi chưa deploy.
    if steps != nil {
      out.append(
        Tool(
          route: .steps, idName: "steps", symbol: "figure.walk", tint: DS.Color.metricBlue.swiftUI,
          label: String(localized: "assistant.tool.steps"), hint: String(localized: "assistant.tool.steps.hint")))
    }
    if training != nil {
      out.append(
        Tool(
          route: .training, idName: "training", symbol: "dumbbell.fill", tint: DS.Color.metricRose.swiftUI,
          label: String(localized: "assistant.tool.training"), hint: String(localized: "assistant.tool.training.hint")))
    }
    if biometrics != nil {
      out.append(
        Tool(
          route: .biometrics, idName: "biometrics", symbol: "heart.fill", tint: DS.Color.readinessRed.swiftUI,
          label: String(localized: "assistant.tool.bio"), hint: String(localized: "assistant.tool.bio.hint")))
    }
    if sleep != nil {
      out.append(
        Tool(
          route: .sleep, idName: "sleep", symbol: "moon.fill", tint: DS.Color.metricPurple.swiftUI,
          label: String(localized: "assistant.tool.sleep"), hint: String(localized: "assistant.tool.sleep.hint")))
    }
    // D6 (04/12): "Koa nhớ gì" chuyển sang Cài đặt › Dữ liệu AI (xem / xoá / tải) — không còn ô ở đây.
    return out.filter { !Self.shownOnFeed.contains($0.route) }
  }


  @ViewBuilder private var tools: some View {
    let list = availableTools
    if !list.isEmpty {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: DS.Spacing.sm), GridItem(.flexible())], spacing: DS.Spacing.sm
        ) {
          ForEach(list) { t in
            NavigationLink(value: t.route) {
              VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Image(systemName: t.symbol)
                  .font(.system(size: 18, weight: .semibold))
                  .foregroundStyle(t.tint)
                  .frame(width: 26, height: 26, alignment: .leading)
                  .accessibilityHidden(true)
                Text(verbatim: t.label)
                  .font(DS.TextStyle.headline)
                  .foregroundStyle(DS.Color.foreground.swiftUI)
                  .lineLimit(1)
                  .minimumScaleFactor(0.8)
                Text(verbatim: t.hint)
                  .font(DS.TextStyle.caption)
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                  .lineLimit(2, reservesSpace: true)
              }
              .padding(DS.Spacing.md)
              // Mọi ô cùng cao (15/10, audit: tên dài xuống dòng làm lưới lệch).
              .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
              .background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.md))
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("progress.tool.\(t.idName)")
          }
        }
      }
    }
  }
}


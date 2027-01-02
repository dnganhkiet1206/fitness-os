import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Khối "ngày" của tab Hôm nay (#527) — bản thiết kế chủ dự án đã duyệt,
/// phương án C (`docs/design/today/README.md`, `mock/RingOptions.dc.html`).
///
/// Khối gồm:
/// - Koa (chạm → phòng linh vật) mặc đồ đã mua, nét mặt theo ngày thật
///   (`KoaMood`, Koa đợt 1) và bong bóng nói về ngày / việc kế tiếp, với MỘT nút
///   đặc màu của việc ấy — điểm nhấn duy nhất của khối;
/// - không còn "N of 5" và viên "xu đang chờ" (19/10): số "xong hôm nay" duy nhất
///   ở "Hôm nay của bạn", và xu tự về — Koa mừng rỡ với "+N" bay lên;
/// - năm ống mảnh (ngủ / bữa / nước / buổi tập / bước) tô dần từ đáy; ống "kế
///   tiếp" có viền màu, quầng sáng nhẹ và nhãn "Next" — khớp bong bóng.
///
/// 15/10 (audit toàn app, chủ dự án chọn "Danh sách là chỗ ghi"): ống chỉ còn là
/// thanh tiến độ thấp, chạm không ghi — ghi ở "Ngày của bạn" (và "Ghi nhanh").
///
/// "Kế tiếp" và câu của Koa là `MascotLine` (port `mascotLine` của RN, có
/// golden) — không có câu nào được bịa; số liệu là `TodayDay` trên CÙNG
/// `DailySignals` của nhiệm vụ ngày. Lời chào khi chưa ghi gì là chữ của bản
/// thiết kế đã duyệt.
///
/// Kính thật của iOS 26 (`glassEffect`); máy cũ hơn dùng material hệ thống;
/// Reduce Transparency → nền đặc. Reduce Motion → không quầng sáng động.
struct TodayDayBlock: View {
  @Environment(\.locale) private var locale
  let room: MascotRoomController
  /// Tổng nước hôm nay của sổ nước (gồm lần còn chờ gửi) — như `useTodayWater`
  /// mà Koa của RN đọc: chạm "+250 ml" là ống và câu đổi ngay. `nil` khi sổ
  /// chưa đọc xong.
  var localWaterMl: Int?
  /// Nút trong bong bóng: ghi đúng việc kế tiếp.
  let onAct: (MascotRules.Quest) -> Void
  let onOpenRoom: () -> Void
  /// Nguồn zoom sang phòng linh vật (Koa phóng thành phòng).
  var zoom: Namespace.ID?
  /// Hồ sơ: mục tiêu kcal (ăn quá) và ngày sinh (mũ sinh nhật).
  var profile: Profile?
  /// Giờ muộn của người này (`KoaToday.riskHour`).
  var riskHour = KoaMood.riskHour
  /// Khoá `mascot_inventory` đang mặc — Koa ở đây mặc đúng đồ ở phòng.
  var equipped: [String] = []
  /// Thưởng vừa tự về và app thấy việc vừa xong → Koa mừng rỡ, "+N" bay lên.
  var reward: AppServices.KoaReward?
  /// Koa của ngày (nét mặt, câu, việc kế) — cho widget Koa (đợt 2C).
  var onKoa: ((KoaState) -> Void)?
  /// Tên buổi trong lịch hôm nay (chưa tập) — Koa "đợi ở phòng tập" (đợt 2).
  var planName: String?
  /// Today gọn (GĐ1, mock `daily-plan-today.html`): chỉ Koa nhỏ + dòng "hạng ·
  /// Gains". Việc chính ở `TodayPlanHero`; năm thanh và chuỗi ngày ghi rời Today
  /// (Kiệt 21/10 — dữ liệu chuỗi vẫn nguyên). Câu của Koa vẫn ra widget.
  var compact = false

  struct KoaState: Equatable {
    let emotion: KoaEmotion.Emotion
    let line: String
    let next: MascotRules.Quest?
    /// Vì sao Koa có nét mặt này, và ngày đã xong hết chưa (câu ngắn của widget).
    var reason = KoaMood.Reason.calm
    var allDone = false
    /// Ngày của trạng thái này: Koa ngủ ở cả hai bên nửa đêm thì mọi thứ khác giống hệt, mà widget vẫn phải sang ngày.
    var day: LocalDate?
  }

  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  /// Nhãn "Koa" lớn theo Dynamic Type (#795 đợt 2c: bộ kiểm accessibility báo cỡ cố định); mặc định 12.
  @ScaledMetric(relativeTo: .caption) private var nameSize: CGFloat = 12
  // Chữ còn lại của thẻ lớn theo Dynamic Type (nối tiếp #795 đợt 2c, cùng thang `ptNN` của
  // `TodayDayCard`). Tên theo cỡ ở mức chữ mặc định, đúng bản thiết kế đã duyệt: ở mặc định thẻ
  // không đổi. `nameSize` giữ riêng cho nhãn "Koa".
  @ScaledMetric(relativeTo: .caption2) private var pt11: CGFloat = 11
  @ScaledMetric(relativeTo: .caption) private var pt12: CGFloat = 12
  @ScaledMetric(relativeTo: .footnote) private var pt13: CGFloat = 13
  @ScaledMetric(relativeTo: .subheadline) private var pt14: CGFloat = 14
  @ScaledMetric(relativeTo: .body) private var pt17: CGFloat = 17
  @Environment(\.colorScheme) private var scheme
  @Environment(AppServices.self) private var services: AppServices?
  /// Được khen hôm nay chưa (khen một lần mỗi ngày, `allowPraise`).
  @State private var praiseAllowed = false

  /// Hành động một lần (mừng rỡ) đè lên nét mặt của ngày, rồi tự trả về.
  @State private var oneShot: KoaEmotion.Emotion?
  @State private var burst: AppServices.KoaReward?

  /// Đã khen trong phiên app này — giữ câu khen đến hết phiên.
  @MainActor static var praisedThisSession = false
  /// `ACTION_MS.celebrate`.
  static let celebrateFor: Duration = .milliseconds(2600)

  var body: some View {
    // KOA-T49: mốc hành trình tính MỘT lần mỗi lượt vẽ (trước: ba lần — ở `.task(id:)`, trong task, và trong
    // `content` mỗi phút), mỗi lần dựng lại cả hành trình từ lịch sử Gains.
    let moment = shownMoment
    TimelineView(.periodic(from: .now, by: 60)) { context in
      content(
        hour: Calendar.current.component(.hour, from: context.date),
        minute: Calendar.current.component(.minute, from: context.date), moment: moment)
    }
  }

  /// Koa vừa nói mốc ở Hôm nay: một sự kiện mỗi mốc (#793), và là "đã nhắc" (KOA-T60, KOA_ECOSYSTEM.md §bộ điều
  /// phối). Đánh dấu có hiệu lực từ lần ghé sau, nên trong lần này phòng Koa vẫn nói cùng mốc. 22/12: dạng gọn hiện
  /// câu mốc từ 21/12 nên cũng tính là đã nhắc; mốc bị một chuyện gấp hơn che (`milestoneMayLead`) thì chưa.
  private func noteShown(_ moment: KoaJourney.Moment?) {
    // app ở nền vẫn vẽ lại màn (ảnh chụp cho bộ chuyển app): không ai nhìn thì chưa phải đã nhắc
    guard let m = moment, scenePhase == .active else { return }
    KoaMomentsStore.markSeen(m.id, userId: room.userId)
    Telemetry.once(
      .koaMomentShown, key: KoaAnalytics.momentKey(m, place: .today), userId: room.userId,
      KoaAnalytics.momentProps(m, place: .today))
  }

  private var shownMoment: KoaJourney.Moment? {
    KoaMomentsStore.next(services, userId: room.userId, today: room.today)
  }

  private var rhythm: KoaRhythm.State? {
    guard let h = services?.koaGainsHistory else { return nil }
    let paused: (LocalDate) -> Bool = services?.koaPausedDay(userId: room.userId, today: room.today) ?? { _ in false }
    return KoaRhythm.state(h.days, week: h.week, paused: paused, today: room.today)
  }

  private var lang: AppPreferences.Lang { AppPreferences.Lang(rawValue: String(locale.identifier.prefix(2))) ?? .vi }

  @ViewBuilder private func content(hour: Int, minute: Int, moment: KoaJourney.Moment?) -> some View {
    let pending = services?.todayPending(userId: room.userId, today: room.today)
    let signals = TodayDay.merging(room.signals, localWaterMl: localWaterMl, pending: pending)
    let tubes = TodayDay.tubes(signals, stepsGoal: room.stepsGoal)
    // D5 (04/12): Koa là gương mặt của Daily Plan cùng người, cùng ngày — không bao giờ một lời khuyên thứ hai.
    let plan = services?.dailyPlan.flatMap { $0.userId == room.userId && $0.date == room.today ? $0.result : nil }
    let dayMood = KoaToday.read(
      room: room, localWaterMl: localWaterMl, pending: pending, profile: profile, riskHour: riskHour, hour: hour,
      minute: minute, plan: plan)
    // Koa sống theo lịch tập (đợt 2): pump / đợi đè lên Koa của ngày.
    // Kế hoạch bảo hồi phục → không "đợi tập" / không mặt tập (bất biến D5) — luật ở `KoaMood.resolve`.
    let faced = KoaMood.resolve(dayMood, phase: schedulePhase(hour: hour, minute: minute, plan: plan), plan: plan)
    let sched: KoaSchedule.Phase? = faced.reason == .pump ? .pump : faced.reason == .waiting ? .waiting : nil
    // KOA-T14: câu dự phòng (`MascotLine`) phải hợp với nét mặt của ngày — không khen khi Koa mệt / lo. Kế hoạch bảo
    // nghỉ, đang tập dở, chưa tới (đã qua) giờ tập thì không hỏi buổi tập (1.2, 2.3, 22/12).
    let clock = services?.trainingClock(userId: room.userId, today: room.today) ?? TrainingClock.fallback
    let line = MascotLine.coherent(
      TodayDay.line(
        signals, plan: plan, questDay: room.questDay, clock: clock, hour: hour, minute: minute, mood: faced.reason),
      with: dayMood.emotion)
    let dayNext = line.gap.map(TodayDay.quest)
    let daySaid = KoaToday.line(faced, signals: signals, plan: plan, questDay: room.questDay)
    // Mốc mới của hành trình (lên hạng, tuần đủ buổi, kỷ lục…), mỗi mốc một lần (`moment`, tính một lần ở `body`), và
    // chỉ khi không có chuyện gấp hơn: đêm, ốm, nghỉ, ngủ ít, buổi đang dở (1.3, 22/12).
    let lead = KoaMood.milestoneMayLead(faced.reason) ? moment : nil
    // Mặt đi cùng câu (KOA-T14): câu mốc hành trình → mặt tự hào; câu theo lịch tập → mặt theo lịch.
    let mood = lead != nil ? KoaMood.Read(emotion: .proud, reason: faced.reason) : faced
    let said = lead.map { KoaMomentsStore.line($0, lang: lang) } ?? sched.map(scheduleLine) ?? daySaid
    let next = sched.map { $0 == .pump ? nil : MascotRules.Quest.workout } ?? dayNext
    // Premium (20/10, Kiệt duyệt mock `today-koa-card.html` + `today-koa-meters.html`
    // kiểu 2): sáng = giấy ấm (A), tối = titan đen như widget (B); năm ống thay
    // bằng năm thanh ngang; câu Koa to không bong bóng; chân thẻ "x/5 · chuỗi".
    let dark = scheme == .dark
    let doneCount = tubes.filter(\.done).count
    let allDone = KoaToday.dayDone(room: room, signals: signals, plan: plan)
    // Widget luôn có câu (1.6, 22/12): ngày yên không việc gì tới giờ thì Koa chỉ "ở đây với bạn". Lời chào "ghi bên
    // dưới là Koa thức dậy" là của trang này, không ra widget.
    let state = KoaState(
      emotion: mood.emotion, line: said ?? Self.widgetLine(line), next: next, reason: mood.reason, allDone: allDone,
      day: room.today)
    let a11yState = Self.stateA11y(mood, record: lead != nil)
    if compact {
      compactRow(
        emotion: Self.compactEmotion(oneShot ?? mood.emotion), a11yState: a11yState,
        stateLine: Self.showsStateLine(mood, record: lead != nil) ? said : nil)
        .task(id: state) { onKoa?(state) }
        .task(id: scenePhase == .active ? lead?.id : nil) { noteShown(lead) }
        .task(id: allDone) { if allDone { KoaDoneMark.note(userId: room.userId, today: room.today) } }
        .onChange(of: reward?.id) { _, _ in celebrate() }
    } else {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .center, spacing: 12) {
        koa(oneShot ?? mood.emotion, a11yState: a11yState)
          .frame(width: 104, height: 104)
          .background(
            RadialGradient(
              colors: dark ? [.white.opacity(0.10), .white.opacity(0.02)] : [Color(red: 0.94, green: 0.90, blue: 0.85), Color(red: 0.97, green: 0.95, blue: 0.91)],
              center: UnitPoint(x: 0.5, y: 0.7), startRadius: 0, endRadius: 70),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        VStack(alignment: .leading, spacing: 6) {
          Text("koa.card.name")
            .font(.system(size: nameSize, weight: .semibold))
            .foregroundStyle(KoaCardInk.muted(dark))
          if let text = said ?? bubbleText(line, tubes: tubes) {
            Text(verbatim: text)
              .font(.system(size: pt17, weight: .semibold))
              .foregroundStyle(KoaCardInk.ink(dark))
              .fixedSize(horizontal: false, vertical: true)
              .id(text)
              .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
              .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: text)
          }
          if let next, next != .steps { nextButton(next, dark: dark) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      VStack(spacing: 10) {
        ForEach(tubes) { t in
          KoaBar(tube: t, isNext: t.quest == next, dark: dark, reduceMotion: reduceMotion, unit: services?.preferences.volumeUnit ?? .ml)
        }
      }
      HStack {
        Text(verbatim: "\(doneCount)/\(tubes.count)").font(.system(size: pt12, weight: .bold).monospacedDigit())
          .foregroundStyle(KoaCardInk.ink(dark))
          + Text(verbatim: " ") + Text("koa.card.doneToday").font(.system(size: pt12)).foregroundStyle(KoaCardInk.muted(dark))
        Spacer()
        // Nhịp 30 ngày thay chuỗi ngày (Kiệt duyệt 02/11): không có số liên tiếp để gãy
        if let rhythm, rhythm.sessions > 0 {
          Label(String(localized: "rhythm.short \(rhythm.sessions)"), systemImage: "circle.grid.3x3.fill")
            .font(.system(size: pt12, weight: .bold))
            .foregroundStyle(MascotRoomView.signalColor(.meal))
        }
      }
    }
    .padding(18)
    .background { KoaCardBackground(dark: dark) }
    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    // Bóng từ hình, không từ nội dung (05/12, "tụt fps") — xem `DSOuterShadow`.
    .background {
      DSOuterShadow(
        shape: RoundedRectangle(cornerRadius: 30, style: .continuous), color: .black.opacity(dark ? 0.25 : 0.08), radius: 14, y: 8)
    }
    // Việc kế tiếp đổi → nhãn và viền trượt sang ống mới; ống dâng như chất lỏng.
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: next)
    .task(id: line) { updatePraise(line) }
    // KOA-T40: dùng lại `state` đã dựng ở trên (trước dựng lại hai lần nữa mỗi lượt vẽ).
    .task(id: state) {
      onKoa?(state)
    }
    .task(id: lead?.id) { noteShown(lead) }
    .task(id: allDone) { if allDone { KoaDoneMark.note(userId: room.userId, today: room.today) } }
    .onChange(of: reward?.id) { _, _ in celebrate() }
    }
  }

  /// Nét mặt của Koa nhỏ ở dạng gọn: buồn / mệt / lo / ngượng / gồng sức ở cỡ 64 điểm trông như cau có
  /// (#802, 04/11, Kiệt giao E quyết) → nét bình thường. Câu Koa nói và widget vẫn theo tâm trạng thật.

  /// Koa nhỏ ở Hôm nay gọn: #802 (04/11) bỏ mọi mặt cau có; Kiệt 20/11 (audit Koa KOA-T14) chọn
  /// HIỆN mệt / lo — chúng nói điều gì đó về ngày (widget cũng hiện). Vẫn gộp buồn thoáng qua /
  /// ngượng / gồng sức về mặt thường.
  static func compactEmotion(_ e: KoaEmotion.Emotion) -> KoaEmotion.Emotion {
    switch e {
    case .sad, .oops, .curl: .idle
    default: e
    }
  }

  /// Koa's state for VoiceOver (D5): what Koa is doing, never only "Koa". Trạng thái Koa cho VoiceOver.
  static func stateA11y(_ mood: KoaMood.Read, record: Bool) -> String {
    if record { return String(localized: "koa.a11y.state.record") }
    switch mood.reason {
    case .recovery: return String(localized: "koa.a11y.state.recovery")
    case .ill: return String(localized: "koa.a11y.state.ill")
    case .paused: return String(localized: "koa.a11y.state.paused")
    case .welcomeBack: return String(localized: "koa.a11y.state.welcomeBack")
    case .allDone: return String(localized: "koa.a11y.state.done")
    case .doneEarlier: return String(localized: "koa.say.doneEarlier")
    case .night: return String(localized: "koa.a11y.state.night")
    case .waiting: return String(localized: "koa.a11y.state.ready")
    default: return String(localized: "koa.a11y.state.neutral")
    }
  }

  /// The compact strip says one short line only for the plan-face states (rest, welcome back, done, night, milestone);
  /// other days it stays quiet — the plan card below speaks. Since 21/12/2026 every face that differs from the
  /// everyday smile also says why (short night, good night, bedtime near, birthday, just trained).
  ///
  /// Koa ngồi nhắm mắt cả buổi sáng mà không một chữ giải thích là lỗi (Kiệt 21/12). `waiting` không cần câu:
  /// ở cỡ nhỏ mặt là mặt thường (`compactEmotion`).
  static func showsStateLine(_ mood: KoaMood.Read, record: Bool) -> Bool {
    switch mood.reason {
    case .recovery, .ill, .welcomeBack, .allDone, .night, .shortSleep, .rested, .windDown, .birthday, .pump,
      .midSession, .walked: true
    // Tạm nghỉ: thẻ ngay dưới đã nói ngày tập lại (01/01/2027).
    case .paused, .unread, .trained, .fed, .calm, .waiting, .doneEarlier: record
    }
  }

  /// Today gọn: Koa nhỏ (chạm → phòng) + tên + "hạng · Gains · còn N tới hạng sau".
  private func compactRow(emotion: KoaEmotion.Emotion, a11yState: String, stateLine: String?) -> some View {
    let g = room.gains
    let lang = services?.preferences.lang ?? .vi
    // Bậc trong hạng (10/11): mốc kế luôn gần và đổi ra số buổi tập.
    let tier = KoaGains.tier(g.points)
    let title = String(localized: "dp.gains \(KoaTierText.name(tier, lang: lang)) \(g.points)")
    return HStack(spacing: 12) {
      koa(emotion, a11yState: a11yState)
        .frame(width: 64, height: 64)
      VStack(alignment: .leading, spacing: 4) {
        Text("koa.card.name")
          .font(.system(size: nameSize, weight: .semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        VStack(alignment: .leading, spacing: 4) {
          // 17/12 (Kiệt, gọn màn): bỏ vạch bậc cạnh tên hạng — thanh + "còn N tới …" ngay dưới đã nói
          // cùng điều (vạch bậc vẫn ở phòng Koa).
          tierTitle(title)
          KoaTierBar(tier: tier)
          Text(KoaTierText.toNext(tier, lang: lang))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        // KOA-T57 (24/11): Gains của tài khoản này chưa về → khung chờ, không hiện "Newbie · 0 Gains" như số thật.
        .redacted(reason: gainsPending ? .placeholder : [])
        if let stateLine {
          Text(verbatim: stateLine)
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        // D9 (04/12): không nhắc "phòng bám bụi" ở Hôm nay — bụi vẫn ở phòng Koa, không làm áp lực ở đây.
      }
      Spacer(minLength: 0)
    }
    // Cả dải mở phòng Koa, không riêng hình (22/12): chữ và thanh bậc trông như một nút mà chạm vào không có gì xảy ra.
    .contentShape(Rectangle())
    .onTapGesture(perform: onOpenRoom)
    .accessibilityElement(children: .combine)
  }

  private var gainsPending: Bool { services.map { $0.koaGainsNow?.userId != room.userId } ?? false }

  /// Tên hạng · Gains; chật thì xuống dòng.
  private func tierTitle(_ title: String) -> some View {
    Text(title)
      .font(DS.TextStyle.headline)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .fixedSize(horizontal: false, vertical: true)
  }

  // MARK: - Koa theo lịch (đợt 2)

  private func schedulePhase(hour: Int, minute: Int, plan: DailyPlan.Result?) -> KoaSchedule.Phase? {
    guard let services else { return nil }
    return Self.schedulePhase(
      services: services, room: room, plannedToday: planName != nil, profile: profile, hour: hour, minute: minute,
      plan: plan)
  }

  /// Pha theo lịch của Koa — MỘT chỗ tính cho Hôm nay (kéo theo widget, qua `KoaState`) và phòng Koa
  /// (KOA-T30: trước chỉ Hôm nay dùng, phòng Koa vẫn mặt của ngày trong khi Hôm nay đang "đợi tập").
  @MainActor static func schedulePhase(
    services: AppServices, room: MascotRoomController, plannedToday: Bool, profile: Profile?, hour: Int, minute: Int,
    plan: DailyPlan.Result?
  ) -> KoaSchedule.Phase? {
    #if DEBUG
      if KoaToday.forced != nil { return nil }
    #endif
    guard let now = services.koaGainsNow, now.userId == room.userId else { return nil }
    // Một đồng hồ tập (2.3), và buổi vừa chốt trên máy tính ngay (1.4) — cho cả Hôm nay, widget lẫn phòng.
    let clock = services.trainingClock(userId: room.userId, today: room.today)
    return KoaSchedule.phase(
      gains: now.state, lastSessionAt: services.koaLastSession(userId: room.userId), now: SystemWallClock().nowMillis(),
      trainedToday: room.questDone(.workout) || KoaMood.planTrained(plan), plannedToday: plannedToday, hour: hour,
      habitHour: clock.hour, minute: minute, sleep: KoaMood.SleepWindow(profile: profile), habitMinute: clock.minute)
  }

  private func scheduleLine(_ p: KoaSchedule.Phase) -> String {
    switch p {
    case .pump: return String(localized: "koa.sched.pump")
    case .waiting:
      return planName.map { String(localized: "koa.sched.waiting \($0)") } ?? String(localized: "koa.sched.waiting.any")
    }
  }

  // MARK: - Koa

  /// Phần hình KHÔNG có tween khi đổi cảm xúc: dáng và đồ kèm cảm xúc (KOA-T48).
  struct Look: Hashable {
    let pose: KoaFlags.Pose
    let outfit: KoaFlags.Worn
  }

  static func look(_ emotion: KoaEmotion.Emotion) -> Look {
    let s = KoaEmotion.state(emotion)
    return Look(pose: s.pose, outfit: s.outfit)
  }

  @ViewBuilder private func figure(_ emotion: KoaEmotion.Emotion) -> some View {
    if compact {
      KoaRankPin(tier: KoaGains.tier(room.gains.points))
        .opacity(gainsPending ? 0.35 : 1)
    } else {
      MascotFigureView(emotion: emotion, equipped: equipped, size: 76, animated: !reduceMotion)
    }
  }

  private func koa(_ emotion: KoaEmotion.Emotion, a11yState: String) -> some View {
    Button(action: onOpenRoom) {
      // 22/12 (Kiệt: một màn một Koa): dạng gọn đứng ngay trên thẻ ảnh có Koa, nên ở đây là ghim hạng. Câu trạng
      // thái bên cạnh và VoiceOver vẫn nói Koa đang thế nào; widget vẫn nhận nét mặt của ngày.
      figure(emotion)
        .frame(width: compact ? 56 : 84, height: compact ? 64 : 96)
        // KOA-T48: đổi DÁNG / đồ (ngồi, cầm tạ, mũ) thì hình cũ mờ sang hình mới — dáng chưa có tween.
        // Chỉ đổi nét mặt thì giữ nguyên hình: mặt chuyển dần bằng tween của chính hình (`KoaFaceTween`),
        // đồng hồ thở / ánh nhìn không bị đặt lại, không vẽ hai hình chồng nhau 0,35 s.
        // Reduce Motion: đổi ngay.
        .id(Self.look(emotion))
        .transition(.opacity)
        .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: Self.look(emotion))
        .background(alignment: .bottom) {
          if !compact { Ellipse().fill(.black.opacity(0.08)).frame(width: 56, height: 8).blur(radius: 3) }
        }
        .overlay(alignment: .top) {
          if let burst {
            coinBurst(burst.amount)
              .id(burst.id)
              .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.94))
    .modifier(ZoomSource(id: "koa", space: zoom))
    .accessibilityLabel(Text(String(localized: "today.koa.a11y")))
    .accessibilityValue(Text(verbatim: a11yState))
    // Xu vừa về: rung nhẹ `.xpCoin`, không phải `.success` (chưa hoàn thành gì).
    // Chỉ rung lúc xu xuất hiện — `burst` về `nil` lúc bay xong cũng đổi
    // trigger, nên cổng `new == nil` để không rung thêm một tick lúc nó biến mất.
    .dsHaptic(trigger: burst?.id) { _, new in new == nil ? nil : DSHaptics.feedback(for: .xpCoin) }
  }

  /// "+N" vàng bay lên trên đầu Koa khi xu vừa về.
  private func coinBurst(_ amount: Int) -> some View {
    HStack(spacing: 3) {
      Image(systemName: "circle.circle.fill").font(.system(size: pt11, weight: .bold))
      Text(verbatim: "+\(amount)").font(.system(size: pt14, weight: .heavy).monospacedDigit())
    }
    .foregroundStyle(DS.Color.readinessYellow.swiftUI)
    .padding(.horizontal, 8)
    .frame(minHeight: 24)
    .todayGlass(cornerRadius: 12, solid: reduceTransparency)
    .offset(y: -14)
    .accessibilityHidden(true)
  }

  /// Thưởng vừa về: chỉ việc app THẤY vừa xong mới được mừng (không diễn lại
  /// những việc đã xong lúc app đóng).
  private func celebrate() {
    guard let reward, reward.seen, reward.userId == room.userId else { return }
    AccessibilityNotification.Announcement(String(localized: "koa.say.coins \(reward.amount)")).post()
    withAnimation(DSMotion.animation(DSMotion.emphasis, reduceMotion: reduceMotion)) {
      // Đúng cỡ việc vừa xong (3.5): mắt sao chỉ cho cả ngày, cả tuần, thưởng; ghi đêm ngủ ít thì không cười toe.
      oneShot = KoaPeek.emotion(reward.quest, allDone: reward.allDone)
      burst = reward
    }
    Task {
      try? await Task.sleep(for: Self.celebrateFor)
      guard burst == reward else { return }
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
        oneShot = nil
        burst = nil
      }
    }
  }

  // MARK: - Bong bóng

  /// Câu của Koa. Chưa ghi gì và chưa tới giờ việc nào → lời chào của bản thiết
  /// kế; đã xong hết việc tới giờ → khen (một lần mỗi ngày); chưa đọc được
  /// ngày → không bong bóng.
  private func bubbleText(_ line: MascotLine.Line, tubes: [TodayDay.Tube]) -> String? {
    switch line {
    case .ask(let t): return Self.ask(t)
    case .notice(let win, let gap):
      return String(localized: "today.koa.then \(Self.win(win)) \(Self.gap(gap))")
    case .praise: return praiseAllowed ? String(localized: "today.koa.praise") : nil
    case .silent:
      guard room.signals != nil, !tubes.contains(where: \.done) else { return nil }
      return String(localized: "today.koa.greet")
    }
  }

  /// Câu ra widget khi Koa không có câu riêng: việc kế tiếp, lời khen, hay chỉ "Koa ở đây với bạn" — không bao giờ trống.
  static func widgetLine(_ line: MascotLine.Line) -> String {
    switch line {
    case .ask(let t): ask(t)
    case .notice(let win, let gap): String(localized: "today.koa.then \(Self.win(win)) \(Self.gap(gap))")
    case .praise: String(localized: "today.koa.praise")
    case .silent: String(localized: "koa.say.calm")
    }
  }

  /// Nút "việc kế tiếp": viên đen (sáng) / trắng (tối) có chấm màu việc ấy.
  private func nextButton(_ next: MascotRules.Quest, dark: Bool) -> some View {
    Button { onAct(next) } label: {
      HStack(spacing: 6) {
        Circle().fill(MascotRoomView.signalColor(next)).frame(width: 8, height: 8)
        Text(Self.action(next)).font(.system(size: pt13, weight: .bold))
        Text(verbatim: "+\(TodayDay.coins(next))").font(.system(size: pt12, weight: .bold).monospacedDigit()).opacity(0.6)
      }
      .foregroundStyle(dark ? Color.black : .white)
      .padding(.horizontal, 12)
      .frame(minHeight: 32)
      .background(dark ? KoaCardInk.ink(true) : KoaCardInk.ink(false), in: Capsule())
      .frame(minHeight: 44)
      .contentShape(Capsule())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityLabel(Text(Self.action(next)))
    .accessibilityValue(Text(String(localized: "today.day.worth \(TodayDay.coins(next))")))
  }

  // MARK: - Khen một lần mỗi ngày

  private func updatePraise(_ line: MascotLine.Line) {
    guard line == .praise else { return }
    let key = "ascnd-koa-praised-on.\(room.userId)"
    let stored = UserDefaults.standard.string(forKey: key).flatMap { LocalDate($0) }
    praiseAllowed = MascotLine.allowPraise(praisedOn: stored, today: room.today, thisSession: Self.praisedThisSession)
    if praiseAllowed {
      Self.praisedThisSession = true
      UserDefaults.standard.set(room.today.description, forKey: key)
    }
  }

  // MARK: - Chữ

  static func name(_ q: MascotRules.Quest) -> String {
    switch q {
    case .sleep: String(localized: "today.sig.sleep")
    case .meal: String(localized: "today.sig.meal")
    case .water: String(localized: "today.sig.water")
    case .workout: String(localized: "today.sig.workout")
    case .steps: String(localized: "today.sig.steps")
    case .recovery: String(localized: "mr.signal.recovery")
    }
  }

  static func action(_ q: MascotRules.Quest) -> String {
    switch q {
    case .sleep: String(localized: "today.do.sleep")
    case .meal: String(localized: "today.do.meal")
    case .water: String(localized: "today.do.water")
    case .workout: String(localized: "today.do.workout")
    case .steps: String(localized: "today.sig.steps")
    case .recovery: String(localized: "mr.signal.recovery")
    }
  }

  static func ask(_ t: MascotLine.Thing) -> String {
    switch t {
    case .sleep: String(localized: "today.koa.ask.sleep")
    case .meal: String(localized: "today.koa.ask.meal")
    case .water: String(localized: "today.koa.ask.water")
    case .workout: String(localized: "today.koa.ask.workout")
    }
  }

  static func win(_ t: MascotLine.Thing) -> String {
    switch t {
    case .sleep: String(localized: "today.koa.win.sleep")
    case .meal: String(localized: "today.koa.win.meal")
    case .water: String(localized: "today.koa.win.water")
    case .workout: String(localized: "today.koa.win.workout")
    }
  }

  static func gap(_ t: MascotLine.Thing) -> String {
    switch t {
    case .sleep: String(localized: "today.koa.gap.sleep")
    case .meal: String(localized: "today.koa.gap.meal")
    case .water: String(localized: "today.koa.gap.water")
    case .workout: String(localized: "today.koa.gap.workout")
    }
  }

  /// Số dưới ống, Menlo: `7h40` · kcal · `0.8L` / `27oz` · số buổi · `4.1k`.
  static func value(_ t: TodayDay.Tube, unit: Water.Unit = .ml) -> String {
    switch t.quest {
    case .sleep:
      let m = Int(t.amount.rounded())
      return m <= 0 ? "0" : "\(m / 60)h\(String(format: "%02d", m % 60))"
    case .meal: return compact(t.amount)
    case .water:
      // Theo đơn vị đã chọn (trước: luôn lít, kể cả khi người dùng chọn oz).
      return Water.shortLabel(ml: t.amount, unit, locale: .app).replacingOccurrences(of: " ", with: "")
    case .workout: return "\(Int(t.amount))"
    case .steps, .recovery: return compact(t.amount)
    }
  }

  static func compact(_ v: Double) -> String {
    guard v >= 1000 else { return "\(Int(v.rounded()))" }
    return (v / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(.app)) + "k"
  }
}
/// Biểu tượng của từng việc trong ngày (dùng ở thanh việc). KOA-T40: view ống `TodayTube` cũ không còn chỗ
/// nào dùng — chỉ giữ lại biểu tượng.
enum TodayTube {
  static func glyph(_ q: MascotRules.Quest) -> String {
    switch q {
    case .sleep: "moon.fill"
    case .meal: "fork.knife"
    case .water: "drop.fill"
    case .workout: "dumbbell.fill"
    case .steps: "figure.walk"
    case .recovery: "bed.double.fill"
    }
  }
}

extension View {
  /// Mặt thẻ của tab Hôm nay: material hệ thống (Kiệt 11/12: thẻ cả app bỏ Liquid Glass — kính làm
  /// giật khi cuộn, đo trên iPhone; xem `DSGlassSurface`); Reduce Transparency → nền thẻ đặc.
  @ViewBuilder func todayGlass(cornerRadius: CGFloat, solid: Bool) -> some View {
    if solid {
      self.background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: cornerRadius))
    } else {
      self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
  }
}

/// Màu chữ của thẻ Koa (sáng: giấy ấm; tối: titan) — giá trị của widget Koa.
enum KoaCardInk {
  static func ink(_ dark: Bool) -> Color { dark ? Color(red: 245/255, green: 243/255, blue: 240/255) : Color(red: 28/255, green: 27/255, blue: 26/255) }
  static func muted(_ dark: Bool) -> Color { dark ? Color(red: 160/255, green: 156/255, blue: 150/255) : Color(red: 118/255, green: 112/255, blue: 104/255) }
  static func track(_ dark: Bool) -> Color { dark ? .white.opacity(0.10) : .black.opacity(0.07) }
}

/// Nền thẻ Koa: sáng = giấy ấm có viền sáng trên + quầng cam góc trên trái (A);
/// tối = titan đen chải ngang + quầng cam (B, như widget Koa).
struct KoaCardBackground: View {
  let dark: Bool
  var body: some View {
    ZStack {
      if dark {
        LinearGradient(colors: [Color(white: 0.15), Color(white: 0.08), Color(white: 0.06)], startPoint: .top, endPoint: .bottom)
        Canvas { ctx, size in
          var y: CGFloat = 0
          var i = 0
          while y < size.height {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: size.width, y: y))
            ctx.stroke(p, with: .color(.white.opacity(i % 3 == 0 ? 0.045 : 0.022)), lineWidth: 0.5)
            y += 2
            i += 1
          }
        }
      } else {
        LinearGradient(colors: [Color(red: 1, green: 0.98, blue: 0.95), Color(red: 0.97, green: 0.945, blue: 0.90)], startPoint: .top, endPoint: .bottom)
      }
      RadialGradient(
        colors: [Color(red: 1, green: 0.57, blue: 0.19).opacity(dark ? 0.24 : 0.20), .clear],
        center: UnitPoint(x: 0.05, y: 0.0), startRadius: 0, endRadius: 190)
      LinearGradient(stops: [.init(color: .white.opacity(dark ? 0.10 : 0.6), location: 0), .init(color: .clear, location: 0.12)], startPoint: .top, endPoint: .bottom)
      RoundedRectangle(cornerRadius: 30, style: .continuous)
        .strokeBorder(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05), lineWidth: 0.75)
    }
  }
}

/// Một chỉ số: biểu tượng · tên · thanh · số (mock kiểu 2). Việc kế tiếp: tên đậm
/// và nhãn "Tiếp".
struct KoaBar: View {
  let tube: TodayDay.Tube
  let isNext: Bool
  let dark: Bool
  let reduceMotion: Bool
  let unit: Water.Unit

  // Glyph và tên chỉ số lớn theo Dynamic Type, cùng thang `ptNN` của `TodayDayCard`; mặc định
  // 12 và 13,5.
  @ScaledMetric(relativeTo: .caption) private var pt12: CGFloat = 12
  @ScaledMetric(relativeTo: .footnote) private var pt13Half: CGFloat = 13.5

  var body: some View {
    let color = MascotRoomView.signalColor(tube.quest)
    HStack(spacing: 10) {
      Image(systemName: TodayTube.glyph(tube.quest))
        .font(.system(size: pt12, weight: .bold))
        .foregroundStyle(color)
        .frame(width: 18)
      Text(verbatim: TodayDayBlock.name(tube.quest))
        .font(.system(size: pt13Half, weight: isNext ? .bold : .regular))
        .foregroundStyle(KoaCardInk.ink(dark))
        .frame(width: 64, alignment: .leading)
        .lineLimit(1).minimumScaleFactor(0.8)
      GeometryReader { g in
        ZStack(alignment: .leading) {
          Capsule().fill(KoaCardInk.track(dark))
          Capsule().fill(color)
            .frame(width: tube.fill > 0 ? max(7, g.size.width * min(1, tube.fill)) : 0)
            .dsFillDelta(value: tube.fill, reduceMotion: reduceMotion)
        }
      }
      .frame(height: 7)
      Text(verbatim: tube.amount > 0 ? TodayDayBlock.value(tube, unit: unit) : "—")
        .font(DS.TextStyle.number(12.5, .caption).weight(.bold))
        .foregroundStyle(tube.done ? color : KoaCardInk.ink(dark))
        .frame(width: 58, alignment: .trailing)
        .lineLimit(1).minimumScaleFactor(0.7)
    }
    .frame(minHeight: 20)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: TodayDayBlock.name(tube.quest)))
    .accessibilityValue(Text(verbatim: [
      TodayDayBlock.value(tube, unit: unit),
      tube.done ? String(localized: "today.tube.done") : nil,
      isNext ? String(localized: "today.next") : nil,
    ].compactMap { $0 }.joined(separator: ", ")))
  }
}

import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Luồng onboarding (#527 1.3) — `components/ascnd/onboarding-flow.tsx` +
/// khung `onboarding/onboarding-screen.tsx` @ fac9ac2. Luật (thứ tự màn, bỏ màn,
/// khoá nút, câu ghi cuối, nháp bền theo người) nằm ở `OnboardingController`;
/// tệp này chỉ dựng màn.
///
/// Thiết kế lại 22/10 (Kiệt duyệt mock `onboarding_redesign_auth_style`): style màn
/// đăng nhập; 6 màn — Koa chào → mục tiêu (+ kinh nghiệm) → lịch tập → Về bạn (năm
/// số đo trong một danh sách) → Apple Health → kế hoạch (chỉ kcal + đạm) + buổi đầu.
/// Bốn mục tiêu (lên cơ / giảm mỡ / khoẻ hơn / giữ dáng); "recomp" và "endurance"
/// không còn ở onboarding (đổi được trong Cài đặt).
///
/// Dựng lại 01/01/2027 (Kiệt: "k cùng ngôn ngữ thiết kế với toàn app"): bỏ nền đen và ô kính riêng của màn đăng nhập,
/// dùng nền, thẻ, chip và màu nhấn như mọi trang khác, theo sáng / tối của máy; hình mục tiêu vẽ riêng (`GoalMark`). Câu hỏi và thứ tự giữ nguyên.
///
/// Khác RN, có chủ đích và ghi ra:
/// - màn Sức khoẻ (12): bật lại 15/10 (HealthKit đã có) — "Kết nối Apple Health"
///   xin quyền + đồng bộ lần đầu rồi đi tiếp, "Để sau" đi tiếp; máy không có
///   HealthKit thì bỏ màn như RN;
/// - chưa có Koa ở màn 01 / 13 và chưa có hình chiếc cân ở màn 08 (linh vật là
///   Phase 7) — không vẽ hình giả thay vào;
/// - cây thước có VoiceOver (vuốt lên / xuống đổi 1 đơn vị); thước RN không có.
struct OnboardingFlowView: View {
  let userId: String
  let gate: OnboardingGate
  @Environment(AppServices.self) private var services
  @State private var flow: OnboardingController?

  var body: some View {
    Group {
      if let flow, flow.loaded {
        OnboardingStepsView(flow: flow)
      } else {
        DSLoadingView(message: String(localized: "rootgate.loading"))
      }
    }
    // load-task: gốc của luồng, chỉ rời màn khi làm quen xong hay đăng xuất.
    .task {
      // Màn Sức khoẻ bật lại (15/10 — HealthKit đã có): ngày đầu không trống, bước /
      // giấc ngủ / nhịp tim về ngay từ lúc vào app.
      // Thẻ xin quyền vừa hỏi Apple Health thì bỏ màn này, không hỏi hai lần (01/01/2027).
      let asked = await services.health.isConnected()
      let c = services.makeOnboarding(
        userId: userId, gate: gate, healthAvailable: services.health.isAvailable && !asked)
      await c.load()
      flow = c
      // Đơn vị theo hồ sơ (`useUnits`): bản nhớ trước, rồi server. Hồ sơ về
      // muộn thì thước đổi theo, trừ khi người dùng đã chọn trong luồng.
      let profile = services.makeProfileBook(userId: userId)
      await profile.load()
      if let p = profile.profile { c.setDefaultUnits(height: p.unitsHeight, weight: p.unitsWeight) }
      await profile.refresh()
      if let p = profile.profile { c.setDefaultUnits(height: p.unitsHeight, weight: p.unitsWeight) }
    }
  }
}

struct OnboardingStepsView: View {
  let flow: OnboardingController
  /// Luồng debug (`ASCND_DEBUG_FLOW`, chỉ bản Debug): không xin quyền Apple Health,
  /// không lưu lịch chờ áp, không gửi telemetry — chỉ để xem giao diện.
  var dryRun = false
  @Environment(AppServices.self) private var services
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var forward = true
  @Environment(\.openURL) private var openURL
  @State private var failure: OnboardingFailureCopy?
  @State private var connecting = false
  /// Màn Về bạn: chạm Chiều cao / Cân nặng mở thước trong một tấm.
  @State private var ruler: RulerPick?
  @State private var dobOpen = false
  /// Chiều cao vùng cuộn: màn đầu đẩy chữ xuống sát nút.
  @State private var pageHeight: CGFloat = 0
  /// "Lấy từ Apple Health" ở màn Về bạn: đang đọc / Health không có gì.
  @State private var healthFilling = false
  @State private var healthEmpty = false

  private var step: OnboardingDraft.Step { flow.draft.step }

  var body: some View {
    ZStack {
      WarmPaper().ignoresSafeArea().accessibilityHidden(true)
      VStack(spacing: 0) {
        navRow
        ScrollView {
          screen(step)
            .padding(.horizontal, DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.md)
            .phoneColumn()
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageHeight = max(0, $0 - DS.Spacing.md - DS.Spacing.lg) }
        .id(step)
        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.push(from: forward ? .trailing : .leading))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        footer
      }
    }
    .dsHaptic(.selection, trigger: step)
    .dsHaptic(.selection, trigger: choiceKey)
    .dsHaptic(.goalCompleted, trigger: flow.finished, onChange: { _, done in done })
    .alert(
      Text("ASCND"),
      isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
      presenting: failure
    ) { _ in
      Button(String(localized: "onboarding.alert.ok")) { failure = nil }
    } message: { copy in
      Text(Self.message(copy))
    }
    .sheet(item: $ruler) { pick in
      RulerSheet(flow: flow, quantity: pick.quantity)
    }
    .sheet(isPresented: $dobOpen) {
      DobSheet(flow: flow)
    }
  }

  // MARK: - Khung

  /// Nút quay lại: mọi màn trừ màn chào. Màn cuối cũng có (22/12): kế hoạch nói rõ đang tính bằng số nào,
  /// nên thấy sai thì phải quay lại sửa được trước khi lưu.
  private var navRow: some View {
    HStack(spacing: DS.Spacing.sm) {
      if step != .welcome, !flow.finishing, !flow.finished {
        Button {
          go(forward: false)
        } label: {
          Image(systemName: "chevron.left")
            .font(.title3.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            // Vùng chạm 44 × 44 (audit UI 18/12: trước rộng 32).
            .frame(width: 44, height: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(String(localized: "onboarding.back")))
      }
      if let chapter { chapterBar(chapter) } else { Spacer(minLength: 0) }
      // Cân với nút quay lại để thanh tiến độ nằm giữa.
      if chapter != nil { Color.clear.frame(width: 44, height: 1) }
    }
    .frame(height: 44)
    .padding(.horizontal, DS.Spacing.md)
    .phoneColumn()
  }

  /// Ba chặng: mục tiêu · lịch · về bạn. Bước Apple Health thuộc chặng "về bạn" (dữ liệu của bạn): trước
  /// đây tới bước này thì thanh biến mất (#802, 04/11, Kiệt giao E quyết).
  private var chapter: Int? {
    switch step {
    case .intention: 1
    case .schedule: 2
    case .sex, .health: 3
    default: nil
    }
  }

  private func chapterBar(_ n: Int) -> some View {
    HStack(spacing: 6) {
      ForEach(1...3, id: \.self) { i in
        Capsule()
          .fill(i <= n ? WorkoutsHomeView.accent : DS.Color.ringTrack.swiftUI.opacity(0.5))
          .frame(height: 4)
      }
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement()
    .accessibilityLabel(Text(String(localized: "onb2.chapter \(n) \(3)")))
  }

  private var footer: some View {
    VStack(spacing: DS.Spacing.sm) {
      Button { primary() } label: {
        Text(ctaTitle)
      }
      .buttonStyle(.wideFilled)
      .disabled(!flow.canAdvance || flow.finishing || connecting)
      if step == .sex {
        Button {
          flow.useAverages()
          go(forward: true)
        } label: {
          Text(String(localized: "onb2.about.skip"))
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(flow.tooYoung ? 0.5 : 1))
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(flow.tooYoung)
      }
      if step == .health {
        Button {
          go(forward: true)
        } label: {
          Text(String(localized: "onboarding.health.later"))
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(connecting)
      }
      if step == .ready, firstSession != nil {
        Button {
          finishOrAdvance(startNow: false)
        } label: {
          Text(String(localized: "onboarding.ready.later"))
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(!flow.canAdvance || flow.finishing)
      }
      if step == .ready {
        // Dòng pháp lý MỞ ĐƯỢC tài liệu: một lời đồng ý cho văn bản không mở
        // nổi không phải lời đồng ý. Văn bản nằm trên web (Kiệt 01/01).
        Button {
          if let url = SiteLink.terms.url { openURL(url) }
        } label: {
          Text(String(localized: "onboarding.ready.legal"))
            .font(DS.TextStyle.caption)
            .underline()
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(.isLink)
      }
    }
    .padding(.horizontal, DS.Spacing.lg)
    .padding(.bottom, DS.Spacing.md)
    .phoneColumn()
  }

  private var ctaTitle: String {
    switch step {
    case .welcome: String(localized: "onboarding.start")
    case .sex: String(localized: "onb2.about.cta")
    case .ready: firstSession == nil ? String(localized: "onboarding.ready.cta") : String(localized: "onb2.ready.cta")
    case .health: String(localized: "onboarding.health.connect")
    default: String(localized: "onboarding.next")
    }
  }

  /// Buổi đầu của lịch vừa chọn (đợt 3).
  private var firstSession: (name: String, minutes: Int, session: StarterPrograms.Session)? {
    guard let c = flow.draft.schedule, let s = StarterPrograms.schedule(c).first?.session else { return nil }
    return (Self.sessionName(s), StarterPrograms.minutes(s, place: c.place, beginner: c.beginner), s)
  }

  private func primary() { finishOrAdvance(startNow: true) }

  private func finishOrAdvance(startNow: Bool) {
    if step == .ready {
      // Nháp bị xoá khi xong — giữ lịch lại trước để phiên app áp nó (`StarterPlan`).
      let choice = flow.draft.schedule
      let cue = flow.draft.trainingCue
      let userId = flow.userId
      // Cất TRƯỚC khi báo xong: `finish()` mở phiên app ngay bên trong nó, và phiên áp lịch chờ một lần
      // lúc dựng (22/12). Ghi hỏng thì ở lại màn này; bấm lại là cất đè.
      if !dryRun, let choice { StarterPlan.savePending(.init(choice: choice, startNow: startNow), userId: userId) }
      Task {
        if await flow.finish() {
          guard !dryRun else { return }
          if let cue { services.setTrainingCue(cue, userId: userId) }
          Telemetry.capture(.onboardingCompleted)
        } else if let f = flow.failure {
          failure = f.copy
        }
      }
    } else if step == .health, dryRun {
      go(forward: true)
    } else if step == .health {
      // Xin quyền + đồng bộ lần đầu; từ chối / lỗi vẫn đi tiếp — Cài đặt còn nút Đồng bộ.
      connecting = true
      Task {
        try? await services.health.syncNow(userId: flow.userId, lang: AppServices.appLang)
        connecting = false
        go(forward: true)
      }
    } else {
      go(forward: true)
    }
  }

  private func go(forward f: Bool) {
    forward = f
    // Lò xo token `standard` (12/12): cùng 0,25 s như `easeInOut` cũ nhưng bước mới lắng xuống
    // theo đà thay vì tăng / giảm tốc đều — khớp nhịp chuyển cảnh của phần còn lại của app.
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      _ = f ? flow.next() : flow.back()
    }
  }

  /// Mỗi lựa chọn đổi là một cú chạm có phản hồi (`Haptics.selection`).
  private var choiceKey: String {
    let d = flow.draft
    return [d.branch?.rawValue, d.goal, d.sex?.rawValue, d.activityLevel, d.trainingLevel, flow.heightUnit, flow.weightUnit]
      .map { $0 ?? "-" }.joined(separator: "|")
  }

  static func message(_ copy: OnboardingFailureCopy) -> String {
    switch copy {
    case .onlineOnly: String(localized: "onboarding.error.onlineOnly")
    case .duplicate: String(localized: "onboarding.error.duplicate")
    case .invalid: String(localized: "onboarding.error.invalid")
    case .signedOut: String(localized: "onboarding.error.signedOut")
    case .notFound: String(localized: "onboarding.error.notFound")
    case .server: String(localized: "onboarding.error.server")
    case .unknown: String(localized: "onboarding.error.unknown")
    case .statsRequired: String(localized: "onboarding.error.statsRequired")
    }
  }

  // MARK: - Ruột từng màn

  @ViewBuilder
  private func screen(_ s: OnboardingDraft.Step) -> some View {
    switch s {
    case .welcome: welcome
    case .intention: intention
    case .sex: about
    // Câu hỏi đã gộp vào màn khác (thiết kế lại 22/10) — không còn là một màn.
    case .goal, .dob, .height, .weight, .activity, .experience, .plan: EmptyView()
    case .schedule: schedule
    case .health: health
    case .ready: ready
    }
  }

  // MARK: - Lịch tập (đợt 3, mock `koa-wave3-activation.html`)

  private var schedule: some View {
    let c = flow.draft.schedule ?? .suggested(trainingLevel: flow.draft.trainingLevel)
    let valid = StarterPrograms.sessionCounts.contains(c.days.count)
    return VStack(alignment: .leading, spacing: DS.Spacing.lg) {
      Ask(q: String(localized: "onb2.week.q"), why: String(localized: "onb2.week.why"))
      VStack(alignment: .leading, spacing: DS.Spacing.xs) {
        HStack(spacing: 0) {
          ForEach(0..<7, id: \.self) { d in
            DayDot(text: Self.dayShort(d), selected: c.days.contains(d)) { flow.toggleDay(d) }
          }
        }
        Text(valid ? String(localized: "onb2.week.count \(c.days.count) \(7 - c.days.count)") : String(localized: "onb2.week.pick"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(valid ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
      }
      HStack(spacing: DS.Spacing.xs) {
        ForEach(StarterPrograms.Place.allCases, id: \.self) { p in
          ChoiceChip(title: Self.placeShort(p), on: c.place == p, tint: WorkoutsHomeView.accent, fills: true) { flow.setPlace(p) }
            .accessibilityHint(Text(Self.placeDesc(p)))
        }
      }
      if valid {
        VStack(spacing: 0) {
          ForEach(Array(StarterPrograms.schedule(c).enumerated()), id: \.element.day) { i, row in
            if i > 0 { GlassDivider() }
            HStack(spacing: DS.Spacing.sm) {
              Text(verbatim: Self.dayShort(row.day))
                .font(DS.TextStyle.footnote.weight(.semibold))
                .foregroundStyle(WorkoutsHomeView.accent)
                .frame(width: 32, alignment: .leading)
              Text(verbatim: Self.sessionName(row.session))
              Spacer()
              Text(String(localized: "today.minutes \(StarterPrograms.minutes(row.session, place: c.place, beginner: c.beginner))"))
                .font(DS.TextStyle.number(13, .footnote))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .padding(.horizontal, DS.Spacing.md)
            .frame(minHeight: 44)
          }
        }
        .dsCard()
        cueChoices
        Text(String(localized: "onboarding.schedule.editLater"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
  }

  /// "Mình sẽ tập sau khi…" và "Nếu hôm đó bận thì…" (Kiệt duyệt mock 03/11): kế hoạch
  /// "nếu… thì…", bỏ qua được. Không thêm màn: nằm ngay dưới lịch tuần.
  private var cueChoices: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Eyebrow(text: String(localized: "cue.after.q"))
      FlowPills(items: TrainingCue.Anchor.allCases, label: \.label,
                selected: { flow.draft.trainingCue?.anchor == $0 }) { flow.setTrainingCue($0) }
      if let cue = flow.draft.trainingCue {
        if cue.anchor == .custom {
          DatePicker(
            String(localized: "cue.time"),
            selection: Binding(
              get: { Calendar.current.date(from: DateComponents(hour: cue.clock.hour, minute: cue.clock.minute)) ?? .now },
              set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                flow.setCueClock(ReminderClock(hour: c.hour ?? 18, minute: c.minute ?? 0))
              }),
            displayedComponents: .hourAndMinute)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        }
        Eyebrow(text: String(localized: "cue.busy.q"))
          .padding(.top, DS.Spacing.sm)
        FlowPills(items: TrainingCue.Busy.allCases, label: \.label,
                  selected: { flow.draft.trainingCue?.busy == $0 }) { flow.setBusy($0) }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("onboarding.cue")
  }

  /// Màn mục tiêu (gộp mục tiêu + kinh nghiệm): bốn mục tiêu, ba mức đã tập.
  private var intention: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.lg) {
      Ask(q: String(localized: "onb2.goal.q"), why: String(localized: "onb2.goal.why"))
      // Chữ trợ năng: một cột, mô tả đủ chỗ.
      let columns = typeSize.isAccessibilitySize ? 1 : 2
      let goals = OnboardingRules.primaryGoals
      VStack(spacing: DS.Spacing.sm) {
        ForEach(Array(stride(from: 0, to: goals.count, by: columns)), id: \.self) { start in
          HStack(spacing: DS.Spacing.sm) {
            ForEach(goals[start..<min(start + columns, goals.count)], id: \.self) { g in
              GoalCard(
                goal: g, label: Self.primaryGoalLabel(g), desc: Self.primaryGoalDesc(g),
                selected: flow.draft.goal == g
              ) { flow.pickPrimaryGoal(g) }
            }
          }
          // hai thẻ một hàng cao bằng nhau
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      VStack(alignment: .leading, spacing: DS.Spacing.xs) {
        Eyebrow(text: String(localized: "onb2.exp.q"))
        HStack(spacing: DS.Spacing.xs) {
          ForEach(OnboardingDraft.trainingLevels, id: \.self) { l in
            ChoiceChip(title: Self.expShort(l), on: flow.draft.trainingLevel == l, tint: WorkoutsHomeView.accent, fills: true) { _ = flow.pickTraining(l) }
              .accessibilityHint(Text(Self.expDesc(l)))
          }
        }
      }
    }
  }

  /// Màn Về bạn: năm số đo trong MỘT danh sách kính mờ (thay năm màn). Chiều cao /
  /// cân nặng mở thước cũ trong một tấm; ngày sinh là bộ chọn gọn của hệ thống.
  private var about: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.lg) {
      Ask(q: String(localized: "onb2.about.q"), why: String(localized: "onb2.about.why"))
      if services.health.isAvailable {
        // Mock onboarding 22/10: điền sẵn số đo từ Apple Health (chỉ đọc, chỉ khi bấm).
        Button(action: fillFromHealth) {
          HStack(spacing: 8) {
            Image(systemName: "heart.fill")
              .foregroundStyle(DS.Color.metricRose.swiftUI)
              .accessibilityHidden(true)
            Text(String(localized: "onb2.about.health"))
            if healthFilling { ProgressView().controlSize(.small)}
          }
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(maxWidth: .infinity, minHeight: 48)
          .dsCard()
        }
        .buttonStyle(TodayPressStyle())
        .disabled(healthFilling)
        if healthEmpty {
          Text(String(localized: "onb2.about.health.none"))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(maxWidth: .infinity)
        }
      }
      VStack(spacing: 0) {
        Menu {
          ForEach(FitnessCalc.Sex.allCases, id: \.self) { sex in
            Button(Self.sexLabel(sex)) { flow.pickSex(sex) }
          }
        } label: {
          AboutRow(symbol: "person.fill", label: String(localized: "onb2.about.sex"), value: flow.draft.sex.map(Self.sexLabel))
        }
        GlassDivider()
        Button { dobOpen = true } label: {
          AboutRow(symbol: "calendar", label: String(localized: "onb2.about.dob"), value: aboutValue(flow.draft.dobKnown, dobText))
        }
        .accessibilityLabel(Text(verbatim: aboutLabel("onb2.about.dob", flow.draft.dobKnown, dobText)))
        GlassDivider()
        Button { ruler = RulerPick(quantity: .height) } label: {
          AboutRow(symbol: "ruler.fill", label: String(localized: "onb2.about.height"), value: aboutValue(flow.draft.heightKnown, heightText))
        }
        .accessibilityLabel(Text(verbatim: aboutLabel("onb2.about.height", flow.draft.heightKnown, heightText)))
        GlassDivider()
        Button { ruler = RulerPick(quantity: .weight) } label: {
          AboutRow(symbol: "scalemass.fill", label: String(localized: "onb2.about.weight"), value: aboutValue(flow.draft.weightKnown, weightText))
        }
        .accessibilityLabel(Text(verbatim: aboutLabel("onb2.about.weight", flow.draft.weightKnown, weightText)))
        GlassDivider()
        Menu {
          ForEach(OnboardingDraft.activityLevels, id: \.self) { level in
            Button {
              _ = flow.pickActivity(level)
            } label: {
              Text(Self.activityLabel(level))
              Text(Self.activityDesc(level))
            }
          }
        } label: {
          AboutRow(symbol: "figure.walk", label: String(localized: "onb2.about.activity"), value: flow.draft.activityLevel.map(Self.activityLabel))
        }
      }
      .dsCard()
      if flow.dobInvalid {
        FieldError(text: String(localized: "onboarding.dob.bad"))
      }
      if flow.tooYoung {
        FieldError(text: String(localized: "onboarding.dob.young \(AgeRules.minimum)"))
      }
      if let e = statError {
        FieldError(text: e)
      }
    }
  }

  private func fillFromHealth() {
    healthFilling = true
    healthEmpty = false
    Task {
      let stats = await services.health.bodyStats()
      healthEmpty = flow.fill(from: stats) == 0
      healthFilling = false
    }
  }

  /// Chưa chọn thì dòng ghi "Chọn", không hiện số mặc định như thể đã trả lời. Đã bấm "dùng số trung bình"
  /// thì hiện đúng số đang dùng.
  private func aboutValue(_ known: Bool, _ text: String) -> String? {
    known || flow.draft.averages == true ? text : nil
  }

  private func aboutLabel(_ key: String.LocalizationValue, _ known: Bool, _ text: String) -> String {
    "\(String(localized: key)): \(aboutValue(known, text) ?? String(localized: "onb2.about.choose"))"
  }

  private var dobText: String {
    Self.date(flow.draft.dob).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(.app))
  }

  private var heightText: String {
    OnboardingRuler.formatHeight(Double(flow.draft.heightCm) ?? 0, unit: flow.heightUnit)
  }

  private var weightText: String {
    let kg = Double(flow.draft.weightKg) ?? 0
    let v = Units.displayWeight(kg, unit: flow.weightUnit)
    return "\(OnboardingRuler.fixed1(v, locale: .app)) \(OnboardingRuler.weightLabel(flow.weightUnit))"
  }

  static func dayShort(_ d: Int) -> String {
    [
      String(localized: "onboarding.day.mon"), String(localized: "onboarding.day.tue"),
      String(localized: "onboarding.day.wed"), String(localized: "onboarding.day.thu"),
      String(localized: "onboarding.day.fri"), String(localized: "onboarding.day.sat"),
      String(localized: "onboarding.day.sun"),
    ][d]
  }

  static func placeDesc(_ p: StarterPrograms.Place) -> String {
    switch p {
    case .gym: String(localized: "onboarding.place.gym.desc")
    case .dumbbell: String(localized: "onboarding.place.dumbbell.desc")
    case .bodyweight: String(localized: "onboarding.place.bodyweight.desc")
    }
  }

  static func sessionName(_ s: StarterPrograms.Session) -> String { StarterPlan.sessionName(s) }

  /// Kết nối Apple Health (bật lại 15/10): bốn thứ app đọc, một câu về quyền riêng tư.
  private var health: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.lg) {
      Ask(q: String(localized: "onboarding.health.q"), why: String(localized: "onboarding.health.why"))
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        healthRow("moon.fill", String(localized: "onboarding.health.sleep"))
        healthRow("figure.walk", String(localized: "onboarding.health.steps"))
        healthRow("waveform.path.ecg", String(localized: "onboarding.health.heart"))
        healthRow("dumbbell.fill", String(localized: "onboarding.health.workouts"))
      }
      .padding(DS.Spacing.card)
      .frame(maxWidth: .infinity, alignment: .leading)
      .dsCard()
      Text(String(localized: "onboarding.health.privacy"))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }

  private func healthRow(_ symbol: String, _ text: String) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      IconTile(symbol, tint: DS.Color.metricRose.swiftUI)
      Text(text).font(DS.TextStyle.body).foregroundStyle(DS.Color.foreground.swiftUI)
    }
  }

  /// Màn đầu: cảnh Koa vẽ riêng cho màn này, một câu, một nút.
  private var welcome: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.lg) {
      HStack(spacing: 7) {
        Image("BrandMark").resizable().interpolation(.high).frame(width: 37, height: 37)
        Text(String(localized: "brand.name")).font(DS.TextStyle.sized(22, .bold)).tracking(0.6).foregroundStyle(DS.Color.foreground.swiftUI)
      }
      .accessibilityHidden(true)
      Spacer(minLength: 0)
      KoaSpotFigure(spot: .welcome, size: 250, animated: !reduceMotion, interactive: true, greet: true)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
      Spacer(minLength: 0)
      Ask(q: String(localized: "onb2.welcome.title"), why: String(localized: "onb2.welcome.sub"))
    }
    .frame(maxWidth: .infinity, minHeight: pageHeight, alignment: .leading)
  }

  /// Kế hoạch + buổi đầu (gộp màn kế hoạch và màn sẵn sàng): chỉ kcal và đạm (V1).
  private var ready: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      Ask(q: String(localized: "onb2.plan.title"), why: planLine)
      if let first = firstSession { FirstSessionCard(name: first.name, minutes: first.minutes, pose: Self.sessionPose(first.session)) }
      if let p = flow.attempt.plan {
        VStack(alignment: .leading, spacing: 4) {
          Eyebrow(text: String(localized: "onb2.plan.daily"))
          HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
            Text(p.targetKcal.formatted(.number.locale(.app)))
              .font(DS.TextStyle.hero)
              .monospacedDigit()
            Text(verbatim: Self.kcal)
              .font(DS.TextStyle.headline)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Text(String(localized: "onb2.plan.protein \(p.proteinG)"))
            .font(DS.TextStyle.headline)
          if flow.usesAverages {
            Text(String(localized: "onb2.plan.averages"))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          if flow.holdsDeficit {
            Text(String(localized: "onb2.plan.minor \(AgeRules.adult)"))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .padding(DS.Spacing.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsCard()
        .accessibilityElement(children: .combine)
      }
      // GĐ2: Gains là thang duy nhất — người mới ở hạng đầu.
      Text("onboarding.plan.gains")
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      if flow.finishing {
        ProgressView().frame(maxWidth: .infinity)
      }
      if let e = statError {
        FieldError(text: e)
      }
    }
  }

  /// "Lên cơ · T2 · T4 · T6".
  private var planLine: String {
    let days = (flow.draft.schedule?.days ?? []).map(Self.dayShort)
    return ([flow.draft.goal.map(Self.primaryGoalLabel)].compactMap { $0 } + days).joined(separator: " · ")
  }

  // MARK: - Chữ suy ra

  private static let kcal = "kcal"

  /// Câu báo số đo ngoài cận, theo đơn vị người dùng đang chọn (22/12).
  private var statError: String? {
    let missing = flow.attempt.missing
    if missing.contains(.heightCm) {
      return EditProfileView.outOfRange(.height, unit: flow.heightUnit)
    }
    if missing.contains(.weightKg) {
      return EditProfileView.outOfRange(.weight, unit: flow.weightUnit)
    }
    return nil
  }

  static func date(_ d: LocalDate) -> Date { d.calendarDate }

  static func localDate(_ date: Date) -> LocalDate { LocalDate(calendarDate: date) ?? OnboardingDraft.defaultDob }

  /// `GOAL_COPY`: `maintain` mượn chữ của nhánh "Giữ đều".
  static func goalLabel(_ g: String) -> String {
    switch g {
    case "bulk": String(localized: "onboarding.goal.bulk")
    case "cut": String(localized: "onboarding.goal.cut")
    case "recomp": String(localized: "onboarding.goal.recomp")
    case "strength": String(localized: "onboarding.goal.strength")
    case "endurance": String(localized: "onboarding.goal.endurance")
    default: String(localized: "onboarding.branch.maintain")
    }
  }

  static func primaryGoalLabel(_ g: String) -> String {
    switch g {
    case "bulk": String(localized: "onb2.goal.bulk")
    case "cut": String(localized: "onb2.goal.cut")
    case "strength": String(localized: "onb2.goal.strength")
    case "maintain": String(localized: "onb2.goal.maintain")
    default: goalLabel(g)
    }
  }

  static func primaryGoalDesc(_ g: String) -> String {
    switch g {
    case "bulk": String(localized: "onb2.goal.bulk.desc")
    case "cut": String(localized: "onb2.goal.cut.desc")
    case "strength": String(localized: "onb2.goal.strength.desc")
    default: String(localized: "onb2.goal.maintain.desc")
    }
  }

  static func sessionPose(_ s: StarterPrograms.Session) -> String {
    switch s {
    case .fullA, .fullB, .fullC: "workout-pose-plain"
    case .upperA, .upperB, .push: "workout-pose-chest"
    case .pull: "workout-pose-back"
    case .lowerA, .lowerB, .legs: "workout-pose-legs"
    }
  }

  static func expShort(_ l: String) -> String {
    switch l {
    case "beginner": String(localized: "onb2.exp.beginner")
    case "intermediate": String(localized: "onb2.exp.intermediate")
    default: String(localized: "onb2.exp.advanced")
    }
  }

  static func placeShort(_ p: StarterPrograms.Place) -> String {
    switch p {
    case .gym: String(localized: "onb2.place.gym")
    case .dumbbell: String(localized: "onb2.place.dumbbell")
    case .bodyweight: String(localized: "onb2.place.bodyweight")
    }
  }

  static func sexLabel(_ s: FitnessCalc.Sex) -> String {
    switch s {
    case .male: String(localized: "onboarding.sex.male")
    case .female: String(localized: "onboarding.sex.female")
    case .other: String(localized: "onboarding.sex.other")
    }
  }

  static func activityLabel(_ a: String) -> String {
    switch a {
    case "sedentary": String(localized: "onboarding.activity.sedentary")
    case "light": String(localized: "onboarding.activity.light")
    case "moderate": String(localized: "onboarding.activity.moderate")
    case "high": String(localized: "onboarding.activity.high")
    default: String(localized: "onboarding.activity.athlete")
    }
  }

  static func activityDesc(_ a: String) -> String {
    switch a {
    case "sedentary": String(localized: "onboarding.activity.sedentary.desc")
    case "light": String(localized: "onboarding.activity.light.desc")
    case "moderate": String(localized: "onboarding.activity.moderate.desc")
    case "high": String(localized: "onboarding.activity.high.desc")
    default: String(localized: "onboarding.activity.athlete.desc")
    }
  }

  static func expDesc(_ l: String) -> String {
    switch l {
    case "beginner": String(localized: "onboarding.exp.beginner.desc")
    case "intermediate": String(localized: "onboarding.exp.intermediate.desc")
    default: String(localized: "onboarding.exp.advanced.desc")
    }
  }
}

// MARK: - Màn thước (07 chiều cao, 08 cân nặng)

/// Dựng lại mỗi lần đổi đơn vị (`.id`): một thang mới là một cây thước mới,
/// và đặt nó vào hạt giống ghi số đang lưu về vạch của thang ấy — như `key`
/// của `HeightBody` / `WeightBody`.
private struct RulerScreen: View {
  let flow: OnboardingController
  let quantity: OnboardingRuler.Quantity
  /// Vạch thước đang đứng — số hiện trên màn đọc từ đây, không từ số đã lưu
  /// (thang lbs không khép vòng: đọc lại từ kg sẽ nhảy vạch).
  @State private var index: Int?

  private var scale: OnboardingRuler.Scale { quantity == .height ? flow.heightScale : flow.weightScale }
  private var unit: String { quantity == .height ? flow.heightUnit : flow.weightUnit }
  private var shown: Int { index ?? flow.rulerIndex(quantity) }
  private var value: Double { scale.value(at: shown) }

  var body: some View {
    VStack(spacing: DS.Spacing.md) {
      if quantity == .height {
        Ask(q: String(localized: "onboarding.height.q"), why: String(localized: "onboarding.height.why"))
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        Text(String(localized: "onboarding.weight.q"))
          .font(DS.TextStyle.largeTitle)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
      }
      // Bộ chọn đứng ngay dưới câu hỏi: nó quyết định câu trả lời được ĐỌC bằng gì.
      Picker(selection: Binding(get: { unit }, set: { u in
        if quantity == .height { flow.setUnits(height: u) } else { flow.setUnits(weight: u) }
      })) {
        ForEach(quantity == .height ? ["cm", "in"] : ["kg", "lbs"], id: \.self) { u in
          Text(verbatim: u).tag(u)
        }
      } label: {
        Text(verbatim: unit)
      }
      .pickerStyle(.segmented)
      .frame(width: 160)

      Spacer(minLength: DS.Spacing.md)
      VStack(spacing: DS.Spacing.xs) {
        Text(verbatim: big)
          .font(DS.TextStyle.hero)
          .monospacedDigit()
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .contentTransition(.numericText())
        Text(verbatim: small)
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .accessibilityHidden(true)
      Spacer(minLength: DS.Spacing.md)

      if quantity == .weight, let e = weightError {
        FieldError(text: e)
      }
      RulerStrip(
        scale: scale, seed: shown, haptics: quantity == .height,
        label: quantity == .height ? String(localized: "onboarding.height.q") : String(localized: "onboarding.weight.q"),
        readout: "\(big) \(small)"
      ) { i in
        index = i
        flow.commitRuler(quantity, index: i)
      }
      .padding(.horizontal, -DS.Spacing.lg)
      Text(String(localized: "onboarding.dragHint"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
    }
    .padding(.bottom, DS.Spacing.sm)
  }

  /// Hệ imperial đọc bằng hai dòng: `5'7"` như người ta nói, và `66.9 in` đổi
  /// theo TỪNG vạch để thước không trông như kẹt.
  private var big: String {
    if quantity == .height, unit == "in" {
      return OnboardingRuler.formatHeight(Units.heightToCm(value, unit: unit), unit: unit)
    }
    return OnboardingRuler.fixed1(value, locale: .app)
  }

  private var small: String {
    if quantity == .height {
      return unit == "in" ? "\(OnboardingRuler.fixed1(value, locale: .app)) in" : "cm"
    }
    return OnboardingRuler.weightLabel(unit)
  }

  private var weightError: String? {
    let missing = flow.attempt.missing
    if missing.contains(.heightCm) { return EditProfileView.outOfRange(.height, unit: flow.heightUnit) }
    if missing.contains(.weightKg) { return EditProfileView.outOfRange(.weight, unit: flow.weightUnit) }
    return nil
  }
}

/// Cây thước: vạch 4 điểm, vạch dài ở mỗi đơn vị tròn, kim giữa màn — `Ruler`
/// của `weight-goal-ruler.tsx`. Vạch đang đứng = `round(offset / 4)`, báo ra
/// chỉ khi nó ĐỔI (`useRulerIndex`).
///
/// Dùng chung với màn ghi cân (`LogWeightView`, #527 Phase 4) — MỘT cây thước,
/// như RN gom về `useRulerIndex` để bản chép không mang lỗi đã sửa ở bản kia.
struct RulerStrip: View {
  let scale: OnboardingRuler.Scale
  let seed: Int
  let haptics: Bool
  let label: String
  let readout: String
  let onIndex: (Int) -> Void

  static let tickW: CGFloat = 4
  static let height: CGFloat = 96
  @State private var position = ScrollPosition(edge: .leading)
  @State private var offset: CGFloat = 0
  @State private var shown: Int?
  @State private var placed = false

  var body: some View {
    // Đọc ở đây, không trong `Canvas`: hàm vẽ chạy ngoài lượt dựng nên không
    // được theo dõi — thước sẽ không vẽ lại khi cuộn.
    let at = offset
    GeometryReader { geo in
      let pad = (geo.size.width - Self.tickW) / 2
      ZStack {
        Canvas { ctx, size in draw(ctx, size: size, pad: pad, offset: at) }
        ScrollView(.horizontal, showsIndicators: false) {
          Color.clear
            .frame(width: pad * 2 + CGFloat(scale.count) * Self.tickW, height: Self.height)
            .contentShape(Rectangle())
        }
        .scrollPosition($position)
        .onScrollPhaseChange { _, phase in
          // Ngón tay chạm vào thước: từ đây mọi vạch là lựa chọn của người dùng.
          if phase == .interacting { placed = true }
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in
          offset = x
          report(Int((x / Self.tickW).rounded()))
        }
        Rectangle()
          .fill(DS.Color.foreground.swiftUI)
          .frame(width: 2, height: 64)
          .allowsHitTesting(false)
      }
    }
    .frame(height: Self.height)
    .dsHaptic(.selection, trigger: haptics ? shown : nil)
    .onAppear {
      position.scrollTo(x: CGFloat(seed) * Self.tickW)
      offset = CGFloat(seed) * Self.tickW
      // RN ghi ở lượt cuộn của cú `scrollTo` mở màn: số lưu về vạch của thang này.
      shown = seed
      onIndex(seed)
    }
    .accessibilityElement()
    .accessibilityLabel(Text(label))
    .accessibilityValue(Text(verbatim: readout))
    .accessibilityAdjustableAction { dir in
      let now = shown ?? seed
      let next = max(0, min(scale.count - 1, now + (dir == .increment ? 10 : -10)))
      position.scrollTo(x: CGFloat(next) * Self.tickW)
      offset = CGFloat(next) * Self.tickW
      placed = true
      shown = next
      onIndex(next)
    }
  }

  /// Lượt cuộn trước khi thước tới hạt giống (khung đầu, offset 0) không phải
  /// một lựa chọn của người dùng: bỏ qua cho tới khi thước đứng đúng hạt giống
  /// hoặc ngón tay đã chạm vào nó.
  private func report(_ raw: Int) {
    let i = max(0, min(scale.count - 1, raw))
    if !placed {
      guard i == seed else { return }
      placed = true
    }
    guard i != shown else { return }
    shown = i
    onIndex(i)
  }

  private func draw(_ ctx: GraphicsContext, size: CGSize, pad: CGFloat, offset: CGFloat) {
    let first = max(0, Int(((offset - pad) / Self.tickW).rounded(.down)) - 1)
    let last = min(scale.count - 1, Int(((offset + size.width - pad) / Self.tickW).rounded(.up)) + 1)
    guard first <= last else { return }
    let ink = DS.Color.mutedForeground.swiftUI
    for i in first...last {
      let x = pad + CGFloat(i) * Self.tickW - offset + Self.tickW / 2
      let major = (scale.min10 + i) % 10 == 0
      let h: CGFloat = major ? 50 : 28
      let rect = CGRect(x: x - 1, y: (size.height - h) / 2, width: 2, height: h)
      ctx.fill(Path(rect), with: .color(major ? ink : ink.opacity(0.45)))
    }
  }
}

// MARK: - Mảnh dùng chung

/// Câu hỏi + lý do hỏi (`Ask`).
private struct Ask: View {
  let q: String
  let why: String

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      Text(q)
        .font(DS.TextStyle.largeTitle)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .accessibilityAddTraits(.isHeader)
      Text(why)
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Hàng nút chọn tự xuống dòng (câu "nếu… thì…" dài hơn tên ngày).
private struct FlowPills<Item: Hashable>: View {
  let items: [Item]
  let label: (Item) -> String
  let selected: (Item) -> Bool
  let pick: (Item) -> Void

  var body: some View {
    // Viên rộng theo chữ, tự xuống dòng (22/12). Trước đó không vừa một hàng là mỗi viên chiếm trọn một
    // hàng: năm mốc giờ ăn nửa màn, câu "Nếu hôm đó bận" chui xuống dưới nút.
    FlowRows(spacing: DS.Spacing.xs, centered: false) { pills }
  }

  @ViewBuilder private var pills: some View {
    ForEach(items, id: \.self) { i in
      ChoiceChip(title: label(i), on: selected(i), tint: WorkoutsHomeView.accent) { pick(i) }
    }
  }
}

private struct Eyebrow: View {
  let text: String

  var body: some View {
    Text(text.uppercased())
      .font(DS.TextStyle.caption)
      .tracking(1.2)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }
}

private struct FieldError: View {
  let text: String

  var body: some View {
    Text(text)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.destructive.swiftUI)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
  }
}

// MARK: - Mảnh của onboarding

/// A goal as one of the app's cards: its own drawing (`GoalMark`), the name and one line below.
///
/// Thẻ mục tiêu: hình riêng, tên, một dòng; chọn thì viền màu nhấn và dấu tick.
private struct GoalCard: View {
  let goal: String
  let label: String
  let desc: String
  let selected: Bool
  let action: () -> Void

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
    Button(action: action) {
      VStack(alignment: .leading, spacing: 2) {
        GoalMark(goal: goal, selected: selected).padding(.bottom, DS.Spacing.md)
        HStack(spacing: 6) {
          Text(label).font(DS.TextStyle.headline).foregroundStyle(DS.Color.foreground.swiftUI)
          Spacer(minLength: 0)
          if selected {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(WorkoutsHomeView.accent).accessibilityHidden(true)
          }
        }
        Text(desc)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      .multilineTextAlignment(.leading)
      .padding(DS.Spacing.md)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .dsCard()
      .overlay { if selected { shape.strokeBorder(WorkoutsHomeView.accent, lineWidth: 2) } }
      .contentShape(shape)
    }
    .buttonStyle(TodayPressStyle(scale: 0.97))
    .accessibilityLabel(Text(verbatim: "\(label). \(desc)"))
    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
  }
}

/// Ngày tập: vòng tròn như dải tuần của app, chọn thì đặc màu nhấn.
private struct DayDot: View {
  let text: String
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(verbatim: text)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(selected ? .white : DS.Color.foreground.swiftUI)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: 42, height: 42)
        .background(selected ? WorkoutsHomeView.accent : DS.Color.card.swiftUI, in: .circle)
        .overlay { Circle().strokeBorder(selected ? .clear : DS.Color.border.swiftUI, lineWidth: 1) }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityLabel(Text(verbatim: text))
    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
  }
}

/// Buổi đầu tiên, như thẻ buổi tập của app.
private struct FirstSessionCard: View {
  let name: String
  let minutes: Int
  let pose: String

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
    VStack(alignment: .leading, spacing: 4) {
      Spacer(minLength: 0)
      Text(String(localized: "onboarding.ready.first \(name) \(minutes)"))
        .font(DS.TextStyle.title)
        .foregroundStyle(DS.Color.foreground.swiftUI)
      Text(String(localized: "onboarding.ready.firstWhy"))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, minHeight: 168, alignment: .bottomLeading)
    .containerRelativeFrame(.horizontal, alignment: .leading) { w, _ in w * 0.52 }
    .padding(DS.Spacing.card)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(alignment: .bottomTrailing) { FocusArtView(image: pose, height: 190) }
    .background { AmbientLight(reach: 200) }
    .clipShape(shape)
    .dsCard()
    .accessibilityElement(children: .combine)
  }
}

private struct GlassDivider: View {
  var body: some View {
    Rectangle().fill(DS.Color.border.swiftUI).frame(height: 0.5).padding(.leading, DS.Spacing.md)
  }
}

/// Hàng của màn Về bạn: nhãn trái, giá trị phải ("Chọn" khi chưa có), mũi tên.
private struct AboutRow: View {
  let symbol: String
  let label: String
  let value: String?

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      IconTile(symbol, tint: WorkoutsHomeView.accent)
      Text(label).foregroundStyle(DS.Color.foreground.swiftUI)
      Spacer()
      Text(value ?? String(localized: "onb2.about.choose"))
        .foregroundStyle(value == nil ? WorkoutsHomeView.accent : DS.Color.mutedForeground.swiftUI)
      Image(systemName: "chevron.up.chevron.down")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
    }
    .font(DS.TextStyle.body)
    .padding(.horizontal, DS.Spacing.md)
    .frame(minHeight: 52)
    .contentShape(Rectangle())
  }
}

private struct RulerPick: Identifiable {
  let quantity: OnboardingRuler.Quantity
  var id: String { quantity == .height ? "height" : "weight" }
}

/// Ngày sinh bằng bánh xe (22/12): lịch tháng của bộ chọn gọn phải lật từng năm. Chỉ "OK" mới ghi.
private struct DobSheet: View {
  let flow: OnboardingController
  @State private var date: Date
  @Environment(\.dismiss) private var dismiss

  init(flow: OnboardingController) {
    self.flow = flow
    _date = State(initialValue: OnboardingStepsView.date(flow.draft.dob))
  }

  var body: some View {
    NavigationStack {
      DatePicker(String(localized: "onb2.about.dob"), selection: $date, in: ...Date(), displayedComponents: .date)
        .datePickerStyle(.wheel)
        .labelsHidden()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(String(localized: "onb2.about.dob"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button(String(localized: "common.ok")) {
              flow.setDob(OnboardingStepsView.localDate(date))
              dismiss()
            }
          }
        }
    }
    .oneSheetHeight(.medium)
    .halfSheet()
    .presentationBackground(DS.Color.background.swiftUI)
  }
}

/// Thước chiều cao / cân nặng cũ trong một tấm của màn Về bạn.
///
/// Cao đúng nội dung (22/12): nửa màn của iPhone SE hay màn ngoài iPhone Duo chỉ chừng 335 điểm, thước bị cắt ngang và
/// mất dòng "Kéo để chỉnh". Chữ lớn hơn chỗ có thì cuộn.
private struct RulerSheet: View {
  let flow: OnboardingController
  let quantity: OnboardingRuler.Quantity
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Chiều cao thước và thanh trên, đo lúc dựng; 0 = chưa đo.
  @State private var content: CGFloat = 0
  @State private var bar: CGFloat = 0

  private var height: PresentationDetent {
    if typeSize.isAccessibilitySize { return .large }
    return content > 0 ? .height(content + bar) : .medium
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        RulerScreen(flow: flow, quantity: quantity)
          .id("\(quantity == .height ? flow.heightUnit : flow.weightUnit)")
          .padding(.horizontal, DS.Spacing.lg)
          .padding(.top, DS.Spacing.md)
          .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { content = $0 }
      }
      .scrollBounceBehavior(.basedOnSize)
      .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top.rounded(.up) } action: { bar = $0 }
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(String(localized: "common.ok")) {
            // Giữ nguyên vạch đang đứng cũng là một câu trả lời.
            flow.commitRuler(quantity, index: flow.rulerIndex(quantity))
            dismiss()
          }
        }
      }
    }
    .oneSheetHeight(height)
    .halfSheet(height: content > 0 ? content + bar : SheetSize.half.height)
    .presentationBackground(DS.Color.background.swiftUI)
  }
}


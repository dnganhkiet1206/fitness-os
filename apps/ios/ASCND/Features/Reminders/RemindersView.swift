import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn Nhắc nhở (#527 1.10) — `app/reminders.tsx` + `useReminders` @ fac9ac2.
/// Luật (lưu, xin quyền, dựng và đặt lịch, giờ thông minh một lần) nằm ở
/// `ReminderCenter`; màn chỉ đọc và gọi nó.
///
/// RN behavior (giữ nguyên):
/// - nước: bật / tắt, nhịp 1–4 giờ; thưởng thử thách: chỉ bật / tắt (không có
///   giờ — nó bắn theo hạn nhận thưởng);
/// - bảy lời nhắc có giờ, đúng thứ tự RN; giờ chỉ hiện khi đang bật;
/// - quyền: bật cái đầu tiên mới xin; đã từ chối mà có cái bật → dải vàng chỉ
///   đường sang Cài đặt iOS;
/// - "Koa để ý": chỉ từ giờ ngủ / dậy người dùng ĐÃ TỰ LƯU, chỉ khi lời nhắc
///   đang bật và lệch ≥ 20 phút; một chạm mới dời, không tự dời;
/// - giờ suy từ hồ sơ áp MỘT lần cho mỗi tài khoản khi hồ sơ đã nạp.
///
/// - "Koa để ý" cho Tập (#527 A-NEXT-7 · S3): giờ người này THẬT SỰ hay xong
///   nhiệm vụ tập (`habitFor('workout')` = `HabitHours.habit(.workout, userId:)`,
///   sáu lần quan sát + đủ tập trung), gợi ý sớm hơn một giờ; chưa có thói quen
///   thì dòng im lặng.
struct RemindersView: View {
  @Environment(AppServices.self) private var services
  @State private var profile: Profile?
  @State private var workoutHour: Double?
  @AppStorage(RestEndNotifier.prefKey) private var restAlert = true
  @State private var denied = false
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  private var center: ReminderCenter { services.reminders }

  static let waterIntervals: [Double] = [1, 2, 3, 4]

  var body: some View {
    PaperList {
      if center.needsPermissionHint || (restAlert && denied) {
        Section {
          RowTitle(
            title: String(localized: "reminders.denied"), subtitle: String(localized: "reminders.denied.body"),
            systemImage: "bell.slash.fill", color: DS.Color.readinessYellow)
          Button {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
          } label: {
            HStack {
              Text("photos.camera.settings").foregroundStyle(DS.Color.foreground.swiftUI)
              Spacer()
              Image(systemName: "arrow.up.forward.app")
                .font(.footnote)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .accessibilityHidden(true)
            }
            .rowTap()
          }
          .accessibilityIdentifier("reminders.openSettings")
        }
      }

      // 23/12: bốn nhóm theo việc, như thứ tự tab Tiến bộ. Trước là mười thẻ rời, hai lời nhắc về buổi tập nằm cách nhau.
      Section(String(localized: "ps.g.training")) {
        // Bỏ nhắc "giữ chuỗi" và "thưởng sắp hết hạn" (Koa Ecosystem V2, 02/11): không nhắc bằng sợ mất.
        // Koa đợt 2: một lời nhắc mỗi ngày có buổi trong lịch, đúng giờ quen tập.
        Toggle(isOn: binding(.koaTraining)) {
          RowTitle(
            title: String(localized: "reminders.koaTraining.title"),
            subtitle: String(localized: "reminders.koaTraining.desc"),
            systemImage: "dumbbell.fill", color: DS.Color.metricRose)
        }
        timedBlock(.workout)
        cueRows
        Toggle(isOn: $restAlert) {
          RowTitle(
            title: String(localized: "reminders.restEnd.title"), subtitle: String(localized: "reminders.restEnd.desc"),
            systemImage: "timer", color: DS.Color.metricRose)
        }
        .accessibilityIdentifier("reminders.restEnd")
      }
      Section(String(localized: "ps.g.nutrition")) {
        timedBlock(.meal)
        waterRows
        timedBlock(.supplements)
      }
      Section(String(localized: "ps.g.sleep")) {
        timedBlock(.bedtime)
        timedBlock(.sleepLog)
      }
      Section(String(localized: "ps.g.body")) {
        timedBlock(.weighIn)
        timedBlock(.biometrics)
      }
    }
    .toggleStyle(InkAccentSwitch())
    .navigationTitle(Text(String(localized: "reminders.title")))
    .ascndPage()
    .dsHaptic(.selection, trigger: center.prefs)
    // Không kéo để làm mới (Kiệt 01/11): cài đặt nhắc nằm trên máy, không có gì để tải lại.
    .loadTask { await load() }
    // Vừa từ Cài đặt của máy quay lại: đọc lại quyền ngay.
    .task(id: scenePhase) {
      guard scenePhase == .active else { return }
      denied = await RestEndNotifier.denied()
      await center.resumeIfAllowed()
    }
  }

  /// Koa đang nhắc khoá này theo giờ quen (đợt 2B): bật, còn giờ mặc định, có thói quen.
  private func koaHabit(_ key: ReminderKey) -> ReminderClock? {
    let row = center.prefs[timed: key]
    guard row.enabled, row.clock == ReminderPrefs.defaults[timed: key].clock,
      let userId = services.session.session?.userId
    else { return nil }
    return KoaReminderHabit.times(services.habitHours, userId: userId, profile: profile)[key]
  }

  // MARK: - Hàng

  @ViewBuilder private var waterRows: some View {
    Toggle(isOn: binding(.water)) {
      RowTitle(title: String(localized: "reminders.water"), systemImage: "drop.fill", color: DS.Color.metricCyan)
    }
    if center.prefs.water.enabled {
      Picker(selection: Binding(
        get: { center.prefs.water.everyHours },
        set: { n in Task { await center.setWaterInterval(n) } }
      )) {
        ForEach(Self.waterIntervals, id: \.self) { n in
          Text(String(localized: "reminders.everyHours \(Int(n))")).tag(n)
        }
      } label: {
        Text(String(localized: "reminders.water"))
      }
      .pickerStyle(.segmented)
      .frame(minHeight: 44)
    }
  }

  /// "Mình sẽ tập sau khi…": mốc trong ngày kéo theo buổi tập, và giờ của mốc ấy.
  @ViewBuilder private var cueRows: some View {
    if let userId = services.session.session?.userId {
        AdaptiveRow {
          RowTitle(
            title: String(localized: "cue.after.q"), subtitle: String(localized: "cue.desc"),
            systemImage: "figure.strengthtraining.traditional", color: DS.Color.metricRose)
            .frame(maxWidth: .infinity, alignment: .leading)
          Picker(selection: Binding(
            get: { services.trainingCue(userId: userId)?.anchor },
            set: { a in
              services.setTrainingCue(a.map { TrainingCue(anchor: $0, busy: services.trainingCue(userId: userId)?.busy) }, userId: userId)
            })
          ) {
            Text("cue.none").tag(TrainingCue.Anchor?.none)
            ForEach(TrainingCue.Anchor.allCases, id: \.self) { a in
              Text(verbatim: a.label).tag(Optional(a))
            }
          } label: {
            Text("cue.after.q")
          }
          .labelsHidden()
          .fixedSize()
        }
        .accessibilityIdentifier("reminders.cue")
        if var cue = services.trainingCue(userId: userId) {
          DatePicker(
            String(localized: "cue.time"),
            selection: Binding(
              get: { Calendar.current.date(from: DateComponents(hour: cue.clock.hour, minute: cue.clock.minute)) ?? .now },
              set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                cue.clock = ReminderClock(hour: c.hour ?? 18, minute: c.minute ?? 0)
                services.setTrainingCue(cue, userId: userId)
              }),
            displayedComponents: .hourAndMinute)
          Picker(String(localized: "cue.busy.q"), selection: Binding(
            get: { cue.busy },
            set: { b in
              cue.busy = b
              services.setTrainingCue(cue, userId: userId)
            })
          ) {
            Text("cue.none").tag(TrainingCue.Busy?.none)
            ForEach(TrainingCue.Busy.allCases, id: \.self) { b in
              Text(verbatim: b.label).tag(Optional(b))
            }
          }
        }
    }
  }

  /// Một lời nhắc có giờ và những dòng đi kèm: giờ bữa thêm, giờ quen Koa đang dùng, gợi ý dời giờ.
  @ViewBuilder private func timedBlock(_ key: ReminderKey) -> some View {
    timedRow(key)
    if key == .meal, center.prefs.meal.enabled { mealTimes }
    if let habit = koaHabit(key) {
      Text(String(localized: "reminders.koa.habit \(ClockText.text(habit))"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    if let offer = ReminderTiming.offer(key, prefs: center.prefs, known: known), let source = Self.source(key, known) {
      offerRow(key, offer: offer, source: source)
    }
  }

  private func timedRow(_ key: ReminderKey) -> some View {
    let row = center.prefs[timed: key]
    return HStack(spacing: DS.Spacing.sm) {
      RowTitle(title: Self.title(key), systemImage: Self.symbol(key), color: Self.tint(key))
      Spacer(minLength: DS.Spacing.xs)
      if row.enabled {
        DatePicker(
          Self.title(key),
          selection: Binding(
            get: { Self.date(hour: row.hour, minute: row.minute) },
            set: { d in
              let c = Calendar.current.dateComponents([.hour, .minute], from: d)
              Task { await center.setTime(key, hour: c.hour ?? row.hour, minute: c.minute ?? row.minute) }
            }),
          displayedComponents: .hourAndMinute
        )
        .labelsHidden()
      }
      Toggle(Self.title(key), isOn: binding(key))
        .labelsHidden()
    }
  }

  /// Giờ bữa thêm (Kiệt 01/11: một ngày có nhiều bữa): mỗi giờ một hàng, xoá bằng nút
  /// trừ hay vuốt; "Thêm giờ nhắc" tới tối đa `maxMealTimes` giờ mỗi ngày.
  @ViewBuilder private var mealTimes: some View {
    ForEach(Array(center.prefs.mealExtra.enumerated()), id: \.offset) { i, c in
      HStack(spacing: DS.Spacing.sm) {
        Button {
          Task { await center.removeMealTime(at: i) }
        } label: {
          Image(systemName: "minus.circle.fill")
            .font(.system(size: 20))
            .foregroundStyle(DS.Color.destructive.swiftUI)
        }
        .buttonStyle(TapTargetStyle())
        .accessibilityLabel(Text(String(localized: "reminders.meal.remove \(ClockText.text(c))")))
        Text(String(localized: "reminders.meal.slot \(i + 2)"))
        Spacer(minLength: DS.Spacing.xs)
        DatePicker(
          String(localized: "reminders.meal.slot \(i + 2)"),
          selection: Binding(
            get: { Self.date(hour: c.hour, minute: c.minute) },
            set: { d in
              let x = Calendar.current.dateComponents([.hour, .minute], from: d)
              Task { await center.setMealTime(at: i, hour: x.hour ?? c.hour, minute: x.minute ?? c.minute) }
            }),
          displayedComponents: .hourAndMinute
        )
        .labelsHidden()
      }
      .rowTap()
    }
    .onDelete { set in
      if let i = set.first { Task { await center.removeMealTime(at: i) } }
    }
    if center.prefs.mealExtra.count < ReminderPrefs.maxMealTimes - 1 {
      Button {
        Task { await center.addMealTime() }
      } label: {
        HStack(spacing: DS.Spacing.sm) {
          IconTile("plus", tint: DS.Color.metricOrangeGraphic.swiftUI)
          Text(String(localized: "reminders.meal.add")).foregroundStyle(DS.Color.metricOrange.swiftUI)
        }
      }
      .rowTap()
      .accessibilityIdentifier("reminders.meal.add")
    }
  }

  /// "Koa để ý: bạn dậy lúc 06:15" + nút "Nhắc lúc 6:30" — một gợi ý, không phải
  /// một cài đặt thứ hai: một chạm mới dời giờ.
  private func offerRow(_ key: ReminderKey, offer: ReminderClock, source: String) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      Text(String(localized: "reminders.smart.from \(source)"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .lineLimit(2)
      Spacer(minLength: DS.Spacing.xs)
      Button(String(localized: "reminders.smart.move \(ClockText.text(offer))")) {
        Task { await center.setTime(key, hour: offer.hour, minute: offer.minute) }
      }
      .font(DS.TextStyle.caption.weight(.bold))
      .buttonStyle(.dsPillSecondary)
      .rowTap()
    }
  }

  // MARK: - Dữ liệu

  private func binding(_ key: ReminderKey) -> Binding<Bool> {
    Binding(get: { center.prefs.isEnabled(key) }, set: { on in
      Task { await center.setEnabled(key, on) }
      // nhiệm vụ khám phá "bật lời nhắc" (#527 phần 4)
      if on { services.exploreDone(.reminder) }
    })
  }

  /// Quyền đọc lại mỗi lần mở màn; hồ sơ: bản nhớ rồi server. Giờ suy từ hồ sơ
  /// chỉ áp khi hồ sơ đã nạp (`loaded && profile`), và chốt một lần.
  private func load() async {
    await center.refreshPermission()
    guard let userId = services.session.session?.userId else { return }
    // Không chờ hồ sơ: RN tính `known.workoutHour` mỗi lần vẽ, độc lập với hồ sơ.
    workoutHour = services.habitHours.habit(.workout, userId: userId)?.hour
    let book = services.makeProfileBook(userId: userId)
    await book.load()
    apply(book.profile)
    await book.refresh()
    apply(book.profile)
    if let p = book.profile { await center.applySmartTiming(ReminderCenter.SleepSchedule(profile: p)) }
  }

  private func apply(_ profile: Profile?) {
    if let profile { self.profile = profile }
  }

  /// `known` của màn RN: giờ ngủ / dậy người dùng tự lưu + giờ hay tập.
  private var known: ReminderTiming.Known { ReminderTiming.Known(profile: profile, workoutHour: workoutHour) }

  /// `SOURCE` của màn RN: điều Koa đã để ý, hoặc `nil` khi không có gì để nói.
  static func source(_ key: ReminderKey, _ known: ReminderTiming.Known) -> String? {
    switch key {
    case .bedtime:
      ReminderTiming.Known.clockText(known.bedtime).map { String(localized: "reminders.smart.bedtime \(ClockText.text(stored: $0))") }
    case .weighIn, .sleepLog:
      ReminderTiming.Known.clockText(known.waketime).map { String(localized: "reminders.smart.wake \(ClockText.text(stored: $0))") }
    case .workout:
      ReminderTiming.workoutHabitClock(known.workoutHour).map {
        String(localized: "reminders.smart.workout \(ClockText.text($0))")
      }
    default: nil
    }
  }

  static func date(hour: Int, minute: Int) -> Date {
    Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
  }

  static func title(_ key: ReminderKey) -> String {
    switch key {
    case .meal: String(localized: "reminders.meal")
    case .supplements: String(localized: "reminders.supplements")
    case .workout: String(localized: "reminders.workout")
    case .weighIn: String(localized: "reminders.weighIn")
    case .biometrics: String(localized: "reminders.biometrics")
    case .sleepLog: String(localized: "reminders.sleepLog")
    case .bedtime: String(localized: "reminders.bedtime")
    case .water: String(localized: "reminders.water")
    case .challengeClaim: String(localized: "reminders.claim.title")
    case .streak: String(localized: "reminders.streak.title")
    case .koaTraining: String(localized: "reminders.koaTraining.title")
    }
  }

  static func symbol(_ key: ReminderKey) -> String {
    switch key {
    case .meal: "fork.knife"
    case .supplements: "pills"
    case .workout: "dumbbell"
    case .weighIn: "scalemass"
    case .biometrics: "waveform.path.ecg"
    case .sleepLog: "sunrise"
    case .bedtime: "moon"
    case .water: "drop.fill"
    case .challengeClaim: "trophy"
    case .streak: "flame.fill"
    case .koaTraining: "dumbbell.fill"
    }
  }

  static func tint(_ key: ReminderKey) -> DSColor {
    switch key {
    case .meal, .challengeClaim, .streak: DS.Color.metricOrangeGraphic
    case .supplements: DS.Color.metricPurple
    case .workout, .koaTraining: DS.Color.metricRose
    case .sleepLog, .bedtime: DS.Color.metricPurple
    // Cân = xám thép, nước = màu ống nước ở Hôm nay (14/10).
    case .weighIn: DS.Color.metricSteel
    case .water: DS.Color.metricCyan
    case .biometrics: DS.Color.readinessRed
    }
  }
}

/// Tiêu đề một hàng: ô biểu tượng tròn + tên (+ dòng phụ).
private struct RowTitle: View {
  let title: String
  var subtitle: String?
  let systemImage: String
  let color: DSColor

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      IconTile(systemImage, tint: color.swiftUI)
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        if let subtitle {
          Text(subtitle)
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
    }
  }
}

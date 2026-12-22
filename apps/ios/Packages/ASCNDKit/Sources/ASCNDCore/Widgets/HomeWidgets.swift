public import Foundation

/// Data for the two home-screen widgets (today's workout, streak / readiness).
///
/// Hai widget màn hình chính — `TodayWorkoutWidget`, `StreakReadinessWidget`
/// và `usePushWidgetData` (`use-fitness-data.ts`) của RN.
///
/// Hợp đồng dữ liệu GIỮ NGUYÊN RN: cùng App Group, cùng khoá, cùng tên trường
/// JSON — app nào ghi thì widget nào cũng đọc được, cập nhật đè từ bản RN không
/// để lại dữ liệu lạ. Payload dựng ở app (app biết ngôn ngữ), widget chỉ vẽ.
public struct TodayWorkoutWidgetData: Codable, Sendable, Hashable {
  public var workoutName: String
  public var statusText: String
  public var nextExerciseName: String?
  public var completedExercises: Int
  public var totalExercises: Int
  /// Phút ước tính của buổi ĐÃ LÊN LỊCH mà chưa tập (20/10, Kiệt); khác `nil` ⇔
  /// trạng thái "có lịch, chưa bắt đầu". Trường mới, tuỳ chọn: payload của RN /
  /// bản cũ không có nó vẫn đọc được.
  public var plannedMinutes: Int?
  /// Tên buổi ngày mai, cho ngày không có buổi ("Mai · Ngực & Vai"); `nil` = mai
  /// cũng chưa có lịch.
  public var tomorrow: String?
  /// Ngày của số liệu (`YYYY-MM-DD`); `nil` = payload cũ. Khác hôm nay thì widget không được nói "hôm nay".
  public var day: String?

  public init(
    workoutName: String, statusText: String, nextExerciseName: String? = nil, completedExercises: Int,
    totalExercises: Int, plannedMinutes: Int? = nil, tomorrow: String? = nil, day: String? = nil
  ) {
    self.workoutName = workoutName
    self.statusText = statusText
    self.nextExerciseName = nextExerciseName
    self.completedExercises = completedExercises
    self.totalExercises = totalExercises
    self.plannedMinutes = plannedMinutes
    self.tomorrow = tomorrow
    self.day = day
  }
}

public struct StreakReadinessWidgetData: Codable, Sendable, Hashable {
  /// Dữ liệu cũ; widget không còn hiện chuỗi (Kiệt 27/10 — GĐ1 đã bỏ chuỗi khỏi Hôm nay).
  public var streakDays: Int
  /// 0–100; `nil` khi hôm nay chưa có điểm sẵn sàng.
  public var readinessScore: Int?
  public var statusText: String
  /// Tuần của Koa: ngày có buổi / buổi theo lịch tuần này. `nil` = chưa có lịch
  /// (hoặc dữ liệu cũ) — widget hiện "–".
  public var weekDone: Int?
  public var weekTarget: Int?
  /// Ngày của điểm sẵn sàng, và Thứ Hai của tuần đang đếm (`YYYY-MM-DD`); `nil` = payload cũ.
  public var day: String?
  public var weekStart: String?
  /// Câu "chưa có điểm hôm nay" theo ngôn ngữ của app, để widget dùng khi đã sang ngày khác.
  public var noScoreText: String?

  public init(
    streakDays: Int, readinessScore: Int?, statusText: String, weekDone: Int? = nil, weekTarget: Int? = nil,
    day: String? = nil, weekStart: String? = nil
  ) {
    self.day = day
    self.weekStart = weekStart
    self.streakDays = streakDays
    self.readinessScore = readinessScore
    self.statusText = statusText
    self.weekDone = weekDone
    self.weekTarget = weekTarget
  }

  /// Làm mới lúc app chạy nền thì chưa ai dựng Tuần của Koa: giữ số đã biết của cùng tuần; sang tuần mới thì bắt đầu
  /// lại từ 0 với cùng đích. Trước 22/12 số "3/4" biến thành "–" mỗi lần Apple Health đánh thức app.
  public mutating func keepWeek(from old: StreakReadinessWidgetData?, today: LocalDate) {
    guard weekTarget == nil, let old, let target = old.weekTarget, let start = old.weekStart else { return }
    let now = today.weekStart.description
    guard start <= now else { return }
    weekDone = start == now ? old.weekDone : 0
    weekTarget = target
    weekStart = now
  }

  /// "3/6" của Tuần của Koa, `nil` khi chưa có lịch.
  public var weekText: String? {
    guard let weekDone, let weekTarget, weekTarget > 0 else { return nil }
    return "\(min(weekDone, weekTarget))/\(weekTarget)"
  }
}

public enum HomeWidgets {
  /// Chữ app dịch sẵn cho payload (RN `nCxWidgetDone` / `RestDay` / `NoWorkout`).
  public struct Copy: Sendable {
    public let done: String
    public let restDay: String
    public let noWorkout: String
    /// Tên buổi khi `template_name` trống (RN: `'Workout'`).
    public let untitled: String
    /// Chưa chấm được điểm hôm nay (19/10 — trước dùng nhầm "Chưa có buổi tập").
    public let noScore: String
    /// Buổi có trong lịch, chưa bắt đầu (20/10).
    public let notStarted: String
    public init(
      done: String, restDay: String, noWorkout: String, untitled: String, noScore: String? = nil,
      notStarted: String? = nil
    ) {
      self.done = done
      self.restDay = restDay
      self.noWorkout = noWorkout
      self.untitled = untitled
      self.noScore = noScore ?? noWorkout
      self.notStarted = notStarted ?? noWorkout
    }
  }

  /// Payload "Buổi tập hôm nay" từ các buổi của hôm nay (mới trước): buổi mới
  /// nhất, đếm BÀI khác nhau (không đếm hàng set — RN: "12/12" luôn đầy).
  ///
  /// Chưa có buổi nào hôm nay (20/10, Kiệt): lịch có buổi mà chưa tập thì widget
  /// nói buổi ấy ("Tập Tay trước · 0/3 · chưa bắt đầu") chứ không nói "Ngày nghỉ";
  /// ngày không có buổi thì kèm buổi ngày mai nếu đã có lịch.
  public static func todayWorkout(
    sessions: [JSONValue], copy: Copy, plan: TodayPlan? = nil, tomorrow: TodayPlan? = nil, planStatus: String? = nil
  ) -> TodayWorkoutWidgetData {
    guard let latest = sessions.first else {
      if let plan, plan.status == .todo, let t = plan.template, !t.exercises.isEmpty {
        return TodayWorkoutWidgetData(
          // Câu của Daily Plan (GĐ1) khi có — widget nói cùng điều với Today.
          workoutName: t.name.isEmpty ? copy.untitled : t.name, statusText: planStatus ?? copy.notStarted,
          nextExerciseName: t.exercises.first?.exerciseName, completedExercises: 0, totalExercises: t.exercises.count,
          plannedMinutes: TemplateDraft.estimatedMinutes(t.exercises.map { ($0.sets, $0.reps, $0.restSeconds) }))
      }
      let next = tomorrow?.template.map { $0.name.isEmpty ? copy.untitled : $0.name }
      return TodayWorkoutWidgetData(
        workoutName: copy.restDay, statusText: copy.noWorkout, completedExercises: 0, totalExercises: 0,
        tomorrow: next)
    }
    var names = Set<String>()
    if case .array(let sets)? = latest["sets"] {
      for s in sets {
        // `String(s?.exerciseName ?? '').trim().toLowerCase()`, bỏ chuỗi rỗng.
        let raw = s["exerciseName"]
        let text: String =
          switch raw {
          case nil, .null?: ""
          default: DailyLog.jsString(raw)
          }
        let key = RepEntry.trimJS(text).lowercased()
        if !key.isEmpty { names.insert(key) }
      }
    }
    // `latest.template_name || 'Workout'`: rỗng / null đều là "Workout".
    let name = latest["template_name"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? copy.untitled
    return TodayWorkoutWidgetData(
      workoutName: name, statusText: copy.done, completedExercises: names.count, totalExercises: names.count)
  }

  /// Payload "Chuỗi + Sẵn sàng": điểm của hàng `daily_logs` hôm nay (làm tròn),
  /// chữ trạng thái "N/100" hoặc "chưa có buổi tập".
  ///
  /// `hasRecovery == false` (điểm chỉ dựa vào tải tập): như mọi màn trong app —
  /// không hiện số (19/10: widget màn hình chính từng hiện "80").
  public static func streakReadiness(
    streak: Int, readinessScore: JSONValue?, hasRecovery: Bool = true, copy: Copy,
    week: (done: Int, target: Int)? = nil
  ) -> StreakReadinessWidgetData {
    let present = JS.present(readinessScore)
    let score = present ? JS.number(readinessScore) : .nan
    guard present, score.isFinite, hasRecovery else {
      // `readiness !== undefined`: NaN vẫn "có" ở RN, ra "NaN/100" — một hàng
      // hỏng không bao giờ đáng hiện; coi như chưa có điểm.
      return StreakReadinessWidgetData(
        streakDays: streak, readinessScore: nil, statusText: copy.noScore, weekDone: week?.done,
        weekTarget: week?.target)
    }
    let r = Int(JS.round(score))
    return StreakReadinessWidgetData(
      streakDays: streak, readinessScore: r, statusText: "\(r)/100", weekDone: week?.done, weekTarget: week?.target)
  }
}

/// Koa widget data for the home / lock screen (a static pose, since widgets cannot run Koa's animated
/// renderer).
///
/// Widget Koa (#527, đợt 2C): Koa của Hôm nay trên màn hình chính / màn khoá.
///
/// Widget không chạy được bộ vẽ Canvas của Koa (hoạt ảnh, bộ nhớ), nên app vẽ sẵn
/// hai ảnh tĩnh vào App Group (`koaImage` / `nightImage`) và ghi phần chữ ở đây —
/// câu của Koa đã ở ngôn ngữ của app, CÙNG câu với Hôm nay (một Koa, một bộ não).
public struct KoaWidgetData: Codable, Sendable, Hashable {
  enum CodingKeys: String, CodingKey {
    case day, line, next, done, total, streak, nightLine, imageVersion, checks, nextQuest, waterTaps, short, level, gains
    case weekDone, weekTarget, sleep, askUntil, calmLine, calmShort, waterMl, waterTargetMl
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    day = try c.decode(String.self, forKey: .day)
    line = try c.decode(String.self, forKey: .line)
    next = try c.decodeIfPresent(String.self, forKey: .next)
    done = try c.decode(Int.self, forKey: .done)
    total = try c.decode(Int.self, forKey: .total)
    streak = try c.decode(Int.self, forKey: .streak)
    nightLine = try c.decode(String.self, forKey: .nightLine)
    imageVersion = try c.decode(Int.self, forKey: .imageVersion)
    checks = try c.decodeIfPresent([String].self, forKey: .checks) ?? []
    nextQuest = try c.decodeIfPresent(String.self, forKey: .nextQuest)
    waterTaps = try c.decodeIfPresent(Int.self, forKey: .waterTaps) ?? 0
    short = try c.decodeIfPresent(String.self, forKey: .short) ?? ""
    level = try c.decodeIfPresent(Int.self, forKey: .level) ?? 1
    gains = try c.decodeIfPresent(Int.self, forKey: .gains)
    sleep = try c.decodeIfPresent(KoaMood.SleepWindow.self, forKey: .sleep)
    weekDone = try c.decodeIfPresent(Int.self, forKey: .weekDone)
    weekTarget = try c.decodeIfPresent(Int.self, forKey: .weekTarget)
    askUntil = try c.decodeIfPresent(Int.self, forKey: .askUntil)
    calmLine = try c.decodeIfPresent(String.self, forKey: .calmLine)
    calmShort = try c.decodeIfPresent(String.self, forKey: .calmShort)
    waterMl = try c.decodeIfPresent(Int.self, forKey: .waterMl)
    waterTargetMl = try c.decodeIfPresent(Int.self, forKey: .waterTargetMl)
  }

  /// Ngày địa phương của dữ liệu (`YYYY-MM-DD`). Khác hôm nay → widget không nói
  /// tâm trạng cũ, chỉ mời mở app.
  public var day: String
  public var line: String
  /// Việc kế tiếp, đã dịch ("Ghi bữa ăn"); `nil` = không còn việc tới giờ.
  public var next: String?
  /// "Hôm nay của bạn · X/Y xong" — cùng con số với Hôm nay.
  public var done: Int
  public var total: Int
  /// Dữ liệu cũ; thẻ không còn hiện chuỗi (Kiệt 27/10).
  public var streak: Int
  /// Tuần của Koa (Kiệt 27/10: thay ô "Chuỗi"): ngày có buổi / buổi theo lịch.
  public var weekDone: Int?
  public var weekTarget: Int?

  /// "3/6", `nil` khi chưa có lịch.
  public var weekText: String? {
    guard let weekDone, let weekTarget, weekTarget > 0 else { return nil }
    return "\(min(weekDone, weekTarget))/\(weekTarget)"
  }
  /// Câu khi Koa đi ngủ, đã dịch.
  public var nightLine: String
  /// Phiên bản ảnh — widget đọc lại ảnh khi số này đổi.
  public var imageVersion: Int
  /// Bốn ống của "Hôm nay của bạn" theo thứ tự ngủ · bữa · nước · tập:
  /// `done` / `todo` / `rest` (`DayCheckIn.State`). Dữ liệu cũ không có → rỗng.
  public var checks: [String] = []
  /// Nhiệm vụ của việc kế tiếp (`MascotRules.Quest.rawValue`) — màu của nút.
  public var nextQuest: String?
  /// Cấp của Koa — dữ liệu cũ; thẻ không còn hiện (GĐ2).
  public var level = 1
  /// Gains của Koa (GĐ2: ô số của thẻ). `nil` = dữ liệu cũ, thẻ hiện "–".
  public var gains: Int?
  /// Câu rất ngắn cho cỡ nhỏ (≤ 5 chữ, đã dịch) — nhìn một giây là hiểu.
  public var short = ""
  /// Số ly vừa thêm từ widget từ lần app ghi gần nhất (để widget nói "+1 ly").
  public var waterTaps = 0
  /// Giờ ngủ của người dùng. Dữ liệu cũ không có → giờ mặc định.
  public var sleep: KoaMood.SleepWindow?
  /// Minute of `day` at which the workout ask ends (`KoaSchedule.askEnds`); `nil` = nothing timed. After it the widget
  /// shows `calmLine` / `calmShort` and no next step, like Koa inside the app.
  ///
  /// Quá phút này thì thôi "Tới giờ tập!", kể cả khi app không mở (22/12).
  public var askUntil: Int?
  public var calmLine: String?
  public var calmShort: String?
  /// Water logged so far and the day's goal, so a tap on the widget lights the water bar only when the goal is met.
  /// `nil` = written by an older app version.
  ///
  /// Nước đã uống / mục tiêu (22/12): trước đó một ly đầu tiên đã làm widget báo xong việc nước.
  public var waterMl: Int?
  public var waterTargetMl: Int?

  public init(
    day: String, line: String, next: String?, done: Int, total: Int, streak: Int, nightLine: String, imageVersion: Int,
    checks: [String] = [], nextQuest: String? = nil
  ) {
    self.checks = checks
    self.nextQuest = nextQuest
    self.day = day
    self.line = line
    self.next = next
    self.done = done
    self.total = total
    self.streak = streak
    self.nightLine = nightLine
    self.imageVersion = imageVersion
  }

  /// The data as it should read at `now`: the timed ask is dropped once its hour has passed.
  public func at(_ now: Date, calendar: Calendar) -> KoaWidgetData {
    let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
    guard let askUntil, day == String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!),
      c.hour! * 60 + c.minute! >= askUntil
    else { return self }
    var d = self
    d.line = calmLine ?? line
    d.short = calmShort ?? short
    d.next = nil
    d.nextQuest = nil
    return d
  }

  /// Widget nên hiện gì lúc `now`: dữ liệu cũ hơn hôm nay → `.stale`; trong giờ ngủ → `.night`;
  /// còn lại `.day`.
  public enum Phase: Sendable, Hashable { case stale, day, night }

  public func phase(now: Date, calendar: Calendar) -> Phase {
    let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
    let today = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    let asleep = (sleep ?? .standard).contains(hour: c.hour!, minute: c.minute ?? 0)
    // Qua nửa đêm Koa vẫn ngủ tới giờ dậy (21/12; trước cứ 0 giờ là widget "một ngày mới", Koa mở mắt).
    if today != day {
      let before = calendar.date(byAdding: .day, value: -1, to: now).map { calendar.dateComponents([.year, .month, .day], from: $0) }
      let yesterday = before.map { String(format: "%04d-%02d-%02d", $0.year!, $0.month!, $0.day!) }
      return asleep && yesterday == day ? .night : .stale
    }
    return asleep ? .night : .day
  }
}

/// Where the app writes and widgets read — App Group `UserDefaults`.
///
/// Nơi app ghi và widget đọc — UserDefaults của App Group, như
/// `WidgetDataStore` / `updateWidgetData` của RN.
public struct WidgetDataStore: Sendable {
  public static let appGroup = "group.com.ascnd.fitnessos"
  public static let todayWorkoutKey = "ascnd.widget.todayWorkout"
  public static let streakReadinessKey = "ascnd.widget.streakReadiness"
  public static let nextWorkoutKey = "ascnd.widget.nextWorkout"
  /// Ngôn ngữ chọn TRONG APP (`vi` / `en` / `es`) cho chữ của widget và Live
  /// Activity (#527 A-NEXT 4). Vắng = "Theo máy". Theo máy, không theo người:
  /// đăng xuất KHÔNG xoá (như `ascnd_lang` của RN nằm trong `DEVICE_KEYS`).
  public static let languageKey = "ascnd.widget.lang"
  public static let koaKey = "ascnd.widget.koa"
  /// Ảnh Koa (avatar của thẻ widget) vẽ sẵn trong App Group — ngày / đêm; thẻ
  /// luôn là kim loại tối nên chỉ dùng bản `dark`.
  public static func koaImageName(night: Bool, dark: Bool) -> String {
    "koa-widget-\(night ? "night" : "day")-\(dark ? "dark" : "light").png"
  }

  /// Ảnh Koa của Live Activity quãng nghỉ.
  public static func restImageName(_ koa: RestKoa) -> String { "koa-rest-\(koa.rawValue).png" }

  let suite: String

  public init(suite: String = WidgetDataStore.appGroup) {
    self.suite = suite
  }

  /// `nil` khi App Group chưa được cấp (máy dev chưa ký): mọi thao tác là no-op.
  var defaults: UserDefaults? { UserDefaults(suiteName: suite) }

  /// - Parameter next: buổi của ngày mai, để qua nửa đêm widget tự sang ngày mới mà không cần mở app.
  public func write(
    _ today: TodayWorkoutWidgetData, _ streak: StreakReadinessWidgetData, next: TodayWorkoutWidgetData? = nil
  ) {
    guard let d = defaults else { return }
    let e = JSONEncoder()
    if let a = try? e.encode(today) { d.set(a, forKey: Self.todayWorkoutKey) }
    if let b = try? e.encode(streak) { d.set(b, forKey: Self.streakReadinessKey) }
    if let next, let c = try? e.encode(next) { d.set(c, forKey: Self.nextWorkoutKey) } else { d.removeObject(forKey: Self.nextWorkoutKey) }
  }

  /// `nil` = "Theo máy": xoá khoá, widget theo ngôn ngữ máy.
  public func writeLanguage(_ code: String?) {
    guard let d = defaults else { return }
    if let code { d.set(code, forKey: Self.languageKey) } else { d.removeObject(forKey: Self.languageKey) }
  }

  public func language() -> String? { defaults?.string(forKey: Self.languageKey) }

  /// Locale cho `\.locale` của widget: `Text("widget.…")` tra theo nó.
  public var locale: Locale { language().map(Locale.init(identifier:)) ?? .autoupdatingCurrent }

  public func todayWorkout() -> TodayWorkoutWidgetData? { read(Self.todayWorkoutKey) }
  /// Buổi của ĐÚNG ngày ấy: số của hôm nay, hay lịch ngày mai đã ghi sẵn; `nil` khi app chưa mở quá lâu.
  public func todayWorkout(on day: LocalDate) -> TodayWorkoutWidgetData? {
    let now = todayWorkout()
    if now?.day == nil || now?.day == day.description { return now }
    let next: TodayWorkoutWidgetData? = read(Self.nextWorkoutKey)
    return next?.day == day.description ? next : nil
  }

  /// Phong độ của ĐÚNG ngày ấy. Ngày khác: điểm sẵn sàng hôm qua không phải của hôm nay, chỉ giữ số buổi của tuần.
  public func streakReadiness(on day: LocalDate) -> StreakReadinessWidgetData? {
    guard let now = streakReadiness(), let written = now.day, written != day.description else { return streakReadiness() }
    guard let text = now.noScoreText else { return nil }
    var out = StreakReadinessWidgetData(streakDays: 0, readinessScore: nil, statusText: text, day: day.description)
    out.keepWeek(from: now, today: day)
    return out
  }

  public func koa() -> KoaWidgetData? { read(Self.koaKey) }

  /// The widget's water button logged a glass: update the widget at once, without waiting for the app to rebuild
  /// Today. The water bar lights and the day count moves only when the glass reaches the goal, as in the app.
  ///
  /// Nút nước trên widget vừa ghi một ly: sửa widget ngay. Vạch Nước chỉ sáng khi đủ mục tiêu, cùng luật với Hôm nay
  /// (22/12: trước một ly đã báo xong). Ngày khác / chưa có dữ liệu → để nguyên.
  @discardableResult
  public func markKoaWaterLogged(today: LocalDate, addedMl: Int) -> Bool {
    guard var d = koa(), d.day == today.description else { return false }
    if let had = d.waterMl, let target = d.waterTargetMl, target > 0 {
      d.waterMl = had + addedMl
      if had + addedMl >= target, d.checks.count == 4, d.checks[2] == "todo" {
        d.checks[2] = "done"
        d.done = min(d.done + 1, d.total)
      }
    }
    d.waterTaps += 1
    writeKoa(d)
    return true
  }

  public func writeKoa(_ data: KoaWidgetData) {
    guard let d = defaults, let a = try? JSONEncoder().encode(data) else { return }
    d.set(a, forKey: Self.koaKey)
  }

  /// Thư mục App Group (ảnh Koa); `nil` khi chưa được cấp.
  public var containerURL: URL? {
    #if canImport(Darwin)
      FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suite)
    #else
      nil  // Linux (core-linux CI): không có App Group.
    #endif
  }
  public func streakReadiness() -> StreakReadinessWidgetData? { read(Self.streakReadinessKey) }

  /// Đăng xuất: widget không được hiện dữ liệu của người vừa rời đi
  /// (`clearWidgetData` của RN).
  public func clear() {
    defaults?.removeObject(forKey: Self.todayWorkoutKey)
    defaults?.removeObject(forKey: Self.nextWorkoutKey)
    defaults?.removeObject(forKey: Self.streakReadinessKey)
    defaults?.removeObject(forKey: Self.koaKey)
    defaults?.removeObject(forKey: Self.mealKey)
    if let dir = containerURL {
      for night in [false, true] {
        for dark in [false, true] {
          try? FileManager.default.removeItem(at: dir.appendingPathComponent(Self.koaImageName(night: night, dark: dark)))
        }
      }
      for koa in RestKoa.allCases {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(Self.restImageName(koa)))
      }
    }
  }

  private func read<T: Decodable>(_ key: String) -> T? {
    guard let data = defaults?.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
  }
}

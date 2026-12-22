public import Foundation
public import Observation

/// Onboarding draft: screen order, skip rules, Continue-button rules (data layer only).
///
/// Onboarding (#424) — `components/ascnd/onboarding-flow.tsx` + cổng
/// `app/_layout.tsx:292` @ fac9ac2. Chỉ tầng dữ liệu / ứng dụng: thứ tự màn,
/// luật bỏ màn, luật mở nút Tiếp, câu ghi cuối. Lời văn, hình, thước là của C.
///
/// RN behavior:
/// - cổng: đã đăng nhập, hồ sơ đọc được mà `onboarding_completed` chưa bật →
///   luồng onboarding; đọc hỏng mà không có bản nhớ → "không đọc được" + thử
///   lại + đăng xuất;
/// - 12 màn theo thứ tự cố định; bỏ màn `goal` khi nhánh là "giữ đều" (nhánh
///   một giá trị), bỏ màn `health` khi máy không có HealthKit — bỏ ở CẢ HAI
///   chiều Tiếp / Quay lại; thanh tiến độ đếm màn thật sự hiện;
/// - nút Tiếp mở khi câu của màn ấy đã trả lời; màn cân nặng khoá thêm theo
///   cổng số đo (`planFromEntry`), màn cuối cũng vậy;
/// - xong: MỘT lần `upsert profiles … onConflict user_id` với số đo, mục tiêu,
///   kế hoạch tính từ cổng, đơn vị đã chọn và `onboarding_completed: true`
///   (không ghi `name` — trigger đăng ký đã ghi tên thật); cần mạng;
/// - trạng thái nằm trong bộ nhớ: app bị kill là làm lại từ màn đầu.
/// Native behavior: như trên; bản nháp bền THEO NGƯỜI DÙNG — kill rồi mở lại
///   về đúng màn và đúng câu trả lời (#424 "resume after kill"); tài khoản khác
///   không bao giờ thấy nháp của người trước.
public struct OnboardingDraft: Sendable, Hashable, Codable {
  public enum Step: String, Sendable, Hashable, Codable, CaseIterable {
    // `schedule` (đợt 3, 20/10, không có ở RN): số buổi / ngày tập / nơi tập → lịch tuần.
    case welcome, intention, goal, sex, dob, height, weight, activity, experience, schedule, plan, health, ready
  }

  /// Màn 02: nhánh; màn 03 chọn mục tiêu trong nhánh (`BRANCHES`).
  public enum Branch: String, Sendable, Hashable, Codable, CaseIterable {
    case body, capacity, maintain

    public var goals: [String] {
      switch self {
      case .body: ["bulk", "cut", "recomp"]
      case .capacity: ["strength", "endurance"]
      case .maintain: ["maintain"]
      }
    }
  }

  /// `ACTIVITY` (`:1356`), `LEVELS` (`:1377`).
  public static let activityLevels = ["sedentary", "light", "moderate", "high", "athlete"]
  public static let trainingLevels = ["beginner", "intermediate", "advanced"]
  /// `DEFAULT_CM`, `DEFAULT_KG`; ngày sinh mặc định 2000-01-01 — chỗ đứng
  /// của thước khi chưa biết gì, không phải phép đoán.
  public static let defaultHeight = "170"
  public static let defaultWeight = "70"
  public static let defaultDob = LocalDate("2000-01-01")!

  public var step: Step = .welcome
  public var branch: Branch?
  public var goal: String?
  public var sex: FitnessCalc.Sex?
  public var dob: LocalDate = OnboardingDraft.defaultDob
  /// The user chose this date, or Apple Health supplied it. `nil` (older drafts, untouched picker) means
  /// `dob` may still be the placeholder, which must never be stored as a confirmed birth date.
  ///
  /// Người dùng đã chọn ngày sinh (hoặc Health cho). Chưa chọn thì 1/1/2000 chỉ là chỗ đứng của bộ chọn.
  public var dobPicked: Bool?
  public var dobKnown: Bool { dobPicked ?? (dob != OnboardingDraft.defaultDob) }
  /// Same idea for the two rulers: 170 cm / 70 kg is where they start, not the user's body.
  ///
  /// 170 cm và 70 kg là chỗ đứng của thước. Trước 22/12 màn Về bạn hiện chúng như câu trả lời, nên chỉ điền
  /// giới tính và mức vận động là nhận mức calo tính theo cơ thể người khác.
  public var heightPicked: Bool?
  public var weightPicked: Bool?
  public var heightKnown: Bool { heightPicked ?? (heightCm != OnboardingDraft.defaultHeight) }
  public var weightKnown: Bool { weightPicked ?? (weightKg != OnboardingDraft.defaultWeight) }
  /// Người dùng tự bấm "Bỏ qua, dùng số trung bình".
  public var averages: Bool?
  public var measured: Bool { dobKnown && heightKnown && weightKnown }
  /// Chữ của thước, luôn theo cm / kg (đơn vị chỉ đổi cách hiển thị).
  public var heightCm: String = OnboardingDraft.defaultHeight
  public var weightKg: String = OnboardingDraft.defaultWeight
  public var activityLevel: String?
  public var trainingLevel: String?
  /// Đơn vị người dùng chọn; `nil` = theo cài đặt hiện tại.
  public var heightUnit: String?
  public var weightUnit: String?
  /// Lịch tập chọn ở màn `schedule` (đợt 3); `nil` = chưa tới màn ấy (mặc định
  /// theo kinh nghiệm khi tới).
  public var schedule: StarterPrograms.Choice?
  /// "Mình sẽ tập sau khi…" ở màn `schedule` (03/11); `nil` = bỏ qua, nhắc theo giờ quen.
  public var trainingCue: TrainingCue?

  public init() {}
}

/// Onboarding flow rules — pure, so every permutation can be tested.
///
/// Luật của luồng — thuần, để test đủ mọi hoán vị.
public enum OnboardingRules {
  /// Thiết kế lại 22/10 (Kiệt duyệt mock theo style màn đăng nhập): 13 màn → 6.
  /// Tên bước cũ giữ nguyên (nháp đã lưu vẫn đọc được); các câu hỏi gộp vào màn chứa:
  /// - `intention`: mục tiêu (`goal`) + kinh nghiệm (`experience`);
  /// - `sex` ("Về bạn"): giới tính, ngày sinh, chiều cao, cân nặng, mức vận động
  ///   (`dob`, `height`, `weight`, `activity`) trong một danh sách;
  /// - `ready`: kế hoạch (`plan`) + buổi đầu.
  public static let order: [OnboardingDraft.Step] = [.welcome, .intention, .schedule, .sex, .health, .ready]

  /// Màn chứa câu hỏi của một bước cũ.
  public static func screen(of step: OnboardingDraft.Step) -> OnboardingDraft.Step {
    switch step {
    case .goal, .experience: .intention
    case .dob, .height, .weight, .activity: .sex
    case .plan: .ready
    default: step
    }
  }

  /// `skip`: màn vắng mặt — bước đã gộp vào màn khác, hoặc máy không có HealthKit.
  public static func skips(_ step: OnboardingDraft.Step, _ d: OnboardingDraft, healthAvailable: Bool) -> Bool {
    !order.contains(step) || (step == .health && !healthAvailable)
  }

  /// Các màn thật sự hiện, theo thứ tự.
  public static func shown(_ d: OnboardingDraft, healthAvailable: Bool) -> [OnboardingDraft.Step] {
    order.filter { !skips($0, d, healthAvailable: healthAvailable) }
  }

  /// Bốn mục tiêu của màn "Bạn muốn gì nhất?" (mock 22/10) → nhánh của RN.
  public static let primaryGoals = ["bulk", "cut", "strength", "maintain"]

  public static func branch(for goal: String) -> OnboardingDraft.Branch? {
    OnboardingDraft.Branch.allCases.first { $0.goals.contains(goal) }
  }

  /// Cổng số đo (`planFromEntry`) với đúng các giá trị dự phòng của RN cho
  /// phần chưa trả lời (`sex || 'other'`, `goal || 'maintain'`,
  /// `activity_level || 'moderate'`) — để màn kế hoạch có số trước khi xong.
  public static func attempt(_ d: OnboardingDraft, today: LocalDate) -> FitnessCalc.Attempt {
    FitnessCalc.planFromEntry(
      heightText: d.heightCm, weightText: d.weightKg, dob: d.dob, sex: d.sex ?? .other,
      goal: AgeRules.energyGoal(d.goal ?? "maintain", dob: d.dob, today: today),
      activityLevel: d.activityLevel ?? "moderate", today: today)
  }

  /// `unanswered`: màn này hỏi một điều mà chưa có câu trả lời.
  public static func unanswered(_ d: OnboardingDraft, today: LocalDate) -> Bool {
    switch d.step {
    case .intention: d.goal == nil || d.trainingLevel == nil
    case .goal: d.goal == nil
    case .sex:
      d.sex == nil || d.activityLevel == nil || !(d.measured || d.averages == true)
        || attempt(d, today: today).missing.contains(.dob)
    case .dob: attempt(d, today: today).missing.contains(.dob)
    case .activity: d.activityLevel == nil
    case .experience: d.trainingLevel == nil
    case .schedule: d.schedule.map { !StarterPrograms.sessionCounts.contains($0.days.count) } ?? false
    default: false
    }
  }

  /// Nút chính tắt: màn cân nặng / màn cuối khoá theo cổng số đo.
  public static func blocked(_ d: OnboardingDraft, today: LocalDate) -> Bool {
    let statsBad = attempt(d, today: today).plan == nil || AgeRules.tooYoung(dob: d.dob, today: today)
    if d.step == .sex || d.step == .weight || d.step == .ready, statsBad { return true }
    return unanswered(d, today: today)
  }

  /// `hop`: sang màn kế theo chiều `by`, bước qua màn vắng mặt, kẹp ở hai đầu.
  public static func hop(_ d: OnboardingDraft, by: Int, healthAvailable: Bool) -> OnboardingDraft.Step {
    let all = order
    guard let i = all.firstIndex(of: screen(of: d.step)) else { return d.step }
    var n = i + by
    while n >= 0, n < all.count, skips(all[n], d, healthAvailable: healthAvailable) { n += by }
    return all[max(0, min(all.count - 1, n))]
  }
}

/// Writes the profile when onboarding finishes (`SupabaseProfileWriter`).
///
/// Ghi hồ sơ khi xong (`ASCNDBackend.SupabaseProfileWriter`).
public protocol OnboardingWriter: Sendable {
  /// `upsert profiles … onConflict: 'user_id'`. Ném `OnboardingFailure`.
  func completeOnboarding(userId: String, row: JSONValue) async throws
}

/// Reads `profiles.onboarding_completed` (`SupabaseProfileSource`).
///
/// Đọc cờ `profiles.onboarding_completed` (`ASCNDBackend.SupabaseProfileSource`).
public protocol OnboardingStatusSource: Sendable {
  /// `nil` khi không có hàng hồ sơ.
  func onboardingCompleted(userId: String) async throws -> Bool?
}

/// Onboarding draft and completed flag on device, per user (`ASCNDStore`).
///
/// Nháp và cờ đã xong trên máy, theo người dùng (`ASCNDStore`).
public protocol OnboardingStore: Sendable {
  func loadDraft(userId: String) async throws -> OnboardingDraft?
  func saveDraft(userId: String, _ draft: OnboardingDraft) async throws
  func clearDraft(userId: String) async throws
  func loadCompleted(userId: String) async throws -> Bool?
  func saveCompleted(userId: String, _ done: Bool) async throws
}

public enum OnboardingFailure: Error, Sendable, Hashable {
  /// Số đo không qua cổng — nút đã khoá; đây là chốt thứ hai của câu ghi.
  case statsRequired
  case offline
  case server(code: String?)
}

/// Post-sign-in gate: onboarding or the app.
///
/// Cổng sau đăng nhập: vào luồng onboarding hay vào app.
@MainActor @Observable
public final class OnboardingGate {
  public enum State: Sendable, Hashable {
    case checking
    case needsOnboarding
    case completed
    /// Không đọc được và không có bản nhớ — "thử lại" + "đăng xuất".
    case failed(TodayController.RefreshFailure)
  }

  public let userId: String
  public private(set) var state: State = .checking
  @ObservationIgnored private let source: any OnboardingStatusSource
  @ObservationIgnored private let store: any OnboardingStore

  public init(userId: String, source: any OnboardingStatusSource, store: any OnboardingStore) {
    self.userId = userId
    self.source = source
    self.store = store
  }

  /// Bản nhớ trên máy trước (người quay lại không bao giờ thấy màn chờ khi
  /// offline), rồi server. Không có hàng hồ sơ: vào app — như RN (`profile &&
  /// !profile.onboarding_completed`).
  public func check() async {
    if let cached = try? await store.loadCompleted(userId: userId) {
      state = cached ? .completed : .needsOnboarding
    }
    do {
      let done = try await source.onboardingCompleted(userId: userId) ?? true
      state = done ? .completed : .needsOnboarding
      try? await store.saveCompleted(userId: userId, done)
    } catch {
      if state == .checking || isFailed { state = .failed(TodayController.failure([error]) ?? .unavailable) }
    }
  }

  private var isFailed: Bool {
    if case .failed = state { return true }
    return false
  }

  /// Luồng vừa ghi xong.
  public func completed() async {
    state = .completed
    try? await store.saveCompleted(userId: userId, true)
  }
}

/// One user's onboarding flow: the single source of truth for its screens.
///
/// Luồng onboarding của một người dùng: một nguồn sự thật cho màn của C.
@MainActor @Observable
public final class OnboardingController {
  public let userId: String
  public let healthAvailable: Bool
  public private(set) var draft = OnboardingDraft()
  public private(set) var loaded = false
  public private(set) var finishing = false
  public private(set) var finished = false
  public private(set) var failure: OnboardingFailure?

  @ObservationIgnored private let store: any OnboardingStore
  @ObservationIgnored private let writer: any OnboardingWriter
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  /// Đơn vị của hồ sơ (`useUnits`): áp khi người dùng CHƯA chọn trong luồng.
  /// Hồ sơ về muộn hơn lần vẽ đầu, nên đổi được sau khi dựng — như `hPick ??
  /// units.height` của RN đọc lại hồ sơ mỗi lần vẽ.
  public private(set) var defaultUnits: (height: String, weight: String)
  @ObservationIgnored private let onFinished: @MainActor () async -> Void
  @ObservationIgnored private var saves: Task<Void, Never>?

  public init(
    userId: String, store: any OnboardingStore, writer: any OnboardingWriter, healthAvailable: Bool,
    defaultUnits: (height: String, weight: String) = AppPreferences.deviceUnits(Locale.current.identifier),
    clock: any WallClock = SystemWallClock(),
    timeZone: TimeZone = .current, onFinished: @escaping @MainActor () async -> Void = {}
  ) {
    self.userId = userId
    self.store = store
    self.writer = writer
    self.healthAvailable = healthAvailable
    self.defaultUnits = defaultUnits
    self.clock = clock
    self.timeZone = timeZone
    self.onFinished = onFinished
  }

  private var today: LocalDate { LocalDate(clock.nowMillis(), in: timeZone) }

  /// Mở lại đúng chỗ đã dừng (nếu có nháp của CHÍNH người này).
  public func load() async {
    if let saved = try? await store.loadDraft(userId: userId) {
      draft = saved
      // Màn đã lưu có thể vắng mặt bây giờ (máy đổi, HealthKit tắt): lùi về
      // màn hiện gần nhất.
      // Nháp của luồng 13 màn: về màn đang chứa câu hỏi ấy.
      draft.step = OnboardingRules.screen(of: draft.step)
      if OnboardingRules.skips(draft.step, draft, healthAvailable: healthAvailable) {
        draft.step = OnboardingRules.hop(draft, by: -1, healthAvailable: healthAvailable)
      }
    }
    loaded = true
  }

  // MARK: - Đọc

  public var shown: [OnboardingDraft.Step] { OnboardingRules.shown(draft, healthAvailable: healthAvailable) }
  /// Số thứ tự của màn đang hiện trong các màn thật sự hiện (1…); màn chào là 0.
  public var progress: (step: Int, total: Int) {
    (draft.step == .welcome ? 0 : (shown.firstIndex(of: draft.step) ?? 0) + 1, shown.count)
  }
  public var attempt: FitnessCalc.Attempt { OnboardingRules.attempt(draft, today: today) }
  /// Đơn vị đang hiện: người dùng chọn rồi thì theo lựa chọn, chưa thì theo hồ sơ.
  public var heightUnit: String { draft.heightUnit ?? defaultUnits.height }
  public var weightUnit: String { draft.weightUnit ?? defaultUnits.weight }
  public var heightScale: OnboardingRuler.Scale { OnboardingRuler.scale(.height, unit: heightUnit) }
  public var weightScale: OnboardingRuler.Scale { OnboardingRuler.scale(.weight, unit: weightUnit) }
  public var canAdvance: Bool { !finished && !OnboardingRules.blocked(draft, today: today) }
  public var canGoBack: Bool { draft.step != .welcome && !finished }
  /// Ngày sinh không hợp lệ (tương lai / quá 130 tuổi) — câu báo ở màn 06.
  public var dobInvalid: Bool { attempt.missing.contains(.dob) }
  /// Dưới tuổi tối thiểu của Điều khoản: không đi tiếp, không lưu gì.
  public var tooYoung: Bool { AgeRules.tooYoung(dob: draft.dob, today: today) }
  /// Kế hoạch đang tính (một phần) bằng số trung bình: màn cuối nói rõ và chỉ chỗ nhập số thật.
  public var usesAverages: Bool { draft.averages == true && !draft.measured }
  /// Dưới 18 tuổi mà chọn giảm mỡ: kế hoạch giữ mức ăn đủ, màn cuối nói rõ.
  public var holdsDeficit: Bool { AgeRules.holdsDeficit(draft.goal ?? "", dob: draft.dob, today: today) }

  // MARK: - Trả lời

  public func pickBranch(_ b: OnboardingDraft.Branch) {
    edit {
      $0.branch = b
      // Nhánh một giá trị: chọn nhánh CHÍNH LÀ chọn mục tiêu.
      $0.goal = b.goals.count == 1 ? b.goals[0] : nil
    }
  }

  @discardableResult
  public func pickGoal(_ goal: String) -> Bool {
    guard let b = draft.branch, b.goals.contains(goal) else { return false }
    edit { $0.goal = goal }
    return true
  }

  /// Một trong `OnboardingRules.primaryGoals`: chọn luôn nhánh của nó.
  @discardableResult
  public func pickPrimaryGoal(_ goal: String) -> Bool {
    guard let b = OnboardingRules.branch(for: goal) else { return false }
    edit {
      $0.branch = b
      $0.goal = goal
    }
    return true
  }

  /// "Bỏ qua, dùng số trung bình" ở màn Về bạn: điền phần chưa trả lời bằng đúng các
  /// giá trị dự phòng của cổng số đo (`attempt`); chiều cao / cân nặng / ngày sinh dùng
  /// chỗ đứng mặc định của thước, và chỉ qua được màn nhờ cú bấm này (`averages`). Sửa lại được trong Cài đặt.
  public func useAverages() {
    edit {
      $0.averages = true
      if $0.sex == nil { $0.sex = .other }
      if $0.activityLevel == nil { $0.activityLevel = "moderate" }
    }
  }

  /// "Lấy từ Apple Health" ở màn Về bạn (mock onboarding 22/10): điền những gì Health
  /// có, giữ nguyên những gì Health không có. Số lạ (ngoài thước) thì bỏ. Trả về số ô
  /// đã điền — 0 nghĩa là Health không có gì (hoặc người dùng không cho đọc).
  @discardableResult
  public func fill(from h: HealthBodyStats) -> Int {
    var n = 0
    edit {
      if let sex = h.sex {
        $0.sex = sex
        n += 1
      }
      if let dob = h.dob {
        $0.dob = dob
        $0.dobPicked = true
        n += 1
      }
      if let cm = h.heightCm, HealthBodyStats.heightRange.contains(cm) {
        $0.heightCm = String(Int(cm.rounded()))
        $0.heightPicked = true
        n += 1
      }
      if let kg = h.weightKg, HealthBodyStats.weightRange.contains(kg) {
        $0.weightKg = HealthBodyStats.oneDecimal(kg)
        $0.weightPicked = true
        n += 1
      }
    }
    return n
  }

  public func pickSex(_ s: FitnessCalc.Sex) { edit { $0.sex = s } }
  public func setDob(_ d: LocalDate) {
    edit {
      $0.dob = d
      $0.dobPicked = true
    }
  }
  public func setHeightCm(_ text: String) {
    edit {
      $0.heightCm = text
      $0.heightPicked = true
    }
  }
  public func setWeightKg(_ text: String) {
    edit {
      $0.weightKg = text
      $0.weightPicked = true
    }
  }
  /// Hồ sơ vừa đọc được: `units_height` / `units_weight` đã có thì thắng mặc
  /// định của máy; thiếu (tài khoản mới, hồ sơ chưa ghi đơn vị) thì giữ mặc
  /// định theo locale thay vì ép hệ mét. Giá trị lạ vẫn về hệ mét
  /// (`useUnits`). Không đụng lựa chọn đã có trong nháp.
  public func setDefaultUnits(height: String?, weight: String?) {
    if let height { defaultUnits.height = height == "in" ? "in" : "cm" }
    if let weight { defaultUnits.weight = weight == "lbs" ? "lbs" : "kg" }
  }

  /// Thước báo một vạch (`commit`): ghi đúng câu RN ghi cho vạch ấy. Màn gọi
  /// cả lúc thước vừa được đặt vào hạt giống — RN cũng ghi ở lượt cuộn của cú
  /// `scrollTo` mở màn, nên số lưu luôn nằm trên vạch của đơn vị đang hiện.
  public func commitRuler(_ q: OnboardingRuler.Quantity, index: Int) {
    let scale = q == .height ? heightScale : weightScale
    let i = max(0, min(scale.count - 1, index))
    if q == .height { setHeightCm(scale.text(at: i)) } else { setWeightKg(scale.text(at: i)) }
  }

  /// Vạch đang đứng của thước `q` (hạt giống từ số đang lưu).
  public func rulerIndex(_ q: OnboardingRuler.Quantity) -> Int {
    q == .height ? heightScale.seed(draft.heightCm) : weightScale.seed(draft.weightKg)
  }

  public func setUnits(height: String? = nil, weight: String? = nil) {
    edit {
      if let height { $0.heightUnit = height }
      if let weight { $0.weightUnit = weight }
    }
  }

  @discardableResult
  public func pickActivity(_ level: String) -> Bool {
    guard OnboardingDraft.activityLevels.contains(level) else { return false }
    edit { $0.activityLevel = level }
    return true
  }

  @discardableResult
  public func pickTraining(_ level: String) -> Bool {
    guard OnboardingDraft.trainingLevels.contains(level) else { return false }
    edit { $0.trainingLevel = level }
    return true
  }

  // MARK: - Lịch tập (đợt 3)

  /// Chọn số buổi / tuần: đặt lại ngày về ngày mặc định của số ấy.
  public func setSessions(_ n: Int) {
    guard StarterPrograms.sessionCounts.contains(n) else { return }
    edit {
      var c = $0.schedule ?? .suggested(trainingLevel: $0.trainingLevel)
      c.sessions = n
      c.days = StarterPrograms.defaultDays(n)
      $0.schedule = c
    }
  }

  /// Bật / tắt một ngày tập; số buổi theo số ngày (2…5 mới đi tiếp được).
  public func toggleDay(_ day: Int) {
    guard (0...6).contains(day) else { return }
    edit {
      var c = $0.schedule ?? .suggested(trainingLevel: $0.trainingLevel)
      if let i = c.days.firstIndex(of: day) { c.days.remove(at: i) } else { c.days.append(day) }
      c.days.sort()
      c.sessions = c.days.count
      $0.schedule = c
    }
  }

  /// Chọn lại cùng mốc thì bỏ chọn (bỏ qua câu "nếu… thì…").
  public func setTrainingCue(_ anchor: TrainingCue.Anchor) {
    edit {
      if $0.trainingCue?.anchor == anchor {
        $0.trainingCue = nil
      } else {
        $0.trainingCue = TrainingCue(anchor: anchor, busy: $0.trainingCue?.busy)
      }
    }
  }

  public func setCueClock(_ clock: ReminderClock) {
    edit { $0.trainingCue?.clock = clock }
  }

  public func setBusy(_ busy: TrainingCue.Busy) {
    edit { d in
      let now = d.trainingCue?.busy
      d.trainingCue?.busy = now == busy ? nil : busy
    }
  }

  public func setPlace(_ place: StarterPrograms.Place) {
    edit {
      var c = $0.schedule ?? .suggested(trainingLevel: $0.trainingLevel)
      c.place = place
      $0.schedule = c
    }
  }

  // MARK: - Đi

  @discardableResult
  public func next() -> Bool {
    guard canAdvance, draft.step != .ready else { return false }
    edit {
      $0.step = OnboardingRules.hop($0, by: 1, healthAvailable: healthAvailable)
      // Tới màn lịch lần đầu: gợi ý theo kinh nghiệm vừa chọn.
      if $0.step == .schedule, $0.schedule == nil {
        $0.schedule = .suggested(trainingLevel: $0.trainingLevel)
      }
      if var c = $0.schedule { c.beginner = $0.trainingLevel == nil || $0.trainingLevel == "beginner"; $0.schedule = c }
    }
    return true
  }

  @discardableResult
  public func back() -> Bool {
    guard canGoBack else { return false }
    edit { $0.step = OnboardingRules.hop($0, by: -1, healthAvailable: healthAvailable) }
    return true
  }

  /// Hàng ghi cuối (`finish`, `onboarding-flow.tsx:410`).
  public func profileRow() -> JSONValue? {
    guard !tooYoung, case .ok(let plan, let h, let w, _) = attempt else { return nil }
    let d = draft
    var o: [String: JSONValue] = [:]
    o["user_id"] = .string(userId)
    o["sex"] = .string(d.sex?.rawValue ?? "")
    o["dob"] = .string(d.dob.description)
    // Confirmed only when the user picked the date or Health supplied it. "Skip, use averages" keeps the
    // placeholder for the energy formula, and must not unlock adult-only guidance (`SmartGoals.isAdult`).
    o["dob_confirmed"] = .bool(d.dobKnown)
    o["height_cm"] = .number(h)
    o["weight_kg"] = .number(w)
    o["goal"] = .string(d.goal ?? "")
    o["activity_level"] = .string(d.activityLevel ?? "")
    o["training_level"] = .string(d.trainingLevel ?? "")
    let numbers: [(String, Int)] = [
      ("tdee_target_kcal", plan.targetKcal), ("macro_protein_g", plan.proteinG), ("macro_carbs_g", plan.carbsG),
      ("macro_fat_g", plan.fatG), ("macro_fiber_g", plan.fiberG), ("water_target_ml", plan.waterMl),
    ]
    for (k, v) in numbers { o[k] = .number(Double(v)) }
    o["units_height"] = .string(heightUnit)
    o["units_weight"] = .string(weightUnit)
    o["onboarding_completed"] = .bool(true)
    return .object(o)
  }

  /// Màn cuối: ghi hồ sơ. Xong thì bỏ nháp, báo cổng. Bấm lại khi đang ghi /
  /// đã xong không ghi lần hai.
  @discardableResult
  public func finish() async -> Bool {
    guard draft.step == .ready, !finishing, !finished else { return false }
    guard let row = profileRow() else {
      failure = .statsRequired
      return false
    }
    finishing = true
    failure = nil
    defer { finishing = false }
    do {
      try await writer.completeOnboarding(userId: userId, row: row)
    } catch let f as OnboardingFailure {
      failure = f
      return false
    } catch {
      failure = NetworkFailure.isOffline(error) ? .offline : .server(code: nil)
      return false
    }
    finished = true
    await saves?.value
    try? await store.clearDraft(userId: userId)
    await onFinished()
    return true
  }

  private func edit(_ change: (inout OnboardingDraft) -> Void) {
    guard loaded, !finished else { return }
    change(&draft)
    let snapshot = draft, store = self.store, userId = self.userId, previous = saves
    saves = Task {
      await previous?.value
      try? await store.saveDraft(userId: userId, snapshot)
    }
  }

  /// Chờ các lần lưu nháp xong (test; màn không cần).
  public func settled() async { await saves?.value }
}

/// Message shown when the final onboarding write fails.
///
/// Câu báo khi câu ghi cuối thất bại — `Alert.alert('ASCND', errorText(e))` của
/// `finish` qua `useOnlineMutation` (`lib/error-copy.ts` @ fac9ac2).
public enum OnboardingFailureCopy: String, Sendable, Hashable {
  /// `errOnlineOnly`: mất mạng — không gửi, không giữ lại để gửi sau.
  case onlineOnly
  case duplicate, invalid, signedOut, notFound, server, unknown
  /// `statsRequired`: câu của chính app (chốt thứ hai của cổng số đo).
  case statsRequired
}

extension OnboardingFailure {
  /// `SQLSTATE` của `error-copy.ts`; mã lạ / không có mã là `unknown` — không
  /// bao giờ đưa chữ thô của server ra màn.
  public var copy: OnboardingFailureCopy {
    switch self {
    case .statsRequired: .statsRequired
    case .offline: .onlineOnly
    case .server(let code): code.flatMap { Self.sqlstate[$0] } ?? .unknown
    }
  }

  static let sqlstate: [String: OnboardingFailureCopy] = [
    "23505": .duplicate, "23503": .invalid, "23502": .invalid, "23514": .invalid, "22001": .invalid,
    "22003": .invalid, "22007": .invalid, "22P02": .invalid, "42501": .signedOut, "42703": .server,
    "42P01": .server, "PGRST116": .notFound, "PGRST301": .signedOut,
  ]
}

/// Body stats read from Apple Health for the "About you" screen. `nil` = unavailable.
///
/// Số đo đọc từ Apple Health cho màn Về bạn. `nil` = Health không có (hay không cho đọc).
public struct HealthBodyStats: Sendable, Hashable {
  public var sex: FitnessCalc.Sex?
  public var dob: LocalDate?
  public var heightCm: Double?
  public var weightKg: Double?

  public init(sex: FitnessCalc.Sex? = nil, dob: LocalDate? = nil, heightCm: Double? = nil, weightKg: Double? = nil) {
    self.sex = sex
    self.dob = dob
    self.heightCm = heightCm
    self.weightKg = weightKg
  }

  /// Ngoài khoảng này là số nhập nhầm trong Health (vd. chiều cao ghi bằng mét) — bỏ.
  public static let heightRange = 100.0...250.0
  public static let weightRange = 25.0...350.0

  /// "72.5", "70" — dấu chấm, như ô số của nháp.
  static func oneDecimal(_ v: Double) -> String {
    let r = (v * 10).rounded() / 10
    return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
  }
}

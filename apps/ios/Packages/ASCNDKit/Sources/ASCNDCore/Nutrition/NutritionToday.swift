public import Foundation
public import Observation

/// Today's nutrition card: numbers and state (text is the view's job).
///
/// Thẻ Dinh dưỡng hôm nay (#527, `(tabs)/nutrition` → `NutritionCard` của
/// `components/ascnd/dashboard-cards.tsx` @ fac9ac2): số và trạng thái, chữ là
/// việc của màn.
///
/// RN behavior (giữ nguyên):
/// - số của ngày đọc từ `daily_logs` hôm nay; ô trống / hỏng là 0 (`Number(x) || 0`),
///   calo làm tròn;
/// - mục tiêu: `calorieTargetFor` / `macroTargetsFor` (`MacroTargets.grams`);
/// - vòng calo kẹp ở 100 %, còn con số "% mục tiêu" thì không kẹp (111 % nói được
///   điều mà một vòng đầy không nói được);
/// - ba trạng thái của vòng: dưới mục tiêu, trong dải (tới +10 %), vượt dải;
/// - một dòng dưới mục tiêu: "Còn lại N", "Vừa đủ mục tiêu", hoặc "Thặng dư +N";
/// - mỗi ô macro: "đã ăn / mục tiêu g", chạm thẻ để đổi sang phần còn lại; vượt
///   thì ghi chú nói ngay "+N g vượt mục tiêu", vượt quá 10 % thì tô đỏ.
///
/// Golden: `nutrition-card-golden.json` (`gen-nutrition-card.mjs`).
public enum NutritionToday {
  /// `SURPLUS_ALLOWANCE`: dải "đúng nhịp" phía trên mục tiêu.
  public static let surplusAllowance = 0.1

  /// Năm con số của hôm nay.
  public struct Totals: Sendable, Hashable {
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    public let fiber: Double

    public static let zero = Totals(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: 0)
  }

  /// `Number(x) || 0`.
  static func num(_ v: JSONValue?) -> Double {
    let n = JS.number(v ?? .null)
    return JS.truthy(n) ? n : 0
  }

  /// Hàng `daily_logs` hôm nay → năm con số; không có hàng là một ngày chưa ăn.
  public static func totals(_ row: JSONValue?) -> Totals {
    Totals(
      kcal: JS.round(num(row?["kcal"])), protein: num(row?["protein_g"]), carbs: num(row?["carbs_g"]),
      fat: num(row?["fat_g"]), fiber: num(row?["fiber_g"]))
  }

  /// Whether today's totals come from at least one logged food. No food log is NOT "ate nothing" (E2, 04/12/2026):
  /// any calorie / protein gap computed without a log would be invented.
  /// Có ít nhất một bữa đã ghi (calo hay đạm > 0).
  public static func hasLoggedFood(_ t: Totals) -> Bool { t.kcal > 0 || t.protein > 0 }

  /// Grams of protein still missing to reach `target`, or `nil` when unknown (no target, or nothing logged yet).
  /// Đạm còn thiếu; `nil` khi chưa ghi bữa nào — không coi "chưa ghi" là "chưa ăn".
  public static func proteinLeft(_ t: Totals, target: Double) -> Int? {
    guard target > 0, hasLoggedFood(t) else { return nil }
    return max(0, Int((target - t.protein).rounded()))
  }

  /// Cộng các bữa còn trong hàng đợi (chưa lên server, chưa vào `daily_logs`) — cùng số với danh
  /// sách bữa, vốn đã hiện bữa chờ gửi (12/11: ghi bữa lúc ngoại tuyến thì danh sách có mà vòng calo
  /// vẫn như chưa ăn). Bữa gửi xong thì rời hàng đợi SAU khi `daily_logs` dựng lại, nên không đếm hai lần.
  public static func adding(_ base: Totals, pending meals: [MealDiary.Meal]) -> Totals {
    guard !meals.isEmpty else { return base }
    return Totals(
      kcal: JS.round(base.kcal + meals.reduce(0) { $0 + $1.kcal }),
      protein: base.protein + meals.reduce(0) { $0 + $1.protein },
      carbs: base.carbs + meals.reduce(0) { $0 + $1.carbs }, fat: base.fat + meals.reduce(0) { $0 + $1.fat },
      fiber: base.fiber + meals.reduce(0) { $0 + $1.fiber })
  }

  /// `calorieTargetFor(profile)`.
  public static func calorieTarget(_ profile: Profile?) -> Double {
    let k = MacroTargets.stored(profile?.tdeeTargetKcal)
    return JS.round(k.map { $0 > 0 ? $0 : MacroTargets.defaultKcal } ?? MacroTargets.defaultKcal)
  }

  /// `macroTargetsFor(profile)`.
  public static func macroTargets(_ profile: Profile?) -> MacroTargets.Grams {
    MacroTargets.grams(
      tdeeKcal: profile?.tdeeTargetKcal, protein: profile?.macroProteinG, carbs: profile?.macroCarbsG,
      fat: profile?.macroFatG, fiber: profile?.macroFiberG)
  }

  public enum Band: Sendable, Hashable {
    /// Dưới mục tiêu — "đang đi".
    case under
    /// Từ mục tiêu tới +10 % — "đúng nhịp".
    case inBand
    /// Quá +10 % — "quá tay".
    case over
  }

  /// Dòng dưới mục tiêu.
  public enum Line: Sendable, Hashable {
    case remaining(Double)
    case onTarget
    case surplus(Double)
  }

  public struct Ring: Sendable, Hashable {
    /// Phần vòng được tô, 0…100.
    public let fill: Double
    /// "% mục tiêu", không kẹp.
    public let percentOfTarget: Double
    /// Vòng thứ hai khi vượt, 0…100.
    public let overFill: Double
    public let band: Band
    public let line: Line
  }

  public static func ring(kcal: Double, target: Double) -> Ring {
    let base = target != 0 ? target : 1
    let delta = kcal - target
    let overBudget = delta > target * surplusAllowance
    let inBand = !overBudget && kcal >= target
    let overFill = target > 0 ? Swift.min(Swift.max(delta, 0) / target * 100, 100) : 0
    return Ring(
      fill: Swift.min(kcal / base * 100, 100), percentOfTarget: JS.round(kcal / base * 100), overFill: overFill,
      band: overBudget ? .over : inBand ? .inBand : .under,
      line: delta == 0 ? .onTarget : delta > 0 ? .surplus(delta) : .remaining(target - kcal))
  }

  /// Chữ dưới số của ô khi đã lật (`dcMacroLeft` / `Done` / `Over`).
  public enum Word: Sendable, Hashable { case left, done, over }

  public struct Tile: Sendable, Hashable {
    public let current: Double
    public let target: Double
    /// Thanh tiến độ, 0…100.
    public let fill: Double
    /// Số đã ăn, làm tròn.
    public let eaten: Double
    /// Mục tiêu trừ đã ăn, làm tròn; âm là vượt.
    public let left: Double
    public let word: Word
    /// Quá mục tiêu hơn 10 % — tô đỏ.
    public let overHard: Bool

    public var over: Bool { left < 0 }
    /// `leftNum`: "+12" khi vượt, "58" khi còn.
    public var leftText: String { "\(over ? "+" : "")\(Units.text(abs(left)))" }
  }

  public static func tile(current: Double, target: Double) -> Tile {
    let left = JS.round(target - current)
    return Tile(
      current: current, target: target, fill: Swift.min(current / (target != 0 ? target : 1) * 100, 100),
      eaten: JS.round(current), left: left, word: left < 0 ? .over : left == 0 ? .done : .left,
      overHard: current > target * (1 + surplusAllowance))
  }

  /// Bốn ô theo thứ tự của RN: đạm, tinh bột, béo, chất xơ.
  public static func tiles(_ t: Totals, targets g: MacroTargets.Grams) -> [Tile] {
    [tile(current: t.protein, target: g.protein), tile(current: t.carbs, target: g.carbs),
     tile(current: t.fat, target: g.fat), tile(current: t.fiber, target: g.fiber)]
  }

  /// Hàng `daily_logs` của hôm nay.
  public static func query(userId: String, today: LocalDate) -> RowQuery {
    RowQuery(
      table: "daily_logs", columns: "kcal, protein_g, carbs_g, fat_g, fiber_g",
      filters: [.eq("user_id", .string(userId)), .eq("date", .string(today.description))], mode: .maybeSingle)
  }
}

/// Today's nutrition numbers of ONE user (loading is its own state, never a confident "0 / 2,200").
///
/// Số dinh dưỡng hôm nay của MỘT người — thẻ trên tab Dinh dưỡng.
///
/// Như RN: đang tải là một trạng thái RIÊNG (không vẽ "0 / 2.200" tự tin trước
/// khi số về), đọc hỏng thì thẻ nhường chỗ cho lời báo lỗi có thử lại — một số
/// sai kèm cảnh báo vẫn là một số sai. Đọc lại hỏng khi đã có số thì giữ số.
@MainActor
@Observable
public final class NutritionTodayBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed(TodayController.RefreshFailure)
    case ready(NutritionToday.Totals)
  }

  public let userId: String
  public private(set) var phase: Phase = .loading
  public private(set) var reloading = false

  @ObservationIgnored private let store: any RowStore
  @ObservationIgnored private let pendingWrites: (any PendingWrites)?
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  @ObservationIgnored private var closed = false

  public init(
    userId: String, store: any RowStore, pending: (any PendingWrites)? = nil, clock: any WallClock = SystemWallClock(),
    timeZone: TimeZone = .autoupdatingCurrent
  ) {
    self.userId = userId
    self.store = store
    self.pendingWrites = pending
    self.clock = clock
    self.timeZone = timeZone
  }

  public func close() { closed = true }

  /// A load asked for while another is running: run once more right after it, so the totals
  /// include a meal queued mid-read.
  ///
  /// Bấm nhanh hai bữa liền: lượt đọc thứ hai từng bị bỏ khi lượt đầu chưa xong, thẻ tổng thiếu bữa
  /// sau (Kiệt 11/12: "bấm nhanh liên tục dữ liệu có thể hiện sai"). Giờ gộp lại thành một lượt chạy sau.
  @ObservationIgnored private var again = false

  /// Số của server lần đọc được gần nhất, kèm ngày của nó.
  @ObservationIgnored private var server: (day: LocalDate, totals: NutritionToday.Totals)?
  /// Bữa chờ đã cộng vào số đang hiện.
  @ObservationIgnored private var counted: [MealDiary.Meal] = []

  /// Reads today's totals (server ⊕ queued meals). Calls made while a read is running are
  /// coalesced into one more read after it, never dropped.
  public func load() async {
    guard !closed else { return }
    if reloading {
      again = true
      return
    }
    reloading = true
    defer { reloading = false }
    repeat {
      again = false
      await loadOnce()
    } while again && !closed
  }

  /// Adds meals that just entered the queue to the totals on screen before asking the server.
  ///
  /// Mạng yếu: lượt đọc thử lại vài giây mới chịu thua, trong lúc đó bữa vừa ghi (nằm sẵn trên máy) không có trong tổng
  /// (23/12, đo được khoảng 7 giây). Chỉ cộng khi đã biết số của server hôm nay.
  private func addQueued(_ today: LocalDate) async {
    guard let pendingWrites, server?.day == today else { return }
    let queued = (try? await pendingWrites.pending(userId: userId)) ?? []
    guard !closed, let server, server.day == today else { return }
    let known = Set(counted.map(\.id))
    let fresh = MealLog.pendingTotals(queued, userId: userId, window: DailyLog.dayRange(today, in: timeZone))
      .filter { !known.contains($0.id) }
    guard !fresh.isEmpty else { return }
    counted += fresh
    phase = .ready(NutritionToday.adding(server.totals, pending: counted))
  }

  private func loadOnce() async {
    let today = LocalDate(clock.nowMillis(), in: timeZone)
    let q = NutritionToday.query(userId: userId, today: today)
    let store = self.store, userId = self.userId, pendingWrites = self.pendingWrites
    await addQueued(today)
    var failure: TodayController.RefreshFailure?
    do {
      let rows = try await store.select(q)
      guard !closed else { return }
      server = (today, NutritionToday.totals(rows.first))
    } catch {
      failure = TodayController.failure([error]) ?? .unavailable
    }
    // Đọc hàng đợi SAU server, như nhật ký bữa: hàng gửi xong giữa hai lượt đã nằm trong `daily_logs`. Mất mạng cũng
    // đọc: bữa vừa ghi phải có trong tổng, như ở Hôm nay.
    let queued = (try? await pendingWrites?.pending(userId: userId)) ?? []
    guard !closed else { return }
    let pending = MealLog.pendingTotals(queued, userId: userId, window: DailyLog.dayRange(today, in: timeZone))
    if failure != nil, let s = server, s.day == today {
      // Bữa vừa gửi xong mà chưa đọc lại được server: coi như đã nằm trong số của server, tổng không tụt xuống.
      let waiting = Set(queued.flatMap { [$0.id, $0.payload["id"]?.stringValue ?? $0.id] })
      server = (today, NutritionToday.adding(s.totals, pending: counted.filter { !waiting.contains($0.id) }))
    }
    counted = pending
    let known = server.flatMap { $0.day == today ? $0.totals : nil }
    if let failure, known == nil, pending.isEmpty {
      phase = .failed(failure)
    } else {
      phase = .ready(NutritionToday.adding(known ?? NutritionToday.totals(nil), pending: pending))
    }
  }
}

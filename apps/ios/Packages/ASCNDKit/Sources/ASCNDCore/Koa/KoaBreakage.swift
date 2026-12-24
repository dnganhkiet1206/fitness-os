public import Foundation

/// Items in Koa's room occasionally break, driven by the last 7 days of logging habits.
///
/// Đồ trong phòng Koa thỉnh thoảng hỏng, theo thói quen ghi chép 7 ngày gần nhất (Kiệt chốt 05/11, storyboard
/// cảnh A duyệt 06/11). Koa không than vãn: đi lấy đồ nghề, nhờ người dùng làm đúng việc họ đang thiếu, làm xong
/// thì Koa sửa (đoạn diễn cảnh A).
///
/// Luật (Kiệt giao em chọn tần suất, gắn với thói quen):
/// - ghi ≥ 80 % trong 7 ngày → gần như không bao giờ hỏng;
/// - 50–80 % → khoảng một lần mỗi tuần;
/// - < 50 % → nhiều nhất hai–ba ngày một lần;
/// - mỗi lúc chỉ một món hỏng; không hỏng lúc Koa đang ngủ;
/// - muốn sửa phải làm đúng thói quen đang thiếu nhất (ít ngày ghi nhất trong 7 ngày).
///
/// Sửa 22/12/2026 (Kiệt duyệt đợt 1 của `docs/koa-v2/KOA_PROPOSAL_2026-12-21.md`): đồ hỏng không được phạt người
/// đang làm đúng việc quan trọng nhất là tập.
/// - 7 ngày qua tập đủ số buổi trong lịch → không hỏng, dù không ghi nước, bữa, ngủ;
/// - chỉ tính thói quen người này thật sự dùng (có ghi ít nhất một lần gần đây);
/// - ngày tạm nghỉ và ngày ốm không tính, không có gì hỏng thêm;
/// - không bao giờ nhờ "tập một buổi" vào ngày không có lịch tập;
/// - hỏng quá `selfRepairDays` ngày thì Koa tự sửa, không treo lời nhờ mãi.
///
/// Sửa 24/12/2026 (Kiệt: quên đổi sang ngày nghỉ nên không biết sửa sao, bật Tạm nghỉ thì Koa sửa luôn mà không mất gì):
/// - Tạm nghỉ, ốm hay đổi thành ngày nghỉ KHÔNG sửa đồ. Món hỏng nằm chờ, những ngày ấy không tính vào
///   `selfRepairDays`;
/// - đang nhờ tập mà hôm nay nghỉ thì Koa đổi sang một việc ghi nhẹ, để lúc nào cũng có cách sửa ngay.
///
/// Tất định: cùng lịch sử + cùng người dùng → cùng kết quả (hạt giống từ `userId` và ngày), nên tính lại lúc nào
/// cũng được, không cần server.
public enum KoaBreakage {
  /// Bốn món có thể hỏng (Kiệt chọn): đèn neon, sân khấu, bảng streak, sàn nhà.
  public enum Item: String, Sendable, Hashable, CaseIterable, Codable {
    case neon, stage, board, floor
  }

  /// Thói quen tính vào tỉ lệ và có thể được nhờ để sửa.
  public enum Habit: String, Sendable, Hashable, CaseIterable, Codable {
    case water, meal, sleep, workout
  }

  public struct Broken: Sendable, Hashable, Codable {
    public let item: Item
    /// Ngày hỏng.
    public let day: LocalDate
    /// Việc cần làm để Koa sửa được.
    public let habit: Habit
    /// Việc đã ghi trong ngày hỏng TRƯỚC lúc hỏng — không tính là đã sửa.
    public let already: Set<Habit>
    /// The day Koa swapped "do a workout" for a light habit because the user rests; `nil` = the first ask still stands.
    public let swapped: LocalDate?
    public init(item: Item, day: LocalDate, habit: Habit, already: Set<Habit> = [], swapped: LocalDate? = nil) {
      self.swapped = swapped
      self.item = item
      self.day = day
      self.habit = habit
      self.already = already
    }
  }

  /// Một bậc tần suất: xác suất mỗi ngày và khoảng cách tối thiểu (ngày) giữa hai lần hỏng.
  public struct Tier: Sendable, Hashable {
    public let chance: Double
    public let minGap: Int
  }

  /// ≥ 80 %: gần như không (3 % mỗi ngày, cách nhau ít nhất 14 ngày).
  public static let steady = Tier(chance: 0.03, minGap: 14)
  /// 50–80 %: khoảng một lần mỗi tuần.
  public static let wobbly = Tier(chance: 0.35, minGap: 5)
  /// < 50 %: nhiều nhất hai–ba ngày một lần.
  public static let lapsed = Tier(chance: 0.6, minGap: 2)
  /// Số ngày nhìn lại.
  public static let window = 7
  /// After this many days Koa repairs the item himself.
  public static let selfRepairDays = 3

  public static func tier(ratio: Double) -> Tier {
    ratio >= 0.8 ? steady : ratio >= 0.5 ? wobbly : lapsed
  }

  /// Logging habits this person really uses: logged at least once in the days given. Someone who never logs water is
  /// not "missing" water. Training is not here; the weekly plan decides it.
  public static func used(_ history: [LocalDate: Set<Habit>], before today: LocalDate) -> Set<Habit> {
    history.filter { $0.key < today }.reduce(into: Set<Habit>()) { $0.formUnion($1.value) }.subtracting([.workout])
  }

  /// Trained as many days as the plan asked for in the last 7 days (paused and sick days left out). `false` when the
  /// plan had no session in that window. Planned days before the first activity do not count: a new user is not late
  /// for sessions from before joining.
  ///
  /// Tập đủ số buổi trong lịch của 7 ngày qua; tập lệch ngày vẫn tính là đủ; ngày trước khi bắt đầu dùng thì không tính.
  public static func trainedAsPlanned(
    history: [LocalDate: Set<Habit>], trainingDay: (LocalDate) -> Bool, today: LocalDate,
    excused: (LocalDate) -> Bool = { _ in false }
  ) -> Bool {
    guard let first = history.filter({ !$0.value.isEmpty }).keys.min() else { return false }
    let days = (1...window).map { today.adding(days: -$0) }.filter { $0 >= first }
    let planned = days.filter { trainingDay($0) && !excused($0) }.count
    return planned > 0 && days.filter { history[$0]?.contains(.workout) == true }.count >= planned
  }

  /// Share of the used habits logged over the last 7 FULL days (today is not over yet). A training day also expects its
  /// session. Days before the first activity, and paused or sick days (`excused`), are left out.
  ///
  /// Tỉ lệ ghi của 7 ngày ĐÃ QUA (không tính hôm nay — hôm nay còn chưa hết): mỗi ngày, phần thói quen đã ghi;
  /// buổi tập chỉ tính vào ngày có lịch tập. Ngày trước lần hoạt động đầu tiên không tính (tài khoản mới).
  public static func ratio(
    history: [LocalDate: Set<Habit>], trainingDay: (LocalDate) -> Bool, today: LocalDate,
    excused: (LocalDate) -> Bool = { _ in false }
  ) -> Double? {
    guard let first = history.filter({ !$0.value.isEmpty }).keys.min() else { return nil }
    let habits = used(history, before: today)
    var sum = 0.0, days = 0
    for k in 1...window {
      let d = today.adding(days: -k)
      guard d >= first, !excused(d) else { continue }
      let expected = trainingDay(d) ? habits.union([.workout]) : habits
      guard !expected.isEmpty else { continue }
      sum += Double(expected.intersection(history[d] ?? []).count) / Double(expected.count)
      days += 1
    }
    return days == 0 ? nil : sum / Double(days)
  }

  /// The habit missed most over the last 7 days, among the ones this person uses; ties go water → meal → sleep →
  /// workout (small things that can be done right now first). Training is asked for only when today has a session.
  /// `nil` = nothing fair to ask for today, so nothing breaks.
  ///
  /// Thói quen thiếu nhất trong 7 ngày (ít ngày ghi nhất) — việc có thể nhờ để sửa đồ.
  public static func missing(
    history: [LocalDate: Set<Habit>], trainingDay: (LocalDate) -> Bool, today: LocalDate,
    excused: (LocalDate) -> Bool = { _ in false }
  ) -> Habit? {
    let days = (1...window).map { today.adding(days: -$0) }.filter { !excused($0) }
    var candidates = used(history, before: today)
    if trainingDay(today) { candidates.insert(.workout) }
    func gap(_ h: Habit) -> Int {
      (h == .workout ? days.filter(trainingDay) : days).count - days.filter { history[$0]?.contains(h) == true }.count
    }
    return Habit.allCases.filter(candidates.contains).max { a, b in
      gap(a) != gap(b) ? gap(a) < gap(b) : Habit.allCases.firstIndex(of: a)! > Habit.allCases.firstIndex(of: b)!
    }
  }

  /// Số ngẫu nhiên tất định trong [0, 1) cho (người dùng, ngày, muối).
  public static func roll(_ userId: String, _ day: LocalDate, _ salt: String = "") -> Double {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for b in "\(userId)|\(day)|\(salt)".utf8 {
      h ^= UInt64(b)
      h = h &* 0x100_0000_01b3
    }
    h ^= h >> 33
    h = h &* 0xff51_afd7_ed55_8ccd
    h ^= h >> 33
    return Double(h >> 11) / Double(1 << 53)
  }

  /// Món đã hỏng có được sửa chưa: đã ghi đúng thói quen được nhờ sau lúc hỏng — ngay trong ngày hỏng (nếu lúc
  /// hỏng chưa ghi việc ấy) hoặc một ngày sau đó.
  ///
  /// Đã đổi sang việc nhẹ (`swapped`) thì tính từ hôm đổi, và đi tập vẫn sửa được như lời nhờ đầu.
  public static func isFixed(_ b: Broken, history: [LocalDate: Set<Habit>], today: LocalDate) -> Bool {
    let from = b.swapped ?? b.day
    let accepted: Set<Habit> = b.swapped == nil ? [b.habit] : [b.habit, .workout]
    if !accepted.subtracting(b.already).isDisjoint(with: history[from] ?? []) { return true }
    var d = from.adding(days: 1)
    while d <= today {
      if !accepted.isDisjoint(with: history[d] ?? []) { return true }
      d = d.adding(days: 1)
    }
    return false
  }

  /// Days the item has waited, not counting paused and sick days: resting never repairs anything by itself.
  static func waited(_ b: Broken, today: LocalDate, excused: (LocalDate) -> Bool) -> Int {
    var n = 0, d = b.day.adding(days: 1)
    while d <= today {
      if !excused(d) { n += 1 }
      d = d.adding(days: 1)
    }
    return n
  }

  /// The user rests today, so Koa asks for a light habit instead of a workout: the most missed one not logged yet
  /// today. `nil` = everything light is already logged today, which is good enough to repair it.
  ///
  /// Người chưa dùng thói quen ghi nào thì nhờ một ly nước, việc ai cũng làm được ngay.
  static func lighter(
    _ b: Broken, history: [LocalDate: Set<Habit>], today: LocalDate, excused: (LocalDate) -> Bool
  ) -> Broken? {
    let done = history[today] ?? []
    let usual = used(history, before: today)
    let open = (usual.isEmpty ? [.water] : usual).subtracting(done)
    guard !open.isEmpty else { return nil }
    let days = (1...window).map { today.adding(days: -$0) }.filter { !excused($0) }
    func logged(_ h: Habit) -> Int { days.filter { history[$0]?.contains(h) == true }.count }
    let habit = Habit.allCases.filter(open.contains).min { logged($0) < logged($1) } ?? .water
    return Broken(item: b.item, day: b.day, habit: habit, already: done, swapped: today)
  }

  /// Kết quả một lần xét.
  public enum Outcome: Sendable, Hashable {
    /// Không có gì hỏng.
    case fine
    /// Đang hỏng (mới hỏng hôm nay hoặc từ trước, chưa sửa).
    case broken(Broken)
    /// Vừa được sửa (người dùng đã làm việc được nhờ) — app phát đoạn diễn sửa đồ một lần.
    case fixed(Broken)
    /// Koa repaired it himself because it waited too long. No thanks, no ask.
    ///
    /// Koa tự sửa vì để quá lâu. Tạm nghỉ, ốm hay ngày nghỉ không sửa đồ (24/12).
    case selfRepaired(Broken, on: LocalDate)
  }

  /// Xét hôm nay. `current`: món đang hỏng đã lưu; `lastEvent`: ngày hỏng gần nhất (để giữ khoảng cách);
  /// `lastItem`: món hỏng lần trước (lần sau đổi món); `asleep`: Koa đang ngủ thì không hỏng. `excused`: ngày tạm nghỉ
  /// hay ngày ốm.
  public static func decide(
    userId: String, today: LocalDate, history: [LocalDate: Set<Habit>], trainingDay: (LocalDate) -> Bool,
    current: Broken?, lastEvent: LocalDate?, lastItem: Item?, asleep: Bool,
    excused: (LocalDate) -> Bool = { _ in false }
  ) -> Outcome {
    if let b = current {
      if isFixed(b, history: history, today: today) { return .fixed(b) }
      if waited(b, today: today, excused: excused) >= selfRepairDays { return .selfRepaired(b, on: today) }
      guard b.habit == .workout, excused(today) || !trainingDay(today) else { return .broken(b) }
      return lighter(b, history: history, today: today, excused: excused).map(Outcome.broken) ?? .fixed(b)
    }
    guard !asleep, !excused(today),
      !trainedAsPlanned(history: history, trainingDay: trainingDay, today: today, excused: excused),
      let r = ratio(history: history, trainingDay: trainingDay, today: today, excused: excused)
    else { return .fine }
    let t = tier(ratio: r)
    if let last = lastEvent, last.adding(days: t.minGap) > today { return .fine }
    guard roll(userId, today, "break") < t.chance,
      let habit = missing(history: history, trainingDay: trainingDay, today: today, excused: excused)
    else { return .fine }
    let pool = Item.allCases.filter { $0 != lastItem }
    let item = pool[min(pool.count - 1, Int(roll(userId, today, "item") * Double(pool.count)))]
    return .broken(Broken(item: item, day: today, habit: habit, already: history[today] ?? []))
  }
}

extension KoaBreakage {
  /// Trạng thái lưu trên máy giữa các lần mở app.
  public struct Memo: Sendable, Hashable, Codable {
    public var current: Broken?
    public var lastEvent: LocalDate?
    public var lastItem: Item?
    public init(current: Broken? = nil, lastEvent: LocalDate? = nil, lastItem: Item? = nil) {
      self.current = current
      self.lastEvent = lastEvent
      self.lastItem = lastItem
    }
  }

  /// Cập nhật trạng thái lưu theo kết quả: hỏng mới thì ghi lại, vừa sửa thì xoá món đang hỏng.
  public static func step(_ m: Memo, _ o: Outcome) -> Memo {
    switch o {
    case .fine: return m
    case .broken(let b):
      return m.current == b ? m : Memo(current: b, lastEvent: b.day, lastItem: b.item)
    case .fixed: return Memo(current: nil, lastEvent: m.lastEvent, lastItem: m.lastItem)
    // khoảng cách tính từ hôm Koa tự sửa, để đồ không hỏng nối đuôi nhau lúc người dùng vắng
    case .selfRepaired(_, let day): return Memo(current: nil, lastEvent: day, lastItem: m.lastItem)
    }
  }

  /// Thói quen theo ngày: bữa (kcal > 0), nước, giấc ngủ từ `daily_logs`; buổi tập từ lịch sử Gains.
  public static func history(daily: [JSONValue], sessions: Set<LocalDate>) -> [LocalDate: Set<Habit>] {
    var out: [LocalDate: Set<Habit>] = [:]
    for r in daily {
      guard let d = r["date"]?.stringValue.flatMap(LocalDate.init) else { continue }
      if (r["kcal"]?.doubleValue ?? 0) > 0 { out[d, default: []].insert(.meal) }
      if (r["water_ml"]?.doubleValue ?? 0) > 0 { out[d, default: []].insert(.water) }
      if (r["sleep_duration_min"]?.doubleValue ?? 0) > 0 { out[d, default: []].insert(.sleep) }
    }
    for d in sessions { out[d, default: []].insert(.workout) }
    return out
  }
}

extension KoaBreakage {
  /// Days the user logged as sick since `from` (`biometric_samples.illness_flag`): they are left out of the habit ratio.
  ///
  /// Ngày ghi ốm không tính vào thói quen: người ốm không ghi đủ là bình thường.
  public static func illQuery(userId: String, from: LocalDate, in tz: TimeZone) -> RowQuery {
    RowQuery(
      table: "biometric_samples", columns: "date_time",
      filters: [
        .eq("user_id", .string(userId)), .eq("illness_flag", .bool(true)),
        .gte("date_time", .string(DailyLog.dayRange(from, in: tz).start)),
      ])
  }

  public static func illDays(_ rows: [JSONValue], in tz: TimeZone) -> Set<LocalDate> {
    Set(rows.compactMap { $0["date_time"]?.stringValue.flatMap { EpochMillis(iso8601: $0) }.map { LocalDate($0, in: tz) } })
  }
}

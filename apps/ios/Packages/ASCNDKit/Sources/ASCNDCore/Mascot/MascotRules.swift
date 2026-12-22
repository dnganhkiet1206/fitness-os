import Foundation

/// Mascot room rules: prices, rewards and thresholds, locked by golden tests.
///
/// Luật của phòng linh vật (#527 Phase 7) — `native/src/lib/mascot-room.ts`
/// @ fac9ac2, chép từng con số. Golden: `mascot-golden.json`
/// (`tools/insights-golden/gen-mascot.mjs`, sinh bằng CHÍNH mã RN).
///
/// Quyền định giá nằm ở SERVER (`claim_quest_reward`, bảng `reward_prices` /
/// `shop_prices`): app không bao giờ gửi số xu, không
/// tự ghi sổ. Các con số ở đây chỉ để HIỆN và để tính XP / cấp từ sổ đã đọc
/// — đúng như RN (`xpForRefKey`).
public enum MascotRules {

  /// `claim_quest_reward` trả 0 khi khoá ĐÃ nhận rồi (KOA-T01, migration
  /// 20261119120000): giá thật luôn > 0 (`reward_prices CHECK coins > 0`), nên ≤ 0 nghĩa là
  /// "đã nhận ở lượt khác / máy khác" — không mừng, không cộng lại. Server cũ (trước
  /// migration) vẫn trả đủ giá khi trùng; khi đó dấu "đã nhận" trên máy là lớp chặn thứ hai.
  public static func isDuplicateClaim(_ amount: Int) -> Bool { amount <= 0 }

  public enum Quest: String, Sendable, Hashable, CaseIterable {
    case meal, workout, water, sleep, steps
    /// Ngày nghỉ (không có buổi trong lịch): ngủ đủ + 6 000 bước (#527 đợt 1).
    case recovery
  }

  public struct QuestDef: Sendable, Hashable {
    public let key: Quest
    /// Xu server trả (`reward_prices['quest:<key>']` — cùng số với RN).
    public let coins: Int
    public let xp: Int
    /// vi / en / es; `steps` có `{n}` = mục tiêu bước.
    let names: [String]

    public func name(_ lang: AppPreferences.Lang, stepsGoal: Int) -> String {
      let raw = switch lang {
      case .vi: names[0]
      case .en: names[1]
      case .es: names[2]
      }
      return raw.replacingOccurrences(of: "{n}", with: stepsGoal.formatted(.number.locale(Locale(identifier: lang.rawValue))))
    }
  }

  /// `DAILY_QUESTS` — khác RN có chủ đích (#527 đợt 1, Kiệt duyệt 20/10
  /// `koa-train-loop.html`): buổi tập là nhiệm vụ chính (45% XP, 41% xu của một
  /// ngày đủ, từ 31% / 25%); ngày nghỉ có nhiệm vụ chính riêng là hồi phục.
  /// Xu phải khớp `reward_prices` (migration `koa_train_loop_prices`).
  public static let dailyQuests: [QuestDef] = [
    QuestDef(key: .workout, coins: 35, xp: 40, names: ["Hoàn thành buổi tập hôm nay", "Finish today's workout", "Completa el entrenamiento de hoy"]),
    QuestDef(key: .recovery, coins: 20, xp: 25, names: ["Hồi phục: ngủ đủ + 6.000 bước", "Recover: sleep + 6,000 steps", "Recupera: sueño + 6.000 pasos"]),
    QuestDef(key: .meal, coins: 10, xp: 10, names: ["Ghi 1 bữa ăn", "Log a meal", "Registra una comida"]),
    QuestDef(key: .water, coins: 8, xp: 8, names: ["Đạt mục tiêu nước", "Hit your water target", "Alcanza tu objetivo de agua"]),
    QuestDef(key: .sleep, coins: 8, xp: 8, names: ["Ghi giấc ngủ", "Log your sleep", "Registra tu sueño"]),
    QuestDef(key: .steps, coins: 8, xp: 8, names: ["Đi {n} bước", "Walk {n} steps", "Camina {n} pasos"]),
  ]
  /// Số bước của nhiệm vụ hồi phục.
  public static let recoverySteps = 6000

  /// `ENERGY_SIGNALS`: năm tín hiệu của vòng năng lượng, theo thứ tự này.
  public static let energySignals: [Quest] = [.meal, .workout, .water, .sleep, .steps]

  /// `WEEKLY_BONUS_XP` — đường cũ `w:<id>`, chỉ còn để định giá sổ cũ.
  public static let weeklyBonusXp = 40
  /// `STREAK_XP`.
  public static let streakXp = 15
  /// `LEVEL_XP`: XP mỗi cấp.
  public static let levelXp = 120
  /// `FREEZE_MAX`: số băng chuỗi được giữ cùng lúc (server cũng chặn: `freeze limit`).
  public static let freezeMax = 2
  /// `FREEZE_PRICE` (= `CONSUMABLES.streak_freeze.price`, = `shop_prices`).
  public static let freezePrice = 150

  /// `streakCoins` — con số RN HIỆN cạnh dòng thưởng chuỗi.
  public static func streakCoins(_ streak: Int) -> Int { min(5 + streak * 2, 25) }

  /// Số xu server THẬT SỰ trả cho `d:<ngày>:streak`: `reward_prices['streak:max']`
  /// (`20260819120000_reward_amount_authority.sql`; hạ còn 15 ở migration `koa_train_loop_prices`, #527 đợt 1) — mọi độ dài
  /// chuỗi. Màn native hiện con số này (xem `MascotRoomController.streakBonus`).
  public static let streakPayout = 15

  /// `CHALLENGE_REWARD`: theo hạng thử thách tuần.
  public static let challengeReward: [String: (coins: Int, xp: Int)] = [
    "bronze": (25, 25), "silver": (50, 50), "gold": (80, 80), "platinum": (120, 120),
  ]

  /// `COLLECTIONS[].rewardXp` theo `set:<id>`.
  static let collectionXp: [String: Int] = [
    "gym": 60, "runner": 90, "tet": 60, "xmas": 60, "halloween": 60, "base": 40, "recover": 60, "winter": 60,
  ]

  /// `questRefKey`.
  public static func questRefKey(_ date: LocalDate, _ quest: Quest) -> String { "d:\(date):\(quest.rawValue)" }
  public static func streakRefKey(_ date: LocalDate) -> String { "d:\(date):streak" }
  /// `challengeRefKey`.
  public static func challengeRefKey(tier: String, weekStart: String, key: String) -> String {
    "ch:\(tier):\(weekStart):\(key)"
  }

  /// `xpForRefKey`: XP của một dòng sổ, đọc từ chính `ref_key` của nó. BẢNG
  /// DUY NHẤT của XP theo khoá — thêm không gian tên mới thì thêm luật và
  /// test (`MascotXpTableTests`) ở đây, không thì nó lặng lẽ 0 XP.
  ///
  /// Xu và XP đi hai đường khác nhau (R2-ECO-06): xu do SERVER trả theo
  /// `reward_prices` / `shop_prices`, XP do HÀM NÀY đọc từ `ref_key`. Đổi
  /// giá xu không đổi XP; hàm không đọc `amount` — ví (`MascotWallet`) cộng
  /// `xpCount * xpForRefKey` mỗi dòng. Các dòng dưới đây có xu nhưng 0 XP là
  /// có chủ đích, không phải thiếu sót — đổi chúng là quyết định sản phẩm.
  ///
  /// | Khoá | XP | Nguồn số |
  /// |---|---|---|
  /// | `w:<id>` | 40 | `weeklyBonusXp` — thưởng tuần đường cũ, chỉ còn để định giá sổ cũ |
  /// | `ch:<bậc>:<tuần>:<khoá>` | theo bậc | `challengeReward`: bronze 25, silver 50, gold 80, platinum 120. Chỉ đọc phần bậc; bậc lạ / thiếu bậc → 0. Thử thách tuần + Tuần của Koa (`ch:silver:…:koa_week` → 50) |
  /// | `set:<id>` | theo bộ | `collectionXp`: base 40, runner 90, các bộ khác 60. Bộ lạ → 0 |
  /// | `d:YYYY-MM-DD:streak` | 15 | `streakXp` |
  /// | `d:YYYY-MM-DD:<nhiệm vụ>` | theo nhiệm vụ | `dailyQuests`: workout 40, recovery 25, meal 10, water 8, sleep 8, steps 8. Ngày phải đúng dạng, chữ số ASCII; sai dạng → 0 |
  /// | `d:YYYY-MM-DD:overload` | 0 | Tăng tải: +20 xu +3 Gains, không XP |
  /// | `x:<việc>` | 0 | Khám phá app (`ExploreQuest`): chỉ xu, một lần |
  /// | `cc:<id>` | 0 | Thử thách cộng đồng: server ghi thẳng vào sổ, chỉ xu. `cc:` không rơi vào nhánh `ch:` |
  /// | `welcome` | 0 | Thưởng chào mừng: chỉ xu |
  /// | `buy:<món>`, `freeze:<uuid>` | 0 | Dòng TRỪ xu khi mua; mua không cộng XP, tiêu xu không hạ cấp |
  /// | Mọi khoá khác (kể cả `dev:`, rỗng) | 0 | So khớp phân biệt hoa thường (`D:` ≠ `d:`) |
  public static func xpForRefKey(_ refKey: String) -> Int {
    if refKey.hasPrefix("w:") { return weeklyBonusXp }
    if refKey.hasPrefix("ch:") {
      let parts = refKey.split(separator: ":", omittingEmptySubsequences: false)
      return parts.count > 1 ? challengeReward[String(parts[1])]?.xp ?? 0 : 0
    }
    if refKey.hasPrefix("set:") { return collectionXp[String(refKey.dropFirst(4))] ?? 0 }
    // `^d:\d{4}-\d{2}-\d{2}:(.+)$` — chữ số ASCII.
    let u = Array(refKey.utf8)
    guard u.count > 13, u[0] == UInt8(ascii: "d"), u[1] == UInt8(ascii: ":"), u[12] == UInt8(ascii: ":") else { return 0 }
    let digits = [2, 3, 4, 5, 7, 8, 10, 11]
    guard digits.allSatisfy({ (48...57).contains(u[$0]) }), u[6] == UInt8(ascii: "-"), u[9] == UInt8(ascii: "-") else {
      return 0
    }
    let tail = String(decoding: u[13...], as: UTF8.self)
    if tail == "streak" { return streakXp }
    return dailyQuests.first { $0.key.rawValue == tail }?.xp ?? 0
  }

  /// `levelFromXp`.
  public static func level(xp: Int) -> Int { Int((Double(xp) / Double(levelXp)).rounded(.down)) + 1 }

  public struct Rank: Sendable, Hashable {
    public let key: String
    /// Cấp đầu tiên thuộc hạng này.
    public let minLevel: Int
    /// Màu nhấn (`RANKS[].color`), "#rrggbb".
    public let colorHex: String
    let names: [String]

    public func name(_ lang: AppPreferences.Lang) -> String {
      switch lang {
      case .vi: names[0]
      case .en: names[1]
      case .es: names[2]
      }
    }
  }

  /// `RANKS` — khoá, cấp, màu như RN. Tên khác RN (20/10, Kiệt: "dùng thuật ngữ của
  /// gymbro", bỏ "Huyền thoại" / "Tối thượng"): tiếng lóng phòng gym, giữ nguyên
  /// tiếng Anh ở cả ba ngôn ngữ như dân tập vẫn gọi.
  public static let ranks: [Rank] = [
    Rank(key: "rookie", minLevel: 1, colorHex: "#8b93a4", names: ["Newbie", "Newbie", "Newbie"]),
    Rank(key: "active", minLevel: 5, colorHex: "#2bf5a8", names: ["Gym Rat", "Gym Rat", "Gym Rat"]),
    Rank(key: "prime", minLevel: 10, colorHex: "#3ba6ff", names: ["Lifter", "Lifter", "Lifter"]),
    Rank(key: "peak", minLevel: 20, colorHex: "#b07de0", names: ["Swole", "Swole", "Swole"]),
    Rank(key: "apex", minLevel: 35, colorHex: "#e08a3a", names: ["Beast", "Beast", "Beast"]),
    Rank(key: "legend", minLevel: 55, colorHex: "#ffd93d", names: ["Mass Monster", "Mass Monster", "Mass Monster"]),
  ]

  /// `rankForLevel`: hạng cao nhất mà cấp đã chạm; dưới cấp 1 vẫn là hạng đầu.
  public static func rank(level: Int) -> Rank {
    ranks.last { level >= $0.minLevel } ?? ranks[0]
  }

  /// `nextRank`: hạng kế tiếp, `nil` ở hạng cuối.
  public static func nextRank(level: Int) -> Rank? { ranks.first { $0.minLevel > level } }

  /// Câu dưới vòng năng lượng (`mascot-room.tsx:410–417`).
  public enum EnergyHeadline: String, Sendable, Hashable {
    case empty, low, mid, full
  }

  public static func energyHeadline(_ count: Int) -> EnergyHeadline {
    if count == 0 { return .empty }
    if count >= energySignals.count { return .full }
    return count >= 3 ? .mid : .low
  }

  /// Hạng → bậc pháo hoa (`RANK_TIER`), cho màn chúc mừng lên hạng.
  public static func celebrationTier(_ rankKey: String) -> String {
    ["rookie": "bronze", "active": "bronze", "prime": "silver", "peak": "gold", "apex": "platinum", "legend": "platinum"][
      rankKey] ?? "gold"
  }
}

/// What kind of day today is for Koa's quests.
///
/// Hôm nay là loại ngày nào cho nhiệm vụ của Koa (Kiệt duyệt 03/11).
public enum QuestDay: Sendable, Hashable {
  /// Có buổi trong lịch, hay hôm nay đã tập (kể cả buổi tự do, bài tự tạo ngoài lịch).
  case training
  /// Ngày nghỉ theo lịch, hay lần đổi buổi sang nghỉ được tính như ngày nghỉ trong tuần.
  case rest
  /// Từ lần đổi buổi sang nghỉ thứ hai trong tuần: không có nhiệm vụ tập lẫn hồi phục.
  case extraSwap
  /// The user said they are ill. Only what helps recovery counts: no session, no step targets.
  ///
  /// Đang ốm (22/12): chỉ còn bữa ăn, nước, giấc ngủ, đúng ba việc ở Hôm nay. Không đòi tập, không đòi bước.
  case ill
  /// Chưa lên lịch (tập tự do): không có ngày nghỉ hay đổi buổi; giữ nhiệm vụ tập mỗi ngày.
  case unscheduled

  /// Số lần mỗi tuần được đổi buổi sang nghỉ mà vẫn như ngày nghỉ thường. WHO 2020 / ACSM: tập
  /// sức mạnh ít nhất 2 ngày mỗi tuần, nên đổi nhiều hơn là bỏ lịch chứ không còn là nghỉ.
  public static let swapsPerWeek = 1

  /// Các ngày trong tuần của `date` có buổi trong lịch mẫu nhưng bị đổi thành nghỉ (không phải dời).
  public static func swaps(in library: TemplateSnapshot, weekOf date: LocalDate) -> [LocalDate] {
    let monday = WeeklyChallenges.weekStart(date)
    let scheduled = Set(library.routine.filter { !$0.isRest && !($0.templateId ?? "").isEmpty }.map(\.dayOfWeek))
    return library.overrides
      .filter { o in
        o.isRest && o.movedTo == nil && o.date >= monday && o.date < monday.adding(days: 7)
          && scheduled.contains(WorkoutPlanning.routineIndex(o.date))
      }
      .map(\.date).sorted()
  }

  /// `plan` is today's plan when it is known: being ill or on a pause outranks the schedule, unless the user trained
  /// anyway.
  ///
  /// Ốm hay tạm nghỉ thắng lịch tập (22/12: trước phòng Koa vẫn đếm nhiệm vụ tập trong khi Hôm nay đã bỏ). Tạm nghỉ
  /// là một ngày nghỉ, có nhiệm vụ hồi phục.
  public static func of(
    library: TemplateSnapshot?, date: LocalDate, trainedToday: Bool, plan: DailyPlan.Result? = nil
  ) -> QuestDay {
    if !trainedToday, KoaMood.planUnwell(plan) { return plan?.reason == .ill ? .ill : .rest }
    guard let library else { return .unscheduled }
    let hasSchedule = library.routine.contains { !$0.isRest && !($0.templateId ?? "").isEmpty }
    guard hasSchedule else { return .unscheduled }
    if trainedToday || library.plan(for: date, today: date).template != nil { return .training }
    let swaps = swaps(in: library, weekOf: date)
    if let i = swaps.firstIndex(of: date), i >= swapsPerWeek { return .extraSwap }
    return .rest
  }
}

extension MascotRules {
  /// Nhiệm vụ nào tính hôm nay. Ngày nghỉ (theo lịch, hay vừa đổi thành nghỉ): hồi phục THAY buổi
  /// tập, không cộng thêm (03/11, Kiệt: đổi sang ngày nghỉ mà nhiệm vụ Koa không đổi). Bước và hồi
  /// phục cần đã từng có số bước. Một luật cho cả phòng Koa và bộ tự nhận thưởng.
  public static func counts(_ q: Quest, day: QuestDay, stepsEverRecorded: Bool) -> Bool {
    switch q {
    case .workout: day == .training || day == .unscheduled
    case .recovery: day == .rest && stepsEverRecorded
    case .steps: day != .ill && stepsEverRecorded
    default: true
    }
  }
}

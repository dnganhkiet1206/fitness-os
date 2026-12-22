public import ASCNDCore
import Foundation
import Supabase

/// Reads for the mascot room; every call carries the session's user.
///
/// Đọc cho phòng linh vật (#527 Phase 7) — cùng truy vấn với RN
/// (`use-mascot-room.ts`, `use-daily-quests.ts`, `use-extras.ts`), mọi truy vấn
/// lọc `user_id` của phiên (RLS cũng chỉ cho đọc hàng của mình).
public struct SupabaseMascotSource: MascotSource {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  struct LedgerDTO: Decodable, Sendable {
    let amount: Int
    let ref_key: String?
  }

  /// `useMascotWallet`: `mascot_transactions.select('amount, ref_key')`.
  ///
  /// Round 3 (AUD-28): đọc ví GỘP ở server (`mascot_wallet()`): số dư, XP theo
  /// loại khoá, khoá đã nhận gần đây — một lượt nhỏ, không bị `max_rows` của
  /// PostgREST cắt lặng lẽ khi sổ dài. Server chưa có hàm ấy (migration chưa áp,
  /// `PGRST202`) thì đọc cả sổ như trước.
  public func ledger(userId: String) async throws -> [LedgerRow] {
    do {
      let wallet: WalletDTO = try await client.rpc("mascot_wallet").execute().value
      return wallet.rows
    } catch let e as PostgrestError where e.code == "PGRST202" {
      let rows: [LedgerDTO] = try await client.from("mascot_transactions")
        .select("amount, ref_key")
        .eq("user_id", value: userId)
        .execute().value
      // KOA-T51: sổ dài bị `max_rows` cắt LẶNG LẼ, thứ tự tuỳ ý — dòng "welcome" có thể rơi ra ngoài, app
      // tưởng chưa nhận rồi nhận lại + mừng lại. Hỏi riêng khoá ấy (một dòng, có chỉ mục `ref_key`).
      var out = rows.map { LedgerRow(amount: $0.amount, refKey: $0.ref_key) }
      if !out.contains(where: { $0.refKey == "welcome" }) {
        let welcome: [LedgerDTO] = try await client.from("mascot_transactions")
          .select("amount, ref_key")
          .eq("user_id", value: userId)
          .eq("ref_key", value: "welcome")
          .limit(1)
          .execute().value
        out += welcome.map { LedgerRow(amount: $0.amount, refKey: $0.ref_key) }
      }
      return out
    }
  }

  /// `mascot_wallet()` → các dòng `LedgerRow` mà `MascotWallet` cộng ra đúng số
  /// dư, XP và tập khoá đã nhận.
  struct WalletDTO: Decodable, Sendable {
    struct XpClass: Decodable, Sendable {
      let key: String
      let n: Int
    }
    let balance: Int
    let xp: [XpClass]
    let claimed: [String]

    var rows: [LedgerRow] {
      [LedgerRow(amount: balance, refKey: nil)]
        + xp.map { LedgerRow(amount: 0, refKey: $0.key, xpCount: $0.n, claimsKey: false) }
        + claimed.map { LedgerRow(amount: 0, refKey: $0, xpCount: 0) }
    }
  }

  struct DateDTO: Decodable, Sendable {
    let date: String
  }

  /// `useDailyStreak`: ngày đã ghi, mới → cũ (`LOGGED_DAY_FILTER`, `STREAK_WINDOW`).
  public func loggedDates(userId: String, limit: Int) async throws -> [LocalDate] {
    let rows: [DateDTO] = try await client.from("daily_logs")
      .select("date")
      .eq("user_id", value: userId)
      .or(Streak.loggedDayFilter)
      .order("date", ascending: false)
      .limit(limit)
      .execute().value
    return rows.compactMap { LocalDate(String($0.date.prefix(10))) }
  }

  struct FreezeDTO: Decodable, Sendable {
    let used_on: String?
  }

  /// `streak_freezes.select('used_on')`.
  public func freezes(userId: String) async throws -> [FreezeRow] {
    let rows: [FreezeDTO] = try await client.from("streak_freezes")
      .select("used_on")
      .eq("user_id", value: userId)
      .execute().value
    return rows.map { FreezeRow(usedOn: $0.used_on.flatMap { LocalDate(String($0.prefix(10))) }) }
  }

  struct ChallengeDTO: Decodable, Sendable {
    let id: JSONValue
    let challenge_key: String
    let title: String?
    let completed: Bool?
    let reward_tier: String?
  }

  /// `useWeeklyChallenges`: tuần bắt đầu Thứ Hai, theo thứ tự tạo.
  public func weeklyChallenges(userId: String, weekStart: LocalDate) async throws -> [WeeklyChallenge] {
    let rows: [ChallengeDTO] = try await client.from("weekly_challenges")
      .select("id, challenge_key, title, completed, reward_tier")
      .eq("user_id", value: userId)
      .eq("week_start", value: weekStart.description)
      .order("created_at", ascending: true)
      .execute().value
    return rows.map { r in
      let id = r.id.stringValue ?? r.id.doubleValue.map { String(Int($0)) } ?? r.challenge_key
      return WeeklyChallenge(
        id: id, key: r.challenge_key, title: r.title ?? r.challenge_key, completed: r.completed ?? false,
        rewardTier: r.reward_tier)
    }
  }

  /// `useAwards` — màn chỉ hiện SỐ huy hiệu, nên chỉ đếm.
  public func awardCount(userId: String) async throws -> Int {
    let response = try await client.from("awards")
      .select("id", head: true, count: .exact)
      .eq("user_id", value: userId)
      .execute()
    return response.count ?? 0
  }

  struct StepsDTO: Decodable, Sendable {
    let steps: JSONValue?
  }

  struct WaterDTO: Decodable, Sendable {
    let amount_ml: JSONValue?
  }

  struct TargetDTO: Decodable, Sendable {
    let water_target_ml: JSONValue?
  }

  struct SleepDTO: Decodable, Sendable {
    let id: JSONValue?
  }

  /// `use-daily-quests.ts`: nhật ký ngày, nước, giấc ngủ, mục tiêu nước, nguồn bước.
  public func dailySignals(userId: String, date: LocalDate) async throws -> DailySignals {
    let day = date.description
    // `localDayRangeISO` — cùng hàm với lượt dựng `daily_logs` (#552).
    let range = DailyLog.dayRange(date, in: .current)
    async let log: [JSONValue] = client.from("daily_logs")
      .select("kcal, workout_count, sleep_duration_min, steps")
      .eq("user_id", value: userId)
      .eq("date", value: day)
      .limit(1)
      .execute().value
    async let water: [WaterDTO] = client.from("water_logs")
      .select("amount_ml")
      .eq("user_id", value: userId)
      .eq("date", value: day)
      .execute().value
    async let sleep: [SleepDTO] = client.from("sleep_logs")
      .select("id")
      .eq("user_id", value: userId)
      .gte("waketime", value: range.start)
      .lt("waketime", value: range.end)
      .limit(1)
      .execute().value
    async let target: [TargetDTO] = client.from("profiles")
      .select("water_target_ml")
      .eq("user_id", value: userId)
      .limit(1)
      .execute().value
    async let stepsEver: [StepsDTO] = client.from("daily_logs")
      .select("steps")
      .eq("user_id", value: userId)
      .gt("steps", value: 0)
      .limit(1)
      .execute().value
    // `daily_logs.workout_count` đếm cả đi bộ của Apple Health; đọc loại buổi để tách ra (22/12).
    async let trained: [JSONValue] = client.from("workout_sessions")
      .select("source, template_name")
      .eq("user_id", value: userId)
      .gte("date_time", value: range.start)
      .lt("date_time", value: range.end)
      .execute().value
    let (l, w, s, t, e) = try await (log, water, sleep, target, stepsEver)
    let today = KoaGainsSync.count(try await trained)
    let row = l.first
    return DailySignals(
      kcal: Self.number(row?["kcal"]),
      // vẫn chờ `daily_logs` dựng xong mới tính là xong: server trả thưởng theo hàng ấy
      workoutCount: Self.number(row?["workout_count"]).map { min($0, Double(today.sessions)) },
      sleepMinutes: Self.number(row?["sleep_duration_min"]), steps: Self.number(row?["steps"]),
      hasSleepRow: !s.isEmpty, waterMl: w.reduce(0) { $0 + (Self.number($1.amount_ml) ?? 0) },
      waterTargetMl: Self.number(t.first?.water_target_ml), stepsEverRecorded: !e.isEmpty,
      walks: today.walks)
  }

  /// `Number(x)` khoan dung: số, hoặc chuỗi số (cột `numeric`).
  static func number(_ v: JSONValue?) -> Double? {
    switch v {
    case .number(let n)?: n
    case .string(let s)?: Double(s)
    default: nil
    }
  }
}

/// The two economy RPCs — the server prices, checks balance and blocks duplicates; the app never sends
/// coin amounts.
///
/// Hai RPC kinh tế — server định giá, kiểm số dư, chặn trùng. App không gửi số xu.
public struct SupabaseMascotEconomy: MascotEconomy {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  struct ClaimParams: Encodable, Sendable {
    let p_ref_key: String
    let p_reason: String
  }

  public func claimReward(refKey: String, reason: String) async throws -> Int {
    do {
      return try await client.rpc("claim_quest_reward", params: ClaimParams(p_ref_key: refKey, p_reason: reason))
        .execute().value
    } catch {
      throw Self.failure(error)
    }
  }

  struct CleanParams: Encodable, Sendable {
    let p_day: String
  }

  /// `clean_koa_room(p_day)` (#527 phần 5): trừ 30 xu, mỗi ngày một lần → số dư sau đó.
  public func cleanKoaRoom(day: String) async throws -> Int {
    do {
      return try await client.rpc("clean_koa_room", params: CleanParams(p_day: day)).execute().value
    } catch {
      throw Self.failure(error)
    }
  }

  /// Thông điệp `RAISE EXCEPTION` của các hàm SQL → lỗi có tên.
  static func failure(_ error: any Error) -> MascotFailure {
    if NetworkFailure.isOffline(error) { return .offline }
    guard let e = error as? PostgrestError else { return .server(code: nil) }
    return failure(message: e.message, code: e.code)
  }

  /// Cụm chữ trong `RAISE EXCEPTION` của các hàm kinh tế → lỗi có tên. MỘT bảng (KOA-T53): test
  /// `MascotRaiseContractTests` đọc thẳng `supabase/migrations/` và khẳng định mỗi cụm còn nằm trong một câu
  /// `RAISE` — sửa câu chữ SQL mà quên app thì test đỏ, không lặng lẽ thành `.server`. (Chuyển hẳn sang
  /// ERRCODE cần migration + deploy, như `claim_community_challenge`; chưa làm.)
  static let raisePhrases: [(phrase: String, failure: MascotFailure)] = [
    ("not signed in", .notSignedIn),
    ("insufficient coins", .insufficientCoins),
    ("freeze limit", .freezeLimit),
    ("daily reward ceiling", .dailyCeiling),
    ("unknown reward", .unknownReward),
    ("already owned", .alreadyOwned),
    ("unknown item", .unknownItem),
  ]

  static func failure(message: String, code: String?) -> MascotFailure {
    let m = message.lowercased()
    return raisePhrases.first { m.contains($0.phrase) }?.failure ?? .server(code: code)
  }
}

/// Shop wardrobe: buy through RPC (server prices), equip / unequip.
///
/// Tủ đồ của cửa hàng (#527) — `useMascotInventory`, `useBuyItem`,
/// `useToggleEquip` (`use-mascot-room.ts`). Mua qua RPC (server định giá); mặc /
/// cởi là UPDATE cột `equipped` của hàng của mình (RLS + trigger chặn đổi
/// `item_key` / `user_id`).
public struct SupabaseMascotWardrobe: MascotWardrobe {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  struct InventoryDTO: Decodable, Sendable {
    let item_key: String
    let equipped: Bool?
  }

  struct BuyParams: Encodable, Sendable {
    let p_item_key: String
  }

  public func inventory(userId: String) async throws -> [InventoryRow] {
    let rows: [InventoryDTO] = try await client.from("mascot_inventory")
      .select("item_key, equipped")
      .eq("user_id", value: userId)
      .execute().value
    return rows.map { InventoryRow(itemKey: $0.item_key, equipped: $0.equipped ?? false) }
  }

  struct BuyWearParams: Encodable, Sendable {
    let p_item_key: String
    let p_unequip: [String]
  }

  struct WornParams: Encodable, Sendable {
    let p_on: String?
    let p_off: [String]

    enum CodingKeys: String, CodingKey { case p_on, p_off }

    /// `p_on` luôn có mặt (null khi cởi): bỏ khoá thì PostgREST không tìm thấy hàm hai tham số
    /// (PGRST202) và cởi đồ rơi về đường cũ không nguyên khối (Devin #967).
    func encode(to encoder: any Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      if let p_on { try c.encode(p_on, forKey: .p_on) } else { try c.encodeNil(forKey: .p_on) }
      try c.encode(p_off, forKey: .p_off)
    }
  }

  /// Server chưa có hàm (PostgREST `PGRST202`): migration KOA-T18/T19 chưa deploy → đường cũ.
  static func missingFunction(_ error: any Error) -> Bool { (error as? PostgrestError)?.code == "PGRST202" }

  public func buy(itemKey: String, unequip: [String]) async throws -> Int {
    do {
      return try await client.rpc(
        "buy_and_wear_mascot_item", params: BuyWearParams(p_item_key: itemKey, p_unequip: unequip)
      ).execute().value
    } catch where Self.missingFunction(error) {
      do {
        let left: Int = try await client.rpc("buy_mascot_item", params: BuyParams(p_item_key: itemKey)).execute().value
        if !unequip.isEmpty, let uid = try? await client.auth.session.user.id.uuidString.lowercased() {
          _ = try? await setWornDirect(userId: uid, on: nil, off: unequip)
        }
        return left
      } catch {
        throw Self.buyFailure(error)
      }
    } catch {
      throw Self.buyFailure(error)
    }
  }

  /// Lỗi của đường mua: trùng khoá (23505 — hai lượt mua chạy chồng, server cũ) là "đã có"
  /// (KOA-T18), không phải lỗi máy chủ chung.
  static func buyFailure(_ error: any Error) -> MascotFailure {
    if (error as? PostgrestError)?.code == "23505" { return .alreadyOwned }
    return SupabaseMascotEconomy.failure(error)
  }

  /// Đặt cả nhóm nguyên khối (`set_mascot_worn`, KOA-T19). Server chưa có hàm → hai lệnh cũ.
  public func setWorn(userId: String, on: String?, off: [String]) async throws -> Bool {
    do {
      return try await client.rpc("set_mascot_worn", params: WornParams(p_on: on, p_off: off)).execute().value
    } catch where Self.missingFunction(error) {
      return try await setWornDirect(userId: userId, on: on, off: off)
    } catch {
      throw SupabaseMascotEconomy.failure(error)
    }
  }

  /// Đường cũ (trước migration 20261120120000): hai UPDATE trên hàng của mình.
  func setWornDirect(userId: String, on: String?, off: [String]) async throws -> Bool {
    do {
      var found = true
      if let on {
        // Trả hàng để biết món còn trong kho (`'gone'` của RN khi 0 hàng).
        let rows: [InventoryDTO] = try await client.from("mascot_inventory")
          .update(["equipped": true])
          .eq("user_id", value: userId)
          .eq("item_key", value: on)
          .select("item_key, equipped")
          .execute().value
        found = !rows.isEmpty
      }
      if !off.isEmpty {
        _ = try await client.from("mascot_inventory")
          .update(["equipped": false])
          .eq("user_id", value: userId)
          .in("item_key", values: off)
          .execute()
      }
      return found
    } catch {
      throw SupabaseMascotEconomy.failure(error)
    }
  }
}

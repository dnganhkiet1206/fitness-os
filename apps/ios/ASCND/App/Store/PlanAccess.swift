import ASCNDCore
import Foundation
import Observation

/// Who may use a paid feature right now — the server tier plus the local weekly AI tally.
///
/// The server is the authority (Phase 0-D): `ai_gate` reads `current_tier()`
/// and denies past the plan limit no matter what this mirror says. This type
/// only decides what the UI shows before the call:
/// - the tier is the one `AppServices` read from `current_tier()` — never
///   inferred from a StoreKit transaction; unreadable falls back to this
///   account's last server answer for a week (`RememberedTier`), then free;
/// - the lock is on only once the store is configured (a way to buy exists)
///   or a Debug tier is forced; see `TierPlan.enforcedWhenStoreConfigured`;
/// - sign-out / account switch clears the tally and the tier, so the next
///   account never inherits the previous account's allowance or plan.
///
/// Khoá tính năng theo gói (Kiệt duyệt 05/12, Phase 0-D nối server): lượt AI
/// của gói Free đếm trên máy (ngày dùng, giữ 14 ngày) chỉ để hiện "2/3 lượt
/// tuần này" — hạn mức thật do `ai_gate` đếm ở server.
@MainActor
@Observable
final class PlanAccess {
  static let shared = PlanAccess()

  private let defaults: UserDefaults
  private static let usesKey = "plan.aiUses"
  private static let forcedKey = "lab.forcedTier"
  private static let lastKey = "plan.lastTier"

  /// Ngày đã dùng một lượt AI có khoá (chụp món / đo mỡ).
  private(set) var uses: [LocalDate]
  /// Gói giả của bản Debug; `nil` = không ép.
  private(set) var forcedTier: PurchaseTier?
  /// Gói server trả về qua `current_tier()`; chưa đọc được thì Free.
  private(set) var serverTier: PurchaseTier = .free
  /// Tài khoản mà `serverTier` thuộc về; `nil` = chưa đọc cho ai / đã đăng
  /// xuất. Gói không có chủ thì không dùng để mở khoá cho người đang xem.
  private(set) var serverTierUserId: String?
  /// Cửa hàng đã cấu hình product hợp lệ (có đường mua) hay chưa.
  private(set) var storeConfigured = false

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    uses = (defaults.stringArray(forKey: Self.usesKey) ?? []).compactMap(LocalDate.init)
    #if DEBUG
      forcedTier = defaults.string(forKey: Self.forcedKey).flatMap(PurchaseTier.init(serverValue:))
    #else
      forcedTier = nil
    #endif
  }

  /// Khoá đang có hiệu lực: cửa hàng đã mở, hoặc Debug ép gói giả.
  var enforced: Bool {
    forcedTier != nil || (TierPlan.enforcedWhenStoreConfigured && storeConfigured)
  }

  /// Gói dùng để quyết định khoá: gói giả của Debug, không thì gói server.
  var tier: PurchaseTier { forcedTier ?? serverTier }

  var today: LocalDate { LocalDate(EpochMillis(Date()), in: .current) }

  var usedThisWeek: Int { TierPlan.usedThisWeek(uses, today: today) }

  /// `AppServices` nối kết quả đọc `current_tier()` và cấu hình cửa hàng vào,
  /// kèm chủ của lượt đọc đó: gói luôn đi cùng tài khoản đã đọc ra nó.
  func apply(serverTier: PurchaseTier, storeConfigured: Bool, userId: String?) {
    self.serverTier = serverTier
    self.serverTierUserId = userId
    self.storeConfigured = storeConfigured
  }

  /// Server vừa trả lời: nhớ lại cho lúc mất mạng.
  func remember(_ tier: PurchaseTier, userId: String) {
    let last = RememberedTier(userId: userId, tier: tier, readAt: EpochMillis(Date()))
    defaults.set(try? JSONEncoder().encode(last), forKey: Self.lastKey)
  }

  /// Gói dùng khi không đọc được server.
  func remembered(userId: String?) -> PurchaseTier {
    let last = defaults.data(forKey: Self.lastKey).flatMap { try? JSONDecoder().decode(RememberedTier.self, from: $0) }
    return RememberedTier.fallback(last, userId: userId, now: EpochMillis(Date()))
  }

  /// Đăng xuất / đổi tài khoản: lượt đã dùng, gói server và gói giả của người
  /// vừa rời đi không sang người sau.
  func clearUserScoped() {
    uses = []
    serverTier = .free
    serverTierUserId = nil
    forcedTier = nil
    defaults.removeObject(forKey: Self.usesKey)
    defaults.removeObject(forKey: Self.forcedKey)
    defaults.removeObject(forKey: Self.lastKey)
  }

  func access(_ feature: PremiumFeature) -> TierPlan.Access {
    guard enforced else { return .included }
    return TierPlan.access(feature, tier: tier, usedThisWeek: usedThisWeek)
  }

  /// Một lượt AI có khoá vừa chạy xong (chỉ đếm khi khoá có hiệu lực và gói là Free).
  func recordUse(_ feature: PremiumFeature) {
    guard enforced, feature.usesFreeAIAllowance, !TierPlan.includes(feature, tier: tier) else { return }
    let cutoff = today.adding(days: -14)
    uses = (uses + [today]).filter { $0 >= cutoff }
    defaults.set(uses.map(\.description), forKey: Self.usesKey)
  }

  #if DEBUG
    func force(_ tier: PurchaseTier?) {
      forcedTier = tier
      defaults.set(tier?.rawValue, forKey: Self.forcedKey)
    }

    func resetUses() {
      uses = []
      defaults.removeObject(forKey: Self.usesKey)
    }
  #endif
}

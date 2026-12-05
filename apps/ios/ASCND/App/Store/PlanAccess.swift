import ASCNDCore
import Foundation
import Observation

/// Who may use a paid feature right now — `TierPlan` plus the local weekly AI tally.
///
/// Khoá tính năng theo gói (Kiệt duyệt 05/12). Chỉ là khoá GIAO DIỆN: khoá thật phải nằm
/// ở server (`claim_ai_call` đọc `entitlements`), nên:
/// - bản Release chưa khoá gì (`TierPlan.enforcedInRelease == false`) — mọi lần chạm là
///   `.included`;
/// - bản Debug khoá khi chọn "Gói giả" ở màn Gói (Free / Plus / Max) để thử luồng khoá.
///
/// Lượt AI của gói Free đếm trên máy (ngày dùng, giữ 14 ngày) — chỉ để hiện "2/3 lượt tuần
/// này", không phải hạn mức thật.
@MainActor
@Observable
final class PlanAccess {
  static let shared = PlanAccess()

  private let defaults: UserDefaults
  private static let usesKey = "plan.aiUses"
  private static let forcedKey = "lab.forcedTier"

  /// Ngày đã dùng một lượt AI có khoá (chụp món / đo mỡ).
  private(set) var uses: [LocalDate]
  /// Gói giả của bản Debug; `nil` = không ép, không khoá.
  private(set) var forcedTier: PurchaseTier?

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    uses = (defaults.stringArray(forKey: Self.usesKey) ?? []).compactMap(LocalDate.init)
    #if DEBUG
      forcedTier = defaults.string(forKey: Self.forcedKey).flatMap(PurchaseTier.init(serverValue:))
    #else
      forcedTier = nil
    #endif
  }

  /// Khoá đang có hiệu lực (Release: chỉ khi server cũng khoá).
  var enforced: Bool { TierPlan.enforcedInRelease || forcedTier != nil }

  /// Gói dùng để quyết định khoá: gói giả của Debug, không thì Free.
  var tier: PurchaseTier { forcedTier ?? .free }

  var today: LocalDate { LocalDate(EpochMillis(Date()), in: .current) }

  var usedThisWeek: Int { TierPlan.usedThisWeek(uses, today: today) }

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

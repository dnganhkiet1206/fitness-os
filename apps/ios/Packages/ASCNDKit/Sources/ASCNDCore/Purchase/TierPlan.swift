import Foundation

/// A paid feature and the tier that unlocks it.
///
/// Only features that cost money to run (AI calls) or are extras are listed. Logging (workouts,
/// meals by hand or barcode, sleep, weight, measurements), Daily Plan, Koa, friends' rooms and
/// Apple Health stay free on every tier — locking data entry would cost users and data.
///
/// Tính năng trả phí (Kiệt duyệt 05/12, mock `docs/design/mocks/sleep-log-and-plans.html`).
/// Đây là bảng GIẢ ĐỊNH để định hướng: chưa có product trên App Store Connect, và khoá thật
/// phải nằm ở server (`ai_gate` đọc `current_tier()`) — xem `TierPlan.enforcedWhenStoreConfigured`.
public enum PremiumFeature: String, Sendable, Hashable, CaseIterable {
  /// Chụp món, AI tính kcal (`scan-food`).
  case scanFood
  /// Ước tính % mỡ từ ảnh tiến trình (`body-check`).
  case bodyCheck
  /// Tóm tắt tuần bằng AI (tập + ăn + ngủ). Bản tổng kết không AI vẫn miễn phí.
  case weeklyAISummary
  /// Trend presentation beyond 90 days. Raw history and the privacy data
  /// export (including its CSV files) stay free on every tier.
  case longTrends
  /// Full 3D exercise library. Reserved for Max, but not advertised until
  /// a Release build can actually deliver it; Debug 3D stays ungated.
  case full3DLibrary

  /// The lowest tier that includes this feature with no weekly cap.
  ///
  /// Gói thấp nhất có tính năng này (không giới hạn tuần).
  public var requiredTier: PurchaseTier {
    switch self {
    case .scanFood, .bodyCheck, .weeklyAISummary, .longTrends: .plus
    case .full3DLibrary: .max
    }
  }

  /// Tính năng AI: gói Free dùng chung hạn mức tuần (`TierPlan.freeWeeklyAI`).
  public var usesFreeAIAllowance: Bool { self == .scanFood || self == .bodyCheck }
}

/// What each tier unlocks, its daily AI limits and the hypothetical prices shown before the
/// store opens.
///
/// Bảng quyền lợi theo gói. Giá giả định chỉ để hiện trên màn Gói khi cửa hàng chưa mở
/// (luôn kèm nhãn "giá giả định"); khi có product thật thì giá lấy từ StoreKit.
public enum TierPlan {
  /// Features the paywall may advertise in a Release build today.
  /// `full3DLibrary` is excluded until Release 3D delivery exists.
  public static let advertisedFeatures: [PremiumFeature] = [
    .scanFood, .bodyCheck, .weeklyAISummary, .longTrends,
  ]

  /// Free: 3 lượt AI mỗi tuần (thứ Hai → Chủ nhật), dùng chung cho chụp món và đo mỡ.
  public static let freeWeeklyAI = 3

  /// Lượt AI mỗi ngày của gói trả phí (giới hạn sử dụng hợp lý, như `claim_ai_call`).
  public static func dailyAI(_ tier: PurchaseTier) -> Int? {
    switch tier {
    case .free: nil
    case .plus: 20
    case .max: 40
    }
  }

  /// Whether `tier` includes `feature` outright (no weekly allowance needed).
  ///
  /// Gói có sẵn tính năng (không cần tính lượt tuần).
  public static func includes(_ feature: PremiumFeature, tier: PurchaseTier) -> Bool {
    rank(tier) >= rank(feature.requiredTier)
  }

  /// The decision for one tap on a gated feature.
  ///
  /// Kết quả một lần chạm vào tính năng có khoá.
  public enum Access: Sendable, Hashable {
    /// Gói có sẵn tính năng.
    case included
    /// Gói Free, còn `remaining` lượt AI tuần này (tính cả lượt sắp dùng).
    case freeAllowance(remaining: Int)
    /// Hết lượt / gói không có → mở thẻ khoá, gợi ý `upgrade`.
    case locked(upgrade: PurchaseTier)
  }

  /// `usedThisWeek`: số lượt AI Free đã dùng trong tuần hiện tại.
  public static func access(_ feature: PremiumFeature, tier: PurchaseTier, usedThisWeek: Int) -> Access {
    if includes(feature, tier: tier) { return .included }
    if feature.usesFreeAIAllowance, tier == .free {
      let left = freeWeeklyAI - max(0, usedThisWeek)
      if left > 0 { return .freeAllowance(remaining: left) }
    }
    return .locked(upgrade: feature.requiredTier)
  }

  /// The client lock mirrors the server gate once the store is configured.
  ///
  /// Phase 0-D put the tier limits in `ai_gate` (server-authoritative). The
  /// client still must not lock before there is a way to buy: with no valid
  /// product IDs configured the paywall is closed, so locking would strand
  /// free accounts. Once products are configured, the mirror turns on — and
  /// that configuration must ship together with the `ai_gate` migration
  /// deploy, never before it. Debug builds also lock when a tier is forced.
  ///
  /// Chỉ khoá khi cửa hàng đã cấu hình product (có đường mua) và migration
  /// `ai_gate` đã deploy cùng lúc. Bản Debug: khoá thêm khi Lab ép gói giả.
  public static let enforcedWhenStoreConfigured = true

  /// Giá giả định (VND), theo chu kỳ.
  public enum Period: String, Sendable, Hashable, CaseIterable { case month, year }

  public static func hypotheticalPrice(_ tier: PurchaseTier, _ period: Period) -> Int? {
    switch (tier, period) {
    case (.free, _): nil
    case (.plus, .month): 99_000
    case (.plus, .year): 749_000
    case (.max, .month): 189_000
    case (.max, .year): 1_490_000
    }
  }

  /// Giá năm chia 12, làm tròn xuống trăm đồng.
  public static func perMonth(yearPrice: Int) -> Int { yearPrice / 12 / 100 * 100 }

  /// Phần trăm tiết kiệm của gói năm so với 12 tháng lẻ, làm tròn.
  public static func yearlySaving(_ tier: PurchaseTier) -> Int? {
    guard let m = hypotheticalPrice(tier, .month), let y = hypotheticalPrice(tier, .year), m > 0 else { return nil }
    return Int((1 - Double(y) / Double(m * 12)) * 100 + 0.5)
  }

  /// Monday of the week containing `day` — start of the Free AI allowance week.
  ///
  /// Thứ Hai của tuần chứa `day` — tuần tính lượt AI Free.
  public static func weekStart(_ day: LocalDate) -> LocalDate {
    // daysSinceEpoch 0 = Thursday 1970-01-01 → Monday offset 3.
    let w = ((day.daysSinceEpoch + 3) % 7 + 7) % 7
    return day.adding(days: -w)
  }

  /// Số lượt trong `uses` (ngày dùng) rơi vào tuần của `today`.
  public static func usedThisWeek(_ uses: [LocalDate], today: LocalDate) -> Int {
    let start = weekStart(today)
    let end = start.adding(days: 7)
    return uses.filter { $0 >= start && $0 < end }.count
  }

  private static func rank(_ t: PurchaseTier) -> Int {
    switch t {
    case .free: 0
    case .plus: 1
    case .max: 2
    }
  }
}

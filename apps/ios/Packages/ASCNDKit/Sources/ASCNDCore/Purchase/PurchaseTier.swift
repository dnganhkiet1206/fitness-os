import Foundation

/// Account tier: `free` / `plus` / `max` (same CHECK as the `entitlements` table). The server is the
/// only authority.
///
/// Gói của tài khoản: `free` / `plus` / `max` — cùng CHECK của bảng
/// `entitlements` (`20260810120000_economy_server_authority.sql`).
///
/// Server là nơi duy nhất quyết định gói: app chỉ đọc qua `current_tier()`
/// và không bao giờ tự suy gói từ giao dịch App Store. Một giao dịch đã mua
/// cũng phải qua `verify-purchase` rồi đọc lại `current_tier()` mới tính.
public enum PurchaseTier: String, Sendable, Hashable, CaseIterable, Codable {
  case free
  case plus
  case max

  /// Chuỗi server trả về (`current_tier()`, `verify-purchase`). Giá trị lạ →
  /// `nil`: người gọi quyết định, và quyết định an toàn duy nhất là coi như
  /// `free` — không bao giờ coi một chuỗi lạ là đã trả phí.
  public init?(serverValue: String) {
    self.init(rawValue: serverValue.lowercased())
  }

  public var isPaid: Bool { self != .free }
}

/// The last plan the server confirmed for one account. Used only when the plan cannot be read (no network):
/// someone who pays keeps what they paid for in a gym without signal. It is never proof of a purchase, it expires
/// after `graceDays`, and `ai_gate` on the server still decides every paid call.
///
/// Gói server xác nhận lần gần nhất, dùng khi mất mạng. Trước 22/12, đọc hỏng là về Free.
public struct RememberedTier: Sendable, Hashable, Codable {
  public static let graceDays: Int64 = 7

  public let userId: String
  public let tier: PurchaseTier
  public let readAt: EpochMillis

  public init(userId: String, tier: PurchaseTier, readAt: EpochMillis) {
    self.userId = userId
    self.tier = tier
    self.readAt = readAt
  }

  /// The plan to show when the read failed: this account's, and recent. A clock set back in time does not extend it.
  public static func fallback(_ last: RememberedTier?, userId: String?, now: EpochMillis) -> PurchaseTier {
    guard let last, let userId, last.userId == userId else { return .free }
    let age = now.millis - last.readAt.millis
    return age >= 0 && age <= graceDays * 86_400_000 ? last.tier : .free
  }
}

import Foundation

/// App Store Connect product ids, read from Info.plist (filled via `Config/Backend.xcconfig`).
///
/// Product ID của App Store Connect — đọc từ Info.plist, điền qua
/// `Config/Backend.xcconfig`, cùng mẫu với `BackendConfig` (URL/key Supabase).
///
/// Không có ID thật nào trong code, và không bịa ID: product ID chỉ tồn tại
/// khi Kiệt tạo trong App Store Connect rồi điền vào xcconfig. Chưa cấu hình
/// thì cửa hàng coi như chưa mở bán — UI hiện trạng thái đó, không hiện
/// product giả, không có nút mua nào chạy được.
public struct StoreProductConfig: Sendable, Hashable {
  public static let plusInfoKey = "ASCNDProductIDPlus"
  public static let maxInfoKey = "ASCNDProductIDMax"

  public let plusProductID: String?
  public let maxProductID: String?

  public init(plus: String?, max: String?) {
    self.plusProductID = Self.cleaned(plus)
    self.maxProductID = Self.cleaned(max)
  }

  /// Đọc từ Info.plist của app (đã được xcconfig điền).
  public init(infoDictionary: [String: Any]) {
    self.init(
      plus: infoDictionary[Self.plusInfoKey] as? String,
      max: infoDictionary[Self.maxInfoKey] as? String)
  }

  /// Both product ids are present and distinct, matching the server rule.
  ///
  /// Cả Plus và Max phải có ID khác nhau, đúng luật server B1: thiếu một ID
  /// thì server từ chối xác minh mọi giao dịch, nên client cũng không được
  /// bán hay bật khoá gói chỉ với một ID.
  public var isConfigured: Bool {
    plusProductID != nil && maxProductID != nil && !hasDuplicateProductIDs
  }

  /// Exactly one tier has a product id: an invalid partial configuration,
  /// not an unopened store, so sample prices must not be shown for it.
  public var hasPartialProductIDs: Bool {
    (plusProductID == nil) != (maxProductID == nil)
  }

  /// Both tiers configured with the same product id — a configuration error,
  /// not an unopened store: the paywall must show unavailable, never sample
  /// prices (sample prices are only for no product id configured at all).
  public var hasDuplicateProductIDs: Bool {
    plusProductID != nil && plusProductID == maxProductID
  }

  /// Các gói đã cấu hình ID — catalogue thiếu một trong số này là partial.
  public var configuredTiers: [PurchaseTier] {
    var tiers: [PurchaseTier] = []
    if plusProductID != nil { tiers.append(.plus) }
    if maxProductID != nil { tiers.append(.max) }
    return tiers
  }

  /// Product ids safe to request from StoreKit; empty unless fully configured.
  public var productIDs: [String] {
    guard isConfigured, let plusProductID, let maxProductID else { return [] }
    return [plusProductID, maxProductID]
  }

  /// Gói mà một product ID thuộc về — cùng ánh xạ với `tierFor` của server
  /// (`supabase/functions/_shared/apple.ts`, env `PRODUCT_ID_PLUS` /
  /// `PRODUCT_ID_MAX`). ID lạ → `nil`: StoreKit có thể trả về product không
  /// nằm trong config khi hai phía lệch nhau, và product ấy không được bán.
  public func tier(for productID: String) -> PurchaseTier? {
    guard isConfigured else { return nil }
    if let maxProductID, productID == maxProductID { return .max }
    if let plusProductID, productID == plusProductID { return .plus }
    return nil
  }

  private static func cleaned(_ raw: String?) -> String? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    return trimmed
  }
}

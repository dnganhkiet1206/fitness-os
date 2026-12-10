public import Foundation

/// An App Store product as read from StoreKit — names and prices are never hard-coded.
///
/// Một sản phẩm App Store đã đọc được. Tên và giá đều do StoreKit trả về —
/// app không bao giờ hardcode giá, tên gói hay chu kỳ: những thứ ấy Kiệt đặt
/// trong App Store Connect, và StoreKit dịch theo ngôn ngữ của máy.
public struct StoreProduct: Sendable, Hashable {
  /// Subscription period exactly as StoreKit reports it; never inferred from
  /// the product id or name. `nil` means Apple did not report a period, so
  /// the paywall must not claim a duration.
  public struct Period: Sendable, Hashable {
    public enum Unit: String, Sendable, Hashable { case day, week, month, year }
    public let unit: Unit
    public let value: Int
    public init(unit: Unit, value: Int) { self.unit = unit; self.value = value }
  }

  public let id: String
  public let displayName: String
  /// Giá đã định dạng theo ngôn ngữ/tiền tệ của máy (`Product.displayPrice`).
  public let displayPrice: String
  public let period: Period?

  public init(id: String, displayName: String, displayPrice: String, period: Period? = nil) {
    self.id = id
    self.displayName = displayName
    self.displayPrice = displayPrice
    self.period = period
  }
}

/// The catalogue StoreKit actually returned. A partial catalogue is a real
/// state (one tier created/approved, the other not): the missing tier must be
/// shown as unavailable, never priced from sample data.
public struct StoreCatalogue: Sendable, Hashable {
  public let products: [StoreProduct]
  public let missingTiers: [PurchaseTier]
  public init(products: [StoreProduct], missingTiers: [PurchaseTier]) {
    self.products = products
    self.missingTiers = missingTiers
  }
}

/// Subscription lifecycle as the server resolved it from Apple (Phase B2
/// statuses). Only `active` and `gracePeriod` can carry paid access, and only
/// when the server-verified tier is paid.
public enum SubscriptionLifecycle: String, Sendable, Hashable {
  case active
  case gracePeriod = "grace_period"
  case billingRetry = "billing_retry"
  case expired
  case revoked
  case inactive
}

/// Result of one App Store interaction (purchase, restore, background update). Only `verified` is sent
/// to the server.
///
/// Kết quả một lần chạm tới App Store — mua, khôi phục, hay một giao dịch
/// StoreKit đẩy về trong nền. Chỉ `verified` mới được gửi lên server; các
/// trạng thái còn lại không bao giờ tạo ra quyền lợi.
public struct PurchaseAttempt: Sendable, Hashable {
  public enum State: Sendable, Hashable {
    /// StoreKit đã kiểm chữ ký JWS: giao dịch thật.
    case verified(transactionID: String)
    /// Đang chờ duyệt (ví dụ Ask to Buy): chưa có gì để xác minh. StoreKit sẽ
    /// đẩy lại qua `Transaction.updates` khi có quyết định.
    case pending
    /// Người dùng huỷ trong sheet của Apple.
    case cancelled
    /// StoreKit không kiểm được chữ ký: không tin được, không gửi lên server.
    case unverified
  }

  public let productID: String
  /// The `appAccountToken` StoreKit recorded on the transaction, when it has
  /// one. The coordinator compares it with the signed-in user before any
  /// server verification: a transaction bought under another account (or
  /// with no token) is left unfinished for its owner, never verified — and
  /// therefore never finished as rejected — under the current account.
  public let appAccountToken: UUID?
  public let state: State

  public init(productID: String, appAccountToken: UUID? = nil, state: State) {
    self.productID = productID
    self.appAccountToken = appAccountToken
    self.state = state
  }
}

/// Port to the App Store. Real implementation uses StoreKit 2 in the app target (Core must build on
/// Linux).
///
/// Lối vào App Store. Core chỉ biết giao thức; bản thật dùng StoreKit 2 ở
/// target app (`StoreKitClient`) — ASCNDCore build được trên Linux nên không
/// thể import StoreKit.
public protocol PurchaseStoreClient: Sendable {
  /// Đọc product theo ID. Ném lỗi khi App Store không trả lời.
  func products(for ids: [String]) async throws -> [StoreProduct]
  /// Mua một product, gắn `appAccountToken` là user id của người mua — server
  /// chỉ công nhận giao dịch mang đúng token của người gọi (`verify-purchase`).
  /// Ném lỗi khi App Store không trả lời; huỷ/chờ/không kiểm được nằm trong
  /// `PurchaseAttempt` trả về.
  func purchase(productID: String, appAccountToken: UUID) async throws -> PurchaseAttempt
  /// Quyền lợi đang có trên máy này (khôi phục): chỉ giao dịch StoreKit kiểm
  /// được mới được trả về.
  func currentEntitlements() async -> [PurchaseAttempt]
  /// Đánh dấu một giao dịch đã xử lý xong — CHỈ gọi sau khi server đã xác
  /// minh và ghi entitlement. Gọi sớm thì giao dịch biến khỏi hàng đợi mà
  /// quyền lợi chưa được ghi.
  func finish(transactionID: String) async
  /// Nghe giao dịch StoreKit đẩy về trong nền (gia hạn, chờ duyệt xong, hoàn
  /// tiền). Chạy tới khi task bị huỷ. `verify` trả `true` thì client mới
  /// finish — xác minh hỏng thì giao dịch ở lại hàng đợi để StoreKit gửi lại.
  func observeTransactions(verify: @escaping @Sendable (PurchaseAttempt) async -> UpdateDisposition) async
}

/// Server reply from `verify-purchase`; only `tier` is read — expiry is the server's job.
///
/// Server trả lời cho `verify-purchase`: `{ "tier": "plus", "expires_at": … }`.
/// Chỉ `tier` được đọc — ngày hết hạn là việc của server (`current_tier()`).
public struct PurchaseVerification: Sendable, Hashable {
  public let tier: PurchaseTier
  public let lifecycle: SubscriptionLifecycle

  public init(tier: PurchaseTier, lifecycle: SubscriptionLifecycle? = nil) {
    self.tier = tier
    // Older server replies carry no state: derive only what the tier proves.
    self.lifecycle = lifecycle ?? (tier.isPaid ? .active : .inactive)
  }

  /// Thân trả về không có `tier` đọc được → `nil`: không được coi như đã
  /// xác minh. `expires_at` có hay không không ảnh hưởng.
  public static func parse(_ value: JSONValue?) -> PurchaseVerification? {
    guard let tierString = value?["tier"]?.stringValue, let tier = PurchaseTier(serverValue: tierString) else {
      return nil
    }
    let lifecycle = value?["state"]?.stringValue.flatMap(SubscriptionLifecycle.init(rawValue:))
    return PurchaseVerification(tier: tier, lifecycle: lifecycle)
  }
}

/// Sends a transaction id to `verify-purchase`.
///
/// Gửi transaction ID lên `verify-purchase` — bản thật ở `AppServices` qua
/// `EdgeCaller`, cùng đường gọi edge function của AI.
public protocol PurchaseVerifier: Sendable {
  func verify(transactionID: String) async throws(PurchaseFailure) -> PurchaseVerification
}

/// Reads the account's current tier via `current_tier()`. Read errors fall back to `.free`.
///
/// Đọc gói hiện tại của tài khoản qua RPC `current_tier()` — bản thật ở
/// `AppServices` qua `SupabaseTier`. Lỗi đọc → `.free`: không đọc được thì
/// không cho quyền lợi.
public protocol PurchaseTierSource: Sendable {
  func currentTier() async -> PurchaseTier
}

/// Why a purchase or restore failed — named precisely so the UI shows the right message.
///
/// Vì sao một lần mua/khôi phục không xong — gọi đúng tên để UI báo đúng câu,
/// không báo tuỳ tiện (cùng luật với lỗi AI: không nói "quá tải" khi không
/// phải quá tải).
public enum PurchaseFailure: Sendable, Hashable, Error {
  /// Chưa có product ID nào trong config — cửa hàng chưa mở bán.
  case notConfigured
  /// StoreKit không trả product nào cho ID đã cấu hình (chưa tạo trong
  /// App Store Connect, hoặc chưa duyệt).
  case noProducts
  /// Chưa đăng nhập — không có user id để gắn vào giao dịch.
  case notSignedIn
  /// User id không phải UUID nên không gắn được `appAccountToken` — server
  /// cũng sẽ từ chối giao dịch không mang token này.
  case invalidAccount
  /// App Store không trả lời (mất mạng, StoreKit lỗi).
  case storeUnavailable
  /// StoreKit không kiểm được chữ ký giao dịch.
  case unverified
  /// Server xác minh hỏng — giữ nguyên lỗi edge để UI phân biệt "chưa triển
  /// khai" (404) với "mất mạng" và "lỗi server".
  case verificationFailed(EdgeFunction.Failure)
  /// Khôi phục mà máy không có quyền lợi nào.
  case nothingToRestore
  /// Server từ chối vĩnh viễn giao dịch này cho tài khoản này (thuộc tài
  /// khoản khác, chuỗi giao dịch không hợp lệ, Sandbox trên Production).
  /// Thử lại nguyên trạng không bao giờ đổi kết quả.
  case rejected
  /// Product ids are configured but invalid (Plus and Max share one id).
  /// Distinct from `notConfigured`: the store was meant to open, so the
  /// paywall shows unavailable — never sample prices.
  case invalidConfiguration
  /// Server verification and the re-read current tier disagree on paid vs
  /// free (e.g. verification paid but a transient `current_tier()` read fell
  /// back to free, or verification free while current tier is paid). Neither
  /// success nor inactive may be reported; the transaction is left
  /// unfinished so reconcile/restore can retry.
  case entitlementUnconfirmed
}

/// What to do with a background StoreKit transaction after verification.
/// `finishRejected` removes a permanently refused transaction from the
/// unfinished queue without granting anything — restore can still re-verify
/// it later through current entitlements if the owner signs in.
public enum UpdateDisposition: Sendable, Hashable {
  case finishVerified
  case finishRejected
  case keepForRetry
}

/// Outcome of a purchase or restore after server verification (except cancel / pending).
///
/// Kết quả một lần mua hay khôi phục, sau khi đã qua server (trừ huỷ/chờ).
public enum PurchaseOutcome: Sendable, Hashable {
  /// Server đã ghi entitlement; gói là gói `current_tier()` vừa đọc lại.
  case verified(tier: PurchaseTier, lifecycle: SubscriptionLifecycle)
  case cancelled
  /// Đang chờ Apple duyệt — chưa có gì được ghi; khi duyệt xong, giao dịch
  /// tới qua `Transaction.updates` và được xác minh như thường.
  case pending
  /// Server verified the transaction but it grants no paid access now
  /// (expired, revoked, billing retry past paid-through, or otherwise
  /// inactive). Never report this as a completed purchase or restore.
  case inactive(SubscriptionLifecycle)
  case failed(PurchaseFailure)
}

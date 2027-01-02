public import Foundation

/// Purchase coordination: StoreKit only sells, the server decides entitlements. Every transaction is
/// verified server-side.
///
/// Điều phối mua hàng: StoreKit chỉ bán, server mới quyết định quyền lợi.
///
/// Luồng bắt buộc cho mọi giao dịch, không ngoại lệ:
///
/// 1. Mua qua StoreKit với `appAccountToken` là user id.
/// 2. Gửi transaction ID lên `verify-purchase` — server hỏi lại Apple và so
///    token với người gọi, rồi mới ghi `entitlements`.
/// 3. `finish` giao dịch CHỈ sau khi server trả lời thành công.
/// 4. Đọc lại gói qua `current_tier()` — đó mới là gói app được hiện.
///
/// Không bước nào được bỏ: finish trước khi server ghi thì mất quyền lợi khi
/// mạng rớt giữa chừng; tin giao dịch trên máy mà không qua server thì ai
/// cũng tự cấp gói được.
///
/// Logic thuần trên giao thức — test được trên Linux bằng client/verifier giả,
/// không chạm App Store thật.
public struct PurchaseCoordinator: Sendable {
  private let config: StoreProductConfig
  private let client: any PurchaseStoreClient
  private let verifier: any PurchaseVerifier
  private let tierSource: any PurchaseTierSource

  public init(
    config: StoreProductConfig,
    client: any PurchaseStoreClient,
    verifier: any PurchaseVerifier,
    tierSource: any PurchaseTierSource
  ) {
    self.config = config
    self.client = client
    self.verifier = verifier
    self.tierSource = tierSource
  }

  /// Transaction ID server chấp nhận: không rỗng, tối đa 64 ký tự
  /// (`verify-purchase` từ chối dài hơn).
  public static func isValidTransactionID(_ id: String) -> Bool { !id.isEmpty && id.count <= 64 }

  /// Token gắn vào giao dịch lúc mua — phải là đúng user id dạng UUID, vì
  /// server so token này với người gọi (không phân biệt hoa/thường) và
  /// webhook cũng yêu cầu token là UUID mới tìm được hàng `entitlements`.
  public static func appAccountToken(userId: String) -> UUID? { UUID(uuidString: userId) }

  public func currentTier() async -> PurchaseTier { await tierSource.currentTier() }

  /// Product đang bán được: chỉ những ID nằm trong config. StoreKit trả về
  /// ID lạ (config lệch với App Store Connect) thì loại — không bán thứ
  /// server không biết ánh xạ tới gói nào.
  public func loadProducts() async -> Result<[StoreProduct], PurchaseFailure> {
    await loadCatalogue().map(\.products)
  }

  /// Catalogue with the tiers StoreKit did not return named explicitly, so
  /// the paywall can mark a missing tier unavailable instead of pricing it
  /// from sample data. Duplicate product ids from StoreKit keep the first.
  public func loadCatalogue() async -> Result<StoreCatalogue, PurchaseFailure> {
    if config.hasDuplicateProductIDs || config.hasPartialProductIDs {
      return .failure(.invalidConfiguration)
    }
    guard config.isConfigured else { return .failure(.notConfigured) }
    do {
      let products = try await client.products(for: config.productIDs)
      var seen = Set<String>()
      let known = products.filter { config.tier(for: $0.id) != nil && seen.insert($0.id).inserted }
      guard !known.isEmpty else { return .failure(.noProducts) }
      let present = Set(known.compactMap { config.tier(for: $0.id) })
      let missing = config.configuredTiers.filter { !present.contains($0) }
      return .success(StoreCatalogue(products: known, missingTiers: missing))
    } catch {
      return .failure(.storeUnavailable)
    }
  }

  /// Mua một product: StoreKit → server xác minh → finish → đọc lại gói.
  /// Huỷ và chờ duyệt trả về ngay, không chạm server.
  public func purchase(product: StoreProduct, userId: String?) async -> PurchaseOutcome {
    guard let token = Self.token(for: userId) else {
      return .failed(userId == nil ? .notSignedIn : .invalidAccount)
    }
    // Only a configured product may be sold: an unknown id is a client/server
    // configuration mismatch, and the server could not map it to a tier.
    guard config.tier(for: product.id) != nil else {
      let unopened = !config.isConfigured && !config.hasPartialProductIDs && !config.hasDuplicateProductIDs
      return .failed(unopened ? .notConfigured : .invalidConfiguration)
    }
    let attempt: PurchaseAttempt
    do {
      attempt = try await client.purchase(productID: product.id, appAccountToken: token)
    } catch is CancellationError {
      return .cancelled
    } catch {
      return .failed(.storeUnavailable)
    }
    switch attempt.state {
    case .cancelled: return .cancelled
    case .pending: return .pending
    case .unverified: return .failed(.unverified)
    case .verified(let transactionID):
      // The transaction StoreKit returned must be the configured product
      // bought for this account. Anything else stays unfinished (no server
      // call, no finish) so its owner / a fixed configuration can retry it.
      guard attempt.productID == product.id, isVerifiable(attempt, token: token) else {
        return .failed(.entitlementUnconfirmed)
      }
      return await verifyAndRefresh(transactionID: transactionID)
    }
  }

  /// Khôi phục trên máy mới (hoặc sau khi xoá rồi tạo lại tài khoản bằng cùng
  /// Apple ID): đọc quyền lợi đang có, xác minh từng giao dịch
  /// với server (server tự giải quyết tới trạng thái hiện tại của gói, nên
  /// giao dịch cũ cũng cho đáp án đúng), rồi đọc lại gói. Giao dịch nào
  /// server từ chối thì thử giao dịch sau — chỉ hỏng hết mới báo lỗi.
  public func restore(userId: String?) async -> PurchaseOutcome {
    guard let token = Self.token(for: userId) else {
      return .failed(userId == nil ? .notSignedIn : .invalidAccount)
    }
    let entitlements = await client.currentEntitlements()
    // This account's transactions first. Then, on an explicit restore only,
    // transactions that carry another token (20270102130000): the server moves
    // such a chain only when that token's account was deleted and this caller
    // signed in with the same Apple ID; any other owner is refused. A refused
    // transaction is never finished here, so it stays for its owner.
    // Giao dịch của tài khoản này trước; sau đó, chỉ khi người dùng bấm khôi
    // phục, tới giao dịch mang mã khác (gói của tài khoản đã xoá, cùng Apple ID).
    func ids(own: Bool) -> [String] {
      entitlements.compactMap { attempt -> String? in
        guard config.tier(for: attempt.productID) != nil, let other = attempt.appAccountToken,
          (other == token) == own, case .verified(let id) = attempt.state
        else { return nil }
        return id
      }
    }
    let ids = ids(own: true) + ids(own: false)
    guard !ids.isEmpty else {
      let hasVerified = entitlements.contains { if case .verified = $0.state { return true }; return false }
      return .failed(hasVerified ? .entitlementUnconfirmed : .nothingToRestore)
    }
    var lastFailure: PurchaseFailure?
    var lastInactive: SubscriptionLifecycle?
    for id in ids {
      let outcome = await verifyAndRefresh(transactionID: id)
      switch outcome {
      case .failed(let failure): lastFailure = failure
      case .inactive(let lifecycle): lastInactive = lifecycle
      default: return outcome
      }
    }
    if let lastInactive, lastFailure == nil { return .inactive(lastInactive) }
    return .failed(lastFailure ?? .nothingToRestore)
  }

  /// Giao dịch StoreKit đẩy về trong nền: xác minh với server rồi quyết định
  /// finish hay giữ lại thử sau (xem `UpdateDisposition`).
  public func verifyUpdate(_ attempt: PurchaseAttempt, userId: String?) async -> UpdateDisposition {
    // Unknown product or another account's token: keep for retry. Verifying
    // it under this session would draw a permanent server rejection and
    // finish a transaction that may belong to whoever signs in next.
    guard let token = Self.token(for: userId),
      isVerifiable(attempt, token: token),
      case .verified(let id) = attempt.state,
      Self.isValidTransactionID(id)
    else { return .keepForRetry }
    do {
      _ = try await verifier.verify(transactionID: id)
      return .finishVerified
    } catch .verificationFailed(.rejected) {
      // Permanently refused for this account: finishing only clears the
      // unfinished queue (no entitlement was written); leaving it would
      // re-verify forever on every foreground/reconnect.
      return .finishRejected
    } catch {
      return .keepForRetry
    }
  }

  /// A transaction may be sent to `verify-purchase` only when its product is
  /// one this build is configured to sell and its `appAccountToken` is the
  /// current user's. Everything else is left unfinished for retry.
  private func isVerifiable(_ attempt: PurchaseAttempt, token: UUID) -> Bool {
    config.tier(for: attempt.productID) != nil && attempt.appAccountToken == token
  }

  private static func token(for userId: String?) -> UUID? {
    guard let userId, !userId.isEmpty else { return nil }
    return appAccountToken(userId: userId)
  }

  /// Xác minh + finish + đọc lại gói. Finish chỉ sau khi server trả lời
  /// thành công — thứ tự này là toàn bộ điểm mấu chốt của luồng.
  private func verifyAndRefresh(transactionID: String) async -> PurchaseOutcome {
    guard Self.isValidTransactionID(transactionID) else { return .failed(.unverified) }
    do {
      let verification = try await verifier.verify(transactionID: transactionID)
      let tier = await tierSource.currentTier()
      // The two server reads must agree on paid vs free before anything is
      // reported or finished. `currentTier()` falls back to free on a
      // transient read error, so paid verification + free current tier is
      // unconfirmed, not inactive; symmetrically, free verification + paid
      // current tier (another chain) is not this transaction succeeding.
      // Leave the transaction unfinished so reconcile/restore retries.
      guard verification.tier.isPaid == tier.isPaid else {
        return .failed(.entitlementUnconfirmed)
      }
      await client.finish(transactionID: transactionID)
      // Success means paid access now, proven by the server — a verified
      // but expired/revoked/billing-retry transaction is not a purchase.
      guard tier.isPaid else { return .inactive(verification.lifecycle) }
      return .verified(tier: tier, lifecycle: verification.lifecycle)
    } catch .verificationFailed(.rejected) {
      return .failed(.rejected)
    } catch let failure {
      return .failed(failure)
    }
  }
}

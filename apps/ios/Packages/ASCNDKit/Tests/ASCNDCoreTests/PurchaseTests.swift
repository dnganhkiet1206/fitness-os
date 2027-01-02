import ASCNDCore
import Foundation
import Testing

/// Mua hàng — logic thuần trên giao thức giả, không chạm App Store thật.
/// Thứ tự bắt buộc được khoá ở đây: server xác minh xong mới finish.
struct PurchaseTests {
  // MARK: - Fakes

  /// Ghi lại các lần gọi từ client/verifier giả — struct fake không tự sửa
  /// được mình (giao thức không yêu cầu `mutating`), nên sổ ghi là class.
  private final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var values: [String] = []
    func add(_ v: String) { lock.lock(); defer { lock.unlock() }; values.append(v) }
  }

  private struct FakeStoreClient: PurchaseStoreClient {
    var products: [StoreProduct] = []
    var productsThrow = false
    var purchaseAttempt = PurchaseAttempt(productID: "p", state: .cancelled)
    var purchaseThrow = false
    var entitlements: [PurchaseAttempt] = []
    var finished = CallLog()
    var purchased = CallLog()

    func products(for ids: [String]) async throws -> [StoreProduct] {
      if productsThrow { throw FakeError.store }
      return products
    }

    func purchase(productID: String, appAccountToken: UUID) async throws -> PurchaseAttempt {
      purchased.add(productID)
      if purchaseThrow { throw FakeError.store }
      return purchaseAttempt
    }

    func currentEntitlements() async -> [PurchaseAttempt] { entitlements }

    func finish(transactionID: String) async { finished.add(transactionID) }

    func observeTransactions(verify: @escaping @Sendable (PurchaseAttempt) async -> UpdateDisposition) async {}
  }

  private struct FakeVerifier: PurchaseVerifier {
    var result: Result<PurchaseVerification, PurchaseFailure> = .success(PurchaseVerification(tier: .plus))
    var verified = CallLog()

    func verify(transactionID: String) async throws(PurchaseFailure) -> PurchaseVerification {
      verified.add(transactionID)
      return try result.get()
    }
  }

  private struct FakeTierSource: PurchaseTierSource {
    var tier: PurchaseTier = .free
    func currentTier() async -> PurchaseTier { tier }
  }

  private enum FakeError: Error { case store }

  private static let userId = "123e4567-e89b-12d3-a456-426614174000"
  private static let plus = StoreProduct(id: "ascnd.plus", displayName: "Plus", displayPrice: "99.000đ")
  private static let max = StoreProduct(id: "ascnd.max", displayName: "Max", displayPrice: "199.000đ")

  private func coordinator(
    config: StoreProductConfig = StoreProductConfig(plus: "ascnd.plus", max: "ascnd.max"),
    client: FakeStoreClient = FakeStoreClient(),
    verifier: any PurchaseVerifier = FakeVerifier(),
    tierSource: FakeTierSource = FakeTierSource()
  ) -> PurchaseCoordinator {
    PurchaseCoordinator(config: config, client: client, verifier: verifier, tierSource: tierSource)
  }

  // MARK: - Config & tier

  @Test func emptyConfigIsNotConfigured() {
    #expect(!StoreProductConfig(plus: nil, max: nil).isConfigured)
    #expect(!StoreProductConfig(plus: "", max: "   ").isConfigured)
    #expect(!StoreProductConfig(plus: "ascnd.plus", max: nil).isConfigured)
    #expect(StoreProductConfig(plus: "ascnd.plus", max: nil).hasPartialProductIDs)
    #expect(StoreProductConfig(plus: nil, max: "ascnd.max").productIDs == [])
    #expect(StoreProductConfig(plus: "ascnd.plus", max: "ascnd.max").isConfigured)
  }

  @Test func configTrimsIDs() {
    let config = StoreProductConfig(plus: "  ascnd.plus\n", max: nil)
    #expect(config.plusProductID == "ascnd.plus")
  }

  @Test func configReadsInfoDictionary() {
    let config = StoreProductConfig(infoDictionary: [
      "ASCNDProductIDPlus": "ascnd.plus",
      "ASCNDProductIDMax": "",
    ])
    #expect(config.plusProductID == "ascnd.plus")
    #expect(config.maxProductID == nil)
    #expect(StoreProductConfig(infoDictionary: [:]).isConfigured == false)
  }

  @Test func tierMappingMatchesServer() {
    let config = StoreProductConfig(plus: "ascnd.plus", max: "ascnd.max")
    #expect(config.tier(for: "ascnd.plus") == .plus)
    #expect(config.tier(for: "ascnd.max") == .max)
    #expect(config.tier(for: "ascnd.other") == nil)
  }

  @Test func tierParsingIsCaseInsensitiveAndStrict() {
    #expect(PurchaseTier(serverValue: "plus") == .plus)
    #expect(PurchaseTier(serverValue: "MAX") == .max)
    #expect(PurchaseTier(serverValue: "free") == .free)
    #expect(PurchaseTier(serverValue: "premium") == nil)
    #expect(PurchaseTier(serverValue: "") == nil)
    #expect(PurchaseTier.plus.isPaid)
    #expect(!PurchaseTier.free.isPaid)
  }

  // MARK: - Verification parsing

  @Test func verificationParsesTierOnly() {
    let body: JSONValue = .object(["tier": .string("max"), "expires_at": .string("2027-01-01T00:00:00Z")])
    #expect(PurchaseVerification.parse(body)?.tier == .max)
    #expect(PurchaseVerification.parse(.object(["tier": .string("plus")]))?.tier == .plus)
  }

  @Test func verificationRejectsMissingOrUnknownTier() {
    #expect(PurchaseVerification.parse(nil) == nil)
    #expect(PurchaseVerification.parse(.object([:])) == nil)
    #expect(PurchaseVerification.parse(.object(["tier": .string("gold")])) == nil)
    #expect(PurchaseVerification.parse(.object(["tier": .number(1)])) == nil)
  }

  @Test func transactionIDValidationMatchesServerLimit() {
    #expect(!PurchaseCoordinator.isValidTransactionID(""))
    #expect(PurchaseCoordinator.isValidTransactionID("123"))
    #expect(PurchaseCoordinator.isValidTransactionID(String(repeating: "1", count: 64)))
    #expect(!PurchaseCoordinator.isValidTransactionID(String(repeating: "1", count: 65)))
  }

  @Test func appAccountTokenRequiresUUID() {
    #expect(PurchaseCoordinator.appAccountToken(userId: Self.userId) != nil)
    #expect(PurchaseCoordinator.appAccountToken(userId: Self.userId.uppercased()) != nil)
    #expect(PurchaseCoordinator.appAccountToken(userId: "not-a-uuid") == nil)
    #expect(PurchaseCoordinator.appAccountToken(userId: "") == nil)
  }

  // MARK: - Loading products

  @Test func loadProductsRefusesUnconfiguredStore() async {
    let result = await coordinator(config: StoreProductConfig(plus: nil, max: nil)).loadProducts()
    #expect(result == .failure(.notConfigured))
  }

  @Test func loadProductsFiltersUnknownIDs() async {
    let stranger = StoreProduct(id: "ascnd.other", displayName: "Other", displayPrice: "1đ")
    var client = FakeStoreClient()
    client.products = [Self.plus, stranger]
    let result = await coordinator(client: client).loadProducts()
    #expect(result == .success([Self.plus]))
  }

  @Test func loadProductsReportsEmptyAndErrors() async {
    #expect(await coordinator().loadProducts() == .failure(.noProducts))
    var client = FakeStoreClient()
    client.productsThrow = true
    #expect(await coordinator(client: client).loadProducts() == .failure(.storeUnavailable))
  }

  // MARK: - Purchase

  @Test func purchaseRequiresSignedInUUIDAccount() async {
    #expect(await coordinator().purchase(product: Self.plus, userId: nil) == .failed(.notSignedIn))
    #expect(await coordinator().purchase(product: Self.plus, userId: "abc") == .failed(.invalidAccount))
  }

  @Test func purchaseCancelledPendingUnverified() async {
    for (state, expected) in [
      (PurchaseAttempt.State.cancelled, PurchaseOutcome.cancelled),
      (.pending, .pending),
      (.unverified, .failed(.unverified)),
    ] {
      var client = FakeStoreClient()
      client.purchaseAttempt = PurchaseAttempt(productID: Self.plus.id, state: state)
      #expect(await coordinator(client: client).purchase(product: Self.plus, userId: Self.userId) == expected)
    }
  }

  @Test func purchaseVerifiesThenFinishesThenReadsTier() async {
    var client = FakeStoreClient()
    client.purchaseAttempt = PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-1"))
    let verifier = FakeVerifier()
    let outcome = await coordinator(
      client: client, verifier: verifier, tierSource: FakeTierSource(tier: .plus)
    ).purchase(product: Self.plus, userId: Self.userId)
    #expect(outcome == .verified(tier: .plus, lifecycle: .active))
    #expect(verifier.verified.values == ["tx-1"])
    #expect(client.finished.values == ["tx-1"])
  }

  @Test func purchaseDoesNotFinishWhenServerVerificationFails() async {
    var client = FakeStoreClient()
    client.purchaseAttempt = PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-1"))
    let verifier = FakeVerifier(result: .failure(.verificationFailed(.offline)))
    let outcome = await coordinator(client: client, verifier: verifier)
      .purchase(product: Self.plus, userId: Self.userId)
    #expect(outcome == .failed(.verificationFailed(.offline)))
    // Mấu chốt: chưa finish thì StoreKit gửi lại giao dịch sau — quyền lợi
    // không mất chỉ vì mạng rớt giữa chừng.
    #expect(client.finished.values.isEmpty)
  }

  @Test func purchaseStoreError() async {
    var client = FakeStoreClient()
    client.purchaseThrow = true
    #expect(await coordinator(client: client).purchase(product: Self.plus, userId: Self.userId) == .failed(.storeUnavailable))
  }

  // MARK: - Restore

  @Test func restoreWithNoEntitlements() async {
    #expect(await coordinator().restore(userId: Self.userId) == .failed(.nothingToRestore))
    #expect(await coordinator().restore(userId: nil) == .failed(.notSignedIn))
  }

  @Test func restoreVerifiesAndFinishes() async {
    var client = FakeStoreClient()
    client.entitlements = [PurchaseAttempt(productID: Self.max.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-9"))]
    let outcome = await coordinator(client: client, tierSource: FakeTierSource(tier: .max))
      .restore(userId: Self.userId)
    #expect(outcome == .verified(tier: .max, lifecycle: .active))
    #expect(client.finished.values == ["tx-9"])
  }

  @Test func restoreTriesNextTransactionWhenOneIsRefused() async {
    var client = FakeStoreClient()
    client.entitlements = [
      PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-old")),
      PurchaseAttempt(productID: Self.max.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-new")),
    ]
    // Giao dịch đầu server từ chối (của tài khoản khác), giao dịch sau đạt.
    struct RefuseFirst: PurchaseVerifier {
      let log = CallLog()
      func verify(transactionID: String) async throws(PurchaseFailure) -> PurchaseVerification {
        log.add(transactionID)
        if transactionID == "tx-old" { throw .verificationFailed(.unauthorised) }
        return PurchaseVerification(tier: .max)
      }
    }
    let verifier = RefuseFirst()
    let outcome = await coordinator(client: client, verifier: verifier, tierSource: FakeTierSource(tier: .max))
      .restore(userId: Self.userId)
    #expect(outcome == .verified(tier: .max, lifecycle: .active))
    #expect(verifier.log.values == ["tx-old", "tx-new"])
    #expect(client.finished.values == ["tx-new"])
  }

  // MARK: - Background updates

  @Test func verifyUpdateOnlyFinishesVerifiedServerAccepted() async {
    let attempt = PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-2"))
    #expect(await coordinator().verifyUpdate(attempt, userId: Self.userId) == .finishVerified)
    #expect(await coordinator().verifyUpdate(attempt, userId: nil) == .keepForRetry)
    #expect(await coordinator().verifyUpdate(attempt, userId: "nope") == .keepForRetry)
    let pending = PurchaseAttempt(productID: Self.plus.id, state: .pending)
    #expect(await coordinator().verifyUpdate(pending, userId: Self.userId) == .keepForRetry)
    let failing = FakeVerifier(result: .failure(.verificationFailed(.providerError)))
    #expect(await coordinator(verifier: failing).verifyUpdate(attempt, userId: Self.userId) == .keepForRetry)
    // Permanently rejected: finish to stop endless re-verification, no grant.
    let rejected = FakeVerifier(result: .failure(.verificationFailed(.rejected)))
    #expect(await coordinator(verifier: rejected).verifyUpdate(attempt, userId: Self.userId) == .finishRejected)
  }

  @Test func verifyUpdateKeepsUnknownProductAndOtherTokenForRetry() async {
    let other = UUID(uuidString: "123e4567-e89b-12d3-a456-426614174001")
    let mine = UUID(uuidString: Self.userId)
    for attempt in [
      // Unknown product, even with this user's token.
      PurchaseAttempt(productID: "ascnd.other", appAccountToken: mine, state: .verified(transactionID: "tx-u")),
      // Configured product bought under another account.
      PurchaseAttempt(productID: Self.plus.id, appAccountToken: other, state: .verified(transactionID: "tx-o")),
      // No token at all: ownership cannot be shown for this session.
      PurchaseAttempt(productID: Self.plus.id, state: .verified(transactionID: "tx-n")),
    ] {
      let verifier = FakeVerifier()
      #expect(await coordinator(verifier: verifier).verifyUpdate(attempt, userId: Self.userId) == .keepForRetry)
      // Never sent to the server under this session, so it cannot draw a
      // permanent rejection and be finished away from its owner.
      #expect(verifier.verified.values.isEmpty)
    }
    // Matching configured product + token still verifies and finishes.
    let match = PurchaseAttempt(
      productID: Self.max.id, appAccountToken: mine, state: .verified(transactionID: "tx-m"))
    let verifier = FakeVerifier()
    #expect(await coordinator(verifier: verifier).verifyUpdate(match, userId: Self.userId.uppercased()) == .finishVerified)
    #expect(verifier.verified.values == ["tx-m"])
  }

  @Test func purchaseRefusesUnknownProductBeforeStoreKit() async {
    let stranger = StoreProduct(id: "ascnd.other", displayName: "Other", displayPrice: "1đ")
    let client = FakeStoreClient()
    let outcome = await coordinator(client: client).purchase(product: stranger, userId: Self.userId)
    #expect(outcome == .failed(.invalidConfiguration))
    #expect(client.purchased.values.isEmpty)
    #expect(client.finished.values.isEmpty)
  }

  @Test func purchaseMismatchIsNotVerifiedOrFinished() async {
    let other = UUID(uuidString: "123e4567-e89b-12d3-a456-426614174001")
    for attempt in [
      PurchaseAttempt(
        productID: "ascnd.other", appAccountToken: UUID(uuidString: Self.userId),
        state: .verified(transactionID: "tx-u")),
      PurchaseAttempt(
        productID: Self.plus.id, appAccountToken: other, state: .verified(transactionID: "tx-o")),
      PurchaseAttempt(productID: Self.plus.id, state: .verified(transactionID: "tx-n")),
    ] {
      var client = FakeStoreClient()
      client.purchaseAttempt = attempt
      let verifier = FakeVerifier()
      let outcome = await coordinator(client: client, verifier: verifier, tierSource: FakeTierSource(tier: .plus))
        .purchase(product: Self.plus, userId: Self.userId)
      #expect(outcome == .failed(.entitlementUnconfirmed))
      #expect(verifier.verified.values.isEmpty)
      #expect(client.finished.values.isEmpty)
    }
  }

  /// 02/01/2027: a transaction with another token is sent on an explicit
  /// restore (the server moves it only from a deleted account with the same
  /// Apple ID). Refused: reported as a failure, never finished.
  @Test func restoreOtherTokenRefusedIsNotFinished() async {
    var client = FakeStoreClient()
    client.entitlements = [
      PurchaseAttempt(
        productID: Self.plus.id,
        appAccountToken: UUID(uuidString: "123e4567-e89b-12d3-a456-426614174001"),
        state: .verified(transactionID: "tx-other")),
    ]
    let verifier = FakeVerifier(result: .failure(.verificationFailed(.unauthorised)))
    let outcome = await coordinator(client: client, verifier: verifier).restore(userId: Self.userId)
    #expect(outcome == .failed(.verificationFailed(.unauthorised)))
    #expect(verifier.verified.values == ["tx-other"])
    #expect(client.finished.values.isEmpty)
  }

  /// Accepted (the chain was adopted): restored and finished.
  @Test func restoreOtherTokenAdoptedIsRestored() async {
    var client = FakeStoreClient()
    client.entitlements = [
      PurchaseAttempt(
        productID: Self.max.id,
        appAccountToken: UUID(uuidString: "123e4567-e89b-12d3-a456-426614174001"),
        state: .verified(transactionID: "tx-deleted-account")),
    ]
    let verifier = FakeVerifier(result: .success(PurchaseVerification(tier: .max)))
    let outcome = await coordinator(client: client, verifier: verifier, tierSource: FakeTierSource(tier: .max))
      .restore(userId: Self.userId)
    #expect(outcome == .verified(tier: .max, lifecycle: .active))
    #expect(client.finished.values == ["tx-deleted-account"])
  }

  /// This account's own transaction is tried before another token's, and no
  /// transaction without a token or for an unknown product is ever sent.
  @Test func restoreTriesOwnTokenFirst() async {
    var client = FakeStoreClient()
    client.entitlements = [
      PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: "123e4567-e89b-12d3-a456-426614174001"), state: .verified(transactionID: "tx-other")),
      PurchaseAttempt(productID: Self.plus.id, appAccountToken: nil, state: .verified(transactionID: "tx-none")),
      PurchaseAttempt(productID: "ascnd.unknown", appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-unknown")),
      PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-own")),
    ]
    let verifier = FakeVerifier()
    let outcome = await coordinator(client: client, verifier: verifier, tierSource: FakeTierSource(tier: .plus))
      .restore(userId: Self.userId)
    #expect(outcome == .verified(tier: .plus, lifecycle: .active))
    #expect(verifier.verified.values == ["tx-own"])
  }

  @Test func duplicateProductIDsAreNotConfigured() async {
    let config = StoreProductConfig(plus: "ascnd.same", max: "ascnd.same")
    #expect(!config.isConfigured)
    #expect(config.tier(for: "ascnd.same") == nil)
    // Duplicate ids are a configuration error (unavailable), not an
    // unopened store — the paywall must not fall back to sample prices.
    #expect(config.hasDuplicateProductIDs)
    #expect(await coordinator(config: config).loadCatalogue() == .failure(.invalidConfiguration))
  }

  @Test func partialProductConfigIsInvalidLikeServer() async {
    for config in [
      StoreProductConfig(plus: "ascnd.plus", max: nil),
      StoreProductConfig(plus: nil, max: "ascnd.max"),
    ] {
      #expect(!config.isConfigured)
      #expect(config.hasPartialProductIDs)
      #expect(config.productIDs == [])
      #expect(config.tier(for: "ascnd.plus") == nil)
      #expect(config.tier(for: "ascnd.max") == nil)
      #expect(await coordinator(config: config).loadCatalogue() == .failure(.invalidConfiguration))
    }
  }

  @Test func partialCatalogueNamesMissingTier() async {
    var client = FakeStoreClient()
    client.products = [Self.plus]
    let result = await coordinator(client: client).loadCatalogue()
    #expect(result == .success(StoreCatalogue(products: [Self.plus], missingTiers: [.max])))
  }

  @Test func verifiedButFreeIsInactiveNotPurchased() async {
    var client = FakeStoreClient()
    client.purchaseAttempt = PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-3"))
    let verifier = FakeVerifier(
      result: .success(PurchaseVerification(tier: .free, lifecycle: .expired)))
    let outcome = await coordinator(client: client, verifier: verifier, tierSource: FakeTierSource(tier: .free))
      .purchase(product: Self.plus, userId: Self.userId)
    #expect(outcome == .inactive(.expired))
    #expect(client.finished.values == ["tx-3"])
  }

  @Test func restoreInactiveIsNotRestored() async {
    var client = FakeStoreClient()
    client.entitlements = [PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-4"))]
    let verifier = FakeVerifier(
      result: .success(PurchaseVerification(tier: .free, lifecycle: .revoked)))
    let outcome = await coordinator(client: client, verifier: verifier, tierSource: FakeTierSource(tier: .free))
      .restore(userId: Self.userId)
    #expect(outcome == .inactive(.revoked))
  }

  @Test func rejectedPurchaseIsNamedRejected() async {
    var client = FakeStoreClient()
    client.purchaseAttempt = PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-5"))
    let verifier = FakeVerifier(result: .failure(.verificationFailed(.rejected)))
    let outcome = await coordinator(client: client, verifier: verifier)
      .purchase(product: Self.plus, userId: Self.userId)
    #expect(outcome == .failed(.rejected))
    #expect(client.finished.values.isEmpty)
  }

  @Test func paidVerificationWithFreeCurrentTierIsRetryableNotInactive() async {
    var client = FakeStoreClient()
    client.purchaseAttempt = PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-6"))
    // Server verified paid, but the current-tier re-read fell back to free
    // (transient read error): unconfirmed and unfinished for retry.
    let outcome = await coordinator(client: client, tierSource: FakeTierSource(tier: .free))
      .purchase(product: Self.plus, userId: Self.userId)
    #expect(outcome == .failed(.entitlementUnconfirmed))
    #expect(client.finished.values.isEmpty)
  }

  @Test func freeVerificationWithPaidCurrentTierIsRetryableNotVerified() async {
    var client = FakeStoreClient()
    client.entitlements = [PurchaseAttempt(productID: Self.plus.id, appAccountToken: UUID(uuidString: Self.userId), state: .verified(transactionID: "tx-7"))]
    let verifier = FakeVerifier(
      result: .success(PurchaseVerification(tier: .free, lifecycle: .expired)))
    // This transaction verified free while current tier is paid (another
    // chain): not a successful restore of this transaction.
    let outcome = await coordinator(client: client, verifier: verifier, tierSource: FakeTierSource(tier: .max))
      .restore(userId: Self.userId)
    #expect(outcome == .failed(.entitlementUnconfirmed))
    #expect(client.finished.values.isEmpty)
  }

  @Test func verificationParsesLifecycleState() {
    let body: JSONValue = .object(["tier": .string("free"), "state": .string("billing_retry")])
    #expect(PurchaseVerification.parse(body)?.lifecycle == .billingRetry)
    #expect(PurchaseVerification.parse(.object(["tier": .string("plus")]))?.lifecycle == .active)
  }
}

import ASCNDCore
import Foundation
import StoreKit

/// StoreKit 2 — lớp duy nhất của app chạm App Store.
///
/// Ranh giới: lớp này chỉ bán và giao dịch. Nó không quyết định quyền lợi —
/// mọi giao dịch đã kiểm đều phải qua `PurchaseCoordinator` (server xác minh)
/// rồi mới được `finish`. Giao dịch StoreKit không kiểm được chữ ký thì không
/// bao giờ rời khỏi đây dưới dạng "đã xác minh".
///
/// Actor vì `Transaction` đang chờ finish được giữ trong một từ điển, và cả
/// luồng mua lẫn luồng nghe nền đều chạm tới nó.
actor StoreKitClient: PurchaseStoreClient {
  private enum ClientError: Error {
    /// StoreKit không trả product cho ID đã hỏi (chưa tạo/duyệt trong
    /// App Store Connect, hoặc ID sai).
    case productNotFound
  }

  /// Giao dịch đã kiểm nhưng chưa finish, theo transaction ID — `finish`
  /// cần đúng đối tượng `Transaction` StoreKit đã đưa.
  private var pending: [String: Transaction] = [:]
  /// Giao dịch đang được xác minh — luồng nghe nền và lượt đối soát không gửi trùng một giao dịch.
  private var inFlight: Set<String> = []

  init() {}

  func products(for ids: [String]) async throws -> [StoreProduct] {
    let products = try await Product.products(for: ids)
    return products.map { product in
      StoreProduct(
        id: product.id, displayName: product.displayName, displayPrice: product.displayPrice,
        period: product.subscription.flatMap { sub in
          // Unknown future unit: no period claim at all, never guess a month.
          let unit: StoreProduct.Period.Unit? =
            switch sub.subscriptionPeriod.unit {
            case .day: .day
            case .week: .week
            case .month: .month
            case .year: .year
            @unknown default: nil
            }
          return unit.map { StoreProduct.Period(unit: $0, value: sub.subscriptionPeriod.value) }
        })
    }
  }

  func purchase(productID: String, appAccountToken: UUID) async throws -> PurchaseAttempt {
    let products = try await Product.products(for: [productID])
    guard let product = products.first else { throw ClientError.productNotFound }
    let result = try await product.purchase(options: [.appAccountToken(appAccountToken)])
    if case .success(let verification) = result {
      if case .verified(let transaction) = verification {
        pending[String(transaction.id)] = transaction
        return PurchaseAttempt(
          productID: transaction.productID, appAccountToken: transaction.appAccountToken,
          state: .verified(transactionID: String(transaction.id)))
      }
      return PurchaseAttempt(productID: productID, state: .unverified)
    }
    if case .userCancelled = result {
      return PurchaseAttempt(productID: productID, state: .cancelled)
    }
    // `.pending` và mọi trạng thái Apple thêm sau này: chưa có quyết định.
    // Giao dịch tới sau qua `Transaction.updates` và được xác minh như thường.
    return PurchaseAttempt(productID: productID, state: .pending)
  }

  func currentEntitlements() async -> [PurchaseAttempt] {
    // Khôi phục trên máy mới: đồng bộ từ App Store trước, rồi mới đọc.
    // Sync hỏng thì vẫn đọc dữ liệu máy đã có — không chặn khôi phục.
    try? await AppStore.sync()
    var attempts: [PurchaseAttempt] = []
    for await result in Transaction.currentEntitlements {
      guard case .verified(let transaction) = result else { continue }
      pending[String(transaction.id)] = transaction
      attempts.append(
        PurchaseAttempt(
          productID: transaction.productID, appAccountToken: transaction.appAccountToken,
          state: .verified(transactionID: String(transaction.id))))
    }
    return attempts
  }

  func finish(transactionID: String) async {
    guard let transaction = pending.removeValue(forKey: transactionID) else { return }
    await transaction.finish()
  }

  func observeTransactions(verify: @escaping @Sendable (PurchaseAttempt) async -> UpdateDisposition) async {
    for await result in Transaction.updates {
      // Không kiểm được chữ ký thì bỏ qua, KHÔNG finish: giao dịch không
      // tin được không bao giờ được dọn khỏi hàng đợi như thể đã xử lý.
      // Nó sẽ được gửi lại, và vẫn bị bỏ qua cho tới khi kiểm được.
      guard case .verified(let transaction) = result else { continue }
      await handle(transaction, verify: verify)
      // Xác minh hỏng: để nguyên trong hàng đợi — `reconcileUnfinished` thử lại.
    }
  }

  /// Đối soát (Devin #920): `Transaction.updates` KHÔNG phát lại khi mạng về hay khi người mua đăng nhập, nên
  /// giao dịch xác minh hỏng (mất mạng, chưa có phiên) nằm chờ mãi. Lượt này duyệt mọi giao dịch chưa finish
  /// và gửi xác minh lại — gọi khi mở app, đổi phiên, có mạng lại, về tiền cảnh. Chỉ finish khi server xác
  /// minh xong; giao dịch đang xác minh ở luồng khác thì bỏ qua (không gửi trùng).
  func reconcileUnfinished(verify: @escaping @Sendable (PurchaseAttempt) async -> UpdateDisposition) async {
    for await result in Transaction.unfinished {
      guard case .verified(let transaction) = result else { continue }
      await handle(transaction, verify: verify)
    }
  }

  private func handle(_ transaction: Transaction, verify: @escaping @Sendable (PurchaseAttempt) async -> UpdateDisposition) async {
    let id = String(transaction.id)
    guard inFlight.insert(id).inserted else { return }
    defer { inFlight.remove(id) }
    pending[id] = transaction
    let attempt = PurchaseAttempt(
      productID: transaction.productID, appAccountToken: transaction.appAccountToken,
      state: .verified(transactionID: id))
    // Verified and permanently-rejected both finish (rejected grants
    // nothing; it only stops endless re-verification). Transient failure
    // or no session keeps the transaction for the next reconcile.
    if await verify(attempt) != .keepForRetry {
      await transaction.finish()
      pending.removeValue(forKey: id)
    }
  }
}

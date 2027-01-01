import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// The plans above the one in use, each with its price, its button and what it adds.
///
/// Chọn gói (Kiệt 01/01/2027: "thẻ mua gói làm gọn gàng… dùng gói thấp thì hiện gói cao hơn"): bỏ màn lớn có ảnh và
/// bảng so sánh, mỗi gói là một thẻ. Bấm nút là sang thẳng tấm mua của Apple.
///
/// - Mua CHỈ qua App Store: app và trang web không nhận thẻ, không có trang thanh toán riêng để ai tấn công.
/// - Quyền lợi chỉ nêu thứ có trong `TierPlan.advertisedFeatures` và bản Release giao được.
/// - Cửa hàng chưa mở: giá giả định kèm nhãn, nút tắt; có product thật thì tên và giá do StoreKit trả về.
struct PaywallView: View {
  @State private var controller: PurchaseController
  @Environment(\.openURL) private var openURL
  @State private var access = PlanAccess.shared

  init(controller: PurchaseController) {
    _controller = State(initialValue: controller)
  }

  private var products: [StoreProduct] {
    if case .ready(let p, _) = controller.state { return p }
    return []
  }

  private var missingTiers: [PurchaseTier] {
    if case .ready(_, let missing) = controller.state { return missing }
    return []
  }

  private func product(_ tier: PurchaseTier) -> StoreProduct? {
    products.first { controller.tier(for: $0) == tier }
  }

  /// Sample prices only while the store is not configured at all. A partial
  /// or failed catalogue must never price a tier from sample data.
  private var hypothetical: Bool { controller.state == .unconfigured }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        if controller.state == .loading {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else {
          if controller.tier.higher.isEmpty { topPlan }
          ForEach(controller.tier.higher, id: \.self) { card($0) }
        }
        if !missingTiers.isEmpty { note(String(localized: "paywall.v2.partial")) }
        noticeView
        if case .failed(let failure) = controller.state {
          note(message(for: failure))
          Button(String(localized: "paywall.error.retry")) { Task { await controller.load() } }
            .font(DS.TextStyle.footnote.weight(.semibold))
            .accessibilityIdentifier("paywall.retry")
        }
        footerView
        #if DEBUG
          debugTier
        #endif
      }
      .padding(DS.Spacing.md)
      .phoneColumn(680)
    }
    .navigationTitle(Text("paywall.title"))
    .navigationBarTitleDisplayMode(.inline)
    .ascndPage()
    .loadTask { await controller.load() }
    .accessibilityIdentifier("paywall.screen")
  }

  // MARK: - Một gói

  private func card(_ tier: PurchaseTier) -> some View {
    let p = product(tier)
    let busy = p != nil && controller.purchasingID == p?.id
    let closed = p == nil
    return VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: tier.localizedName)
        .font(DS.TextStyle.sized(26, .bold))
        .tracking(-0.4)
        .accessibilityAddTraits(.isHeader)
      Text(tier == .max ? "paywall.for.max" : "paywall.for.plus")
        .font(DS.TextStyle.sized(16))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .padding(.top, 2)
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(verbatim: priceText(tier))
          .font(DS.TextStyle.sized(20, .bold).monospacedDigit())
        Text(verbatim: priceSub(tier))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .accessibilityElement(children: .combine)
      .padding(.top, DS.Spacing.md)
      Button {
        if let p { Task { await controller.buy(p) } }
      } label: {
        HStack(spacing: 8) {
          if busy { ProgressView() }
          Text(verbatim: buyTitle(tier, closed: closed))
        }
      }
      .buttonStyle(.wideFilled)
      .disabled(closed || controller.purchasingID != nil || controller.restoring)
      .accessibilityIdentifier("paywall.buy.\(tier.rawValue)")
      .padding(.top, 12)
      Text(verbatim: buyDisclosure(p))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 10)
      Divider().padding(.vertical, DS.Spacing.md)
      Text(tier == .max ? "paywall.adds.max" : "paywall.adds.plus")
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      ForEach(perks(tier), id: \.self) { perk in
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Image(systemName: "checkmark")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
          Text(verbatim: perk).font(DS.TextStyle.sized(16))
        }
        .padding(.top, 11)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(20)
    .frame(maxWidth: .infinity, alignment: .leading)
    .dsCard()
  }

  /// Chỉ nêu phần gói này THÊM so với gói ngay dưới. Max hôm nay chỉ hơn Plus ở số lần chụp món mỗi ngày.
  private func perks(_ tier: PurchaseTier) -> [String] {
    let scans = String(localized: "paywall.perk.scans \(TierPlan.dailyAI(tier) ?? 0)")
    guard tier != .max else { return [scans] }
    return [
      scans, String(localized: "paywall.v2.f.bodyCheck"), String(localized: "paywall.v2.f.weekly"),
      String(localized: "paywall.v2.f.trends"),
    ]
  }

  /// Đã ở gói cao nhất: không còn gì để bán.
  private var topPlan: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("paywall.v2.member.paid \(controller.tier.localizedName)").font(DS.TextStyle.headline)
      Text("paywall.top").font(DS.TextStyle.sized(16)).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .padding(20)
    .frame(maxWidth: .infinity, alignment: .leading)
    .dsCard()
  }

  private func note(_ text: String) -> some View {
    Text(verbatim: text)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func priceText(_ tier: PurchaseTier) -> String {
    if let p = product(tier) { return p.displayPrice }
    guard hypothetical else { return "—" }
    return TierPlan.hypotheticalPrice(tier, .month).map(Self.vnd) ?? "—"
  }

  private func priceSub(_ tier: PurchaseTier) -> String {
    if let p = product(tier) {
      if let period = p.period { return Self.periodText(period) }
      return p.displayName
    }
    if hypothetical {
      return String(localized: "paywall.v2.perMonth")
    }
    return ""
  }

  /// Duration exactly as StoreKit reported it — no period, no claim.
  static func periodText(_ period: StoreProduct.Period) -> String {
    if period.value == 1 {
      switch period.unit {
      case .day: return String(localized: "paywall.v2.perDayUnit")
      case .week: return String(localized: "paywall.v2.perWeek")
      case .month: return String(localized: "paywall.v2.perMonth")
      case .year: return String(localized: "paywall.v2.perYear")
      }
    }
    let unit = String(localized: "paywall.v2.unit.\(period.unit.rawValue)")
    return String(localized: "paywall.v2.every \(period.value) \(unit)")
  }

  static func vnd(_ amount: Int) -> String {
    amount.formatted(.number.grouping(.automatic).locale(Locale(identifier: "vi_VN"))) + "đ"
  }

  private func buyTitle(_ tier: PurchaseTier, closed: Bool) -> String {
    guard closed else { return String(localized: "paywall.choose \(tier.localizedName)") }
    return hypothetical ? String(localized: "paywall.v2.closed") : String(localized: "paywall.v2.unavailable")
  }

  /// Auto-renew disclosure next to the buy button, naming the real price and
  /// period StoreKit returned. Sample-price state keeps its sample label.
  private func buyDisclosure(_ p: StoreProduct?) -> String {
    if hypothetical { return String(localized: "paywall.v2.hypothetical") }
    guard let p else { return String(localized: "paywall.v2.cancelAnytime") }
    if let period = p.period {
      return String(localized: "paywall.v2.autoRenew \(p.displayPrice) \(Self.periodText(period))")
    }
    return String(localized: "paywall.v2.autoRenewNoPeriod \(p.displayPrice)")
  }

  private var restoreTitle: String {
    controller.restoring ? String(localized: "paywall.restoring") : String(localized: "paywall.restore")
  }

  @ViewBuilder private var noticeView: some View {
    switch controller.notice {
    case .purchased:
      Text("paywall.purchased").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.readinessGreen.swiftUI)
    case .restored:
      Text("paywall.restored").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.readinessGreen.swiftUI)
    case .pending:
      Text("paywall.pending").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    case .inactive(let lifecycle):
      Text(verbatim: lifecycleMessage(lifecycle))
        .font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    case .failed(let failure):
      Text(message(for: failure)).font(DS.TextStyle.footnote).foregroundStyle(DS.Color.destructive.swiftUI)
    case nil:
      EmptyView()
    }
  }

  @ViewBuilder private var footerLinks: some View {
    Button(restoreTitle) { Task { await controller.restore() } }
      .disabled(controller.restoring || controller.purchasingID != nil)
      .accessibilityIdentifier("paywall.restore")
    Button(String(localized: "paywall.manage")) {
      if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
    }
    .multilineTextAlignment(.leading)
    .accessibilityIdentifier("paywall.manage")
    if let url = SiteLink.terms.url {
      Link("paywall.legal", destination: url)
        .accessibilityIdentifier("paywall.legal")
    }
  }

  private var footerView: some View {
    VStack(alignment: .leading, spacing: 12) {
      note(String(localized: "paywall.v2.freeNote"))
      note(String(localized: "paywall.v2.disclosure"))
      VStack(alignment: .leading, spacing: 12) { footerLinks }
        .font(DS.TextStyle.footnote.weight(.medium))
    }
    .padding(.horizontal, 4)
  }

  #if DEBUG
    /// Bản Debug: ép một gói giả để thử khoá tính năng (bản Release không có).
    private var debugTier: some View {
      VStack(alignment: .leading, spacing: 6) {
        Text(verbatim: "Debug · gói giả để thử khoá (Release không khoá)")
          .font(.caption2.weight(.bold).monospaced())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Picker(
          selection: Binding(get: { access.forcedTier?.rawValue ?? "off" }, set: { access.force(PurchaseTier(rawValue: $0)) })
        ) {
          Text(verbatim: "Tắt").tag("off")
          ForEach(PurchaseTier.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag($0.rawValue) }
        } label: {
          Text(verbatim: "Gói giả")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("paywall.debugTier")
        HStack {
          Text(verbatim: "Lượt AI tuần này: \(access.usedThisWeek)/\(TierPlan.freeWeeklyAI)")
          Spacer()
          Button(String("Đặt lại")) { access.resetUses() }
        }
        .font(.caption.monospaced())
      }
      .padding(10)
      .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: 12))
    }
  #endif

  /// Câu báo lỗi gọi đúng tên lỗi — không nói "quá tải" hay "thử lại sau"
  /// khi lỗi thật là "chưa triển khai" hay "chưa đăng nhập".
  private func message(for failure: PurchaseFailure) -> String {
    switch failure {
    case .notConfigured: String(localized: "paywall.error.notConfigured")
    case .noProducts: String(localized: "paywall.error.noProducts")
    case .notSignedIn: String(localized: "paywall.error.notSignedIn")
    case .invalidAccount: String(localized: "paywall.error.invalidAccount")
    case .storeUnavailable: String(localized: "paywall.error.storeUnavailable")
    case .unverified: String(localized: "paywall.error.unverified")
    case .verificationFailed(let edge):
      switch edge {
      case .notDeployed: String(localized: "paywall.error.notDeployed")
      case .offline: String(localized: "paywall.error.offline")
      case .unauthorised: String(localized: "paywall.error.unauthorised")
      default: String(localized: "paywall.error.verificationFailed")
      }
    case .nothingToRestore: String(localized: "paywall.error.nothingToRestore")
    case .rejected: String(localized: "paywall.error.rejected")
    case .invalidConfiguration: String(localized: "paywall.error.invalidConfiguration")
    case .entitlementUnconfirmed: String(localized: "paywall.error.verificationFailed")
    }
  }

  private func lifecycleMessage(_ lifecycle: SubscriptionLifecycle) -> String {
    switch lifecycle {
    case .gracePeriod: String(localized: "paywall.lifecycle.grace")
    case .billingRetry: String(localized: "paywall.lifecycle.billingRetry")
    case .expired: String(localized: "paywall.lifecycle.expired")
    case .revoked: String(localized: "paywall.lifecycle.revoked")
    case .active, .inactive: String(localized: "paywall.lifecycle.inactive")
    }
  }
}

extension PurchaseTier {
  /// Tên gói hiện cho người dùng — "Plus"/"Max" là tên sản phẩm, vẫn qua
  /// xcstrings như mọi chữ khác trong app.
  var localizedName: String {
    switch self {
    case .free: String(localized: "paywall.tier.free")
    case .plus: String(localized: "paywall.tier.plus")
    case .max: String(localized: "paywall.tier.max")
    }
  }
}

extension PurchaseTier {
  /// Các gói trên gói này, thấp trước.
  var higher: [PurchaseTier] {
    switch self {
    case .free: [.plus, .max]
    case .plus: [.max]
    case .max: []
    }
  }
}

/// Hàng gói ở đầu Cài đặt: "Nâng cấp lên Plus hoặc Max", đang ở Plus thì "Nâng cấp lên Max", ở Max thì chỉ nêu gói.
/// Controller giữ trong `@State` và dùng chung với trang gói nên gói vừa mua hiện ngay khi quay lại.
struct PlanSettingsRow: View {
  @State private var controller: PurchaseController

  init(controller: PurchaseController) {
    _controller = State(initialValue: controller)
  }

  var body: some View {
    NavigationLink {
      PaywallView(controller: controller)
    } label: {
      Label {
        Text(verbatim: title)
      } icon: {
        Image(systemName: controller.tier == .max ? "checkmark.circle" : "arrow.up.circle")
      }
    }
    .accessibilityIdentifier("settings.plan")
    .loadTask { await controller.load() }
  }

  private var title: String {
    let up = controller.tier.higher.map(\.localizedName)
    return switch up.count {
    case 0: String(localized: "paywall.v2.member.paid \(controller.tier.localizedName)")
    case 1: String(localized: "paywall.upgrade.one \(up[0])")
    default: String(localized: "paywall.upgrade.two \(up[0]) \(up[1])")
    }
  }
}

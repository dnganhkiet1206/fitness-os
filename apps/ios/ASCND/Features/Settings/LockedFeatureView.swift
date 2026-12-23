import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thẻ khi chạm vào tính năng bị khoá (mock E, Kiệt duyệt 05/12). Không có ngõ cụt: luôn
/// có lối miễn phí (ghi tay) bên dưới nút xem gói. Chỉ hiện khi người dùng tự chạm vào tính
/// năng — không bao giờ bật lên như quảng cáo.
struct LockedFeatureView: View {
  let feature: PremiumFeature
  /// Chữ của lối miễn phí ("Ghi món bằng tay · miễn phí"); `nil` thì đóng bằng "Đóng" ở đầu tấm.
  var freeTitle: String?
  var onFree: () -> Void = {}

  @Environment(AppServices.self) private var services: AppServices?
  @Environment(\.dismiss) private var dismiss
  @State private var access = PlanAccess.shared
  @State private var paywall: PurchaseController?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          KoaSpotScene(spot: spot, line: line)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
          VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            badge
            Text(verbatim: title)
              .font(DS.TextStyle.title)
              .accessibilityAddTraits(.isHeader)
            Text(verbatim: detail)
              .font(DS.TextStyle.body)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 4)
          if spent { meter }
        }
        .padding(DS.Spacing.md)
        .phoneColumn()
      }
      // màn chụp món mở hết màn: nội dung đứng giữa, không dồn lên trên để trống nửa dưới
      .defaultScrollAnchor(.center, for: .alignment)
      .scrollBounceBehavior(.basedOnSize)
      .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button(String(localized: "common.close")) { dismiss() }
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .ascndPage()
    }
    .fittedPageSheet()
    .sheet(isPresented: Binding(get: { paywall != nil }, set: { if !$0 { paywall = nil } })) {
      if let paywall {
        NavigationStack {
          PaywallView(controller: paywall, legalLang: services?.preferences.lang, initial: feature.requiredTier)
            .toolbar {
              ToolbarItem(placement: .topBarLeading) {
                Button(String(localized: "common.close")) { self.paywall = nil }
              }
            }
        }
        .pageSheet()
      }
    }
    .accessibilityIdentifier("locked.\(feature.rawValue)")
  }

  /// Gói Free đã dùng hết lượt AI của tuần (chụp món, đo mỡ), khác với tính năng chỉ có ở gói trả phí.
  private var spent: Bool { feature.usesFreeAIAllowance && access.tier == .free }

  private var badge: some View {
    Label {
      Text(verbatim: feature.requiredTier.localizedName.uppercased())
    } icon: {
      Image(systemName: "sparkle")
    }
    .font(DS.TextStyle.sized(11, .heavy)).tracking(1.1)
    .foregroundStyle(Color(red: 0.35, green: 0.28, blue: 0.09))
    .padding(.horizontal, 11).padding(.vertical, 5)
    .background(
      LinearGradient(
        colors: [Color(red: 0.96, green: 0.90, blue: 0.72), Color(red: 0.89, green: 0.78, blue: 0.49)],
        startPoint: .leading, endPoint: .trailing),
      in: Capsule())
  }

  /// Koa đứng cạnh đúng thứ người dùng vừa chạm vào (23/12: trước là một ảnh cắt nửa người, nói về trò chuyện).
  private var spot: KoaSpot {
    switch feature {
    case .scanFood: .nutrition
    case .bodyCheck: .photos
    case .weeklyAISummary: .weekSome
    case .longTrends, .full3DLibrary: .journey
    }
  }

  private var line: String {
    if spent { return String(localized: "locked.koa.monday") }
    return feature == .weeklyAISummary ? String(localized: "locked.koa.weekly") : String(localized: "locked.koa.trends")
  }

  /// Tên của thứ mở ra được, không phải "Đây là tính năng Plus".
  private var title: String {
    switch feature {
    case .scanFood where spent: String(localized: "locked.out.scanFood")
    case .bodyCheck where spent: String(localized: "locked.out.bodyCheck")
    case .weeklyAISummary: String(localized: "paywall.v2.f.weekly")
    case .longTrends: String(localized: "locked.trends.title")
    default: String(localized: "locked.title \(feature.requiredTier.localizedName)")
    }
  }

  private var detail: String {
    let tier = feature.requiredTier.localizedName
    if spent { return String(localized: "locked.detail.allowance \(TierPlan.freeWeeklyAI) \(tier)") }
    return switch feature {
    case .weeklyAISummary: String(localized: "locked.weekly.detail \(tier)")
    case .longTrends: String(localized: "locked.trends.detail \(tier)")
    default: String(localized: "locked.detail.tier \(tier)")
    }
  }

  private var meter: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("locked.meter").font(DS.TextStyle.sized(12.5, .semibold))
        Spacer()
        Text("locked.meter.used \(min(access.usedThisWeek, TierPlan.freeWeeklyAI)) \(TierPlan.freeWeeklyAI)")
          .font(DS.TextStyle.sized(12.5))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      HStack(spacing: 6) {
        ForEach(0..<TierPlan.freeWeeklyAI, id: \.self) { i in
          Capsule()
            .fill(i < access.usedThisWeek ? DS.Color.primary.swiftUI : DS.Color.border.swiftUI)
            .frame(height: 7)
        }
      }
      .accessibilityHidden(true)
    }
    .padding(14)
    .todayCard()
    .accessibilityElement(children: .combine)
  }

  private var buttons: some View {
    VStack(spacing: 9) {
      Button {
        paywall = services?.makePurchaseController()
      } label: {
        Text("locked.seePlan \(feature.requiredTier.localizedName)")
      }
      .buttonStyle(.wideFilled)
      .accessibilityIdentifier("locked.seePlan")
      if let freeTitle {
        Button { onFree() } label: { Text(verbatim: freeTitle) }
          .buttonStyle(.wideOutline)
          .accessibilityIdentifier("locked.free")
      }
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.top, DS.Spacing.sm)
    .barBottomRoom()
    .ascndBottomBar()
  }
}

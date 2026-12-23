import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thẻ khi chạm vào tính năng bị khoá (mock E, Kiệt duyệt 05/12). Không có ngõ cụt: luôn
/// có lối miễn phí (ghi tay) bên dưới nút xem gói. Chỉ hiện khi người dùng tự chạm vào tính
/// năng — không bao giờ bật lên như quảng cáo.
struct LockedFeatureView: View {
  let feature: PremiumFeature
  /// Chữ của lối miễn phí ("Ghi món bằng tay · miễn phí"); `nil` thì chỉ có nút đóng.
  var freeTitle: String?
  var onFree: () -> Void = {}

  @Environment(AppServices.self) private var services: AppServices?
  @Environment(\.dismiss) private var dismiss
  @State private var access = PlanAccess.shared
  @State private var paywall: PurchaseController?

  var body: some View {
    NavigationStack {
      GeometryReader { geo in
      ScrollView {
        VStack(spacing: 14) {
          // Ảnh cao theo màn: ở màn toàn phần (chụp món) không để nửa dưới trống.
          Color.clear
            .frame(height: max(210, geo.size.height * 0.48))
            .overlay {
              Image(feature == .scanFood ? "DayMealScene" : "AskKoaScene").resizable().scaledToFill()
                .accessibilityHidden(true)
            }
            .overlay {
              LinearGradient(
                colors: [DS.Color.background.swiftUI.opacity(0), DS.Color.background.swiftUI],
                startPoint: .init(x: 0.5, y: 0.55), endPoint: .bottom)
            }
            .clipped()
          VStack(spacing: 12) {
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
            Text(title)
              .font(DS.TextStyle.sized(23, .bold))
              .tracking(-0.5)
              .multilineTextAlignment(.center)
              .accessibilityAddTraits(.isHeader)
            Text(detail)
              .font(DS.TextStyle.sized(14))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .multilineTextAlignment(.center)
              .fixedSize(horizontal: false, vertical: true)
            if feature.usesFreeAIAllowance, access.tier == .free { meter }
          }
          .padding(.horizontal, 22)
        }
      }
      .scrollIndicators(.hidden)
      }
      .ignoresSafeArea(edges: .top)
      .background(DS.Color.background.swiftUI)
      .safeAreaInset(edge: .bottom) { buttons }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button { dismiss() } label: {
            Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
          }
          .accessibilityLabel(Text(String(localized: "common.close")))
        }
      }
      .toolbarBackground(.hidden, for: .navigationBar)
      .navigationDestination(isPresented: Binding(get: { paywall != nil }, set: { if !$0 { paywall = nil } })) {
        if let paywall { PaywallView(controller: paywall, legalLang: services?.preferences.lang, initial: feature.requiredTier) }
      }
    }
    .fullSheet()
    .accessibilityIdentifier("locked.\(feature.rawValue)")
  }

  private var title: String {
    if feature.usesFreeAIAllowance, access.tier == .free {
      return feature == .scanFood
        ? String(localized: "locked.out.scanFood") : String(localized: "locked.out.bodyCheck")
    }
    return String(localized: "locked.title \(feature.requiredTier.localizedName)")
  }

  private var detail: String {
    if feature.usesFreeAIAllowance, access.tier == .free {
      return String(localized: "locked.detail.allowance \(TierPlan.freeWeeklyAI) \(feature.requiredTier.localizedName)")
    }
    return String(localized: "locked.detail.tier \(feature.requiredTier.localizedName)")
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
    .background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(DS.Color.border.swiftUI.opacity(0.6), lineWidth: 0.5))
    .accessibilityElement(children: .combine)
  }

  private var buttons: some View {
    VStack(spacing: 9) {
      Button {
        paywall = services?.makePurchaseController()
      } label: {
        Text("locked.seePlan \(feature.requiredTier.localizedName)")
          .font(DS.TextStyle.sized(16, .semibold))
          .foregroundStyle(DS.Color.primaryForeground.swiftUI)
          .frame(maxWidth: .infinity, minHeight: 50)
          .background(DS.Color.primary.swiftUI, in: Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("locked.seePlan")
      Button {
        if freeTitle != nil { onFree() } else { dismiss() }
      } label: {
        Text(verbatim: freeTitle ?? String(localized: "common.close"))
          .font(DS.TextStyle.sized(16, .semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(maxWidth: .infinity, minHeight: 50)
          .background(DS.Color.secondary.swiftUI, in: Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("locked.free")
    }
    .padding(.horizontal, 20)
    .padding(.top, 10)
    .padding(.bottom, 6)
    .background(DS.Color.background.swiftUI.ignoresSafeArea(edges: .bottom))
  }
}

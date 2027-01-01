import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Cổng sau đăng nhập (#527 1.3) — `app/_layout.tsx:292` @ fac9ac2:
///
/// - hồ sơ chưa xong onboarding → luồng onboarding, app (tab, luồng tập, đồng
///   bộ đọc) chưa dựng — RN cũng chưa gắn Stack / `HealthAutoSync` ở đây;
/// - đọc hỏng mà không có bản nhớ → "không tải được" + Thử lại + Đăng xuất
///   (lối thoát khi hàng hồ sơ mất hẳn — thử lại mãi vẫn hỏng);
/// - không có hàng hồ sơ, hay đã xong → app.
///
/// Người quay lại không bao giờ thấy màn chờ khi offline: `OnboardingGate` đọc
/// bản nhớ trên máy trước rồi mới hỏi server.
struct OnboardingGateView<Content: View>: View {
  let userId: String
  @ViewBuilder let content: Content
  @Environment(AppServices.self) private var services
  @State private var gate: OnboardingGate?
  @State private var retrying = false
  /// Quyền còn phải hỏi trên máy này; `nil` là đang đọc.
  @State private var asks: [PermissionAsk]?

  var body: some View {
    Group {
      if let gate {
        switch gate.state {
        case .checking:
          DSLoadingView(message: String(localized: "rootgate.loading"))
        // Hỏi quyền trước mọi thứ khác (Kiệt 01/01/2027), nên app và onboarding chưa dựng.
        case .needsOnboarding where asks == nil, .completed where asks == nil:
          DSLoadingView(message: String(localized: "rootgate.loading"))
        case .needsOnboarding where asks?.isEmpty == false, .completed where asks?.isEmpty == false:
          PermissionStage(userId: userId, pages: asks ?? []) { asks = [] }
        case .needsOnboarding:
          OnboardingFlowView(userId: userId, gate: gate)
        case .completed:
          #if DEBUG
            // Soát giao diện onboarding trên tài khoản đã xong (không dùng ở Release).
            if ProcessInfo.processInfo.environment["ASCND_DEBUG_ONBOARDING"] == "1" {
              OnboardingFlowView(userId: userId, gate: gate)
            } else {
              content
            }
          #else
            content
          #endif
        case .failed:
          failed(gate)
        }
      } else {
        DSLoadingView(message: String(localized: "rootgate.loading"))
      }
    }
    .task {
      // Mở chốt tài khoản TRƯỚC khi đọc nháp / cờ đã xong (#431): chốt đang
      // đóng thì đọc không thấy gì, và người cũ đã xong sẽ bị đẩy vào onboarding.
      // `SignedInScope` gọi lại sau — gọi hai lần là vô hại.
      await services.forgetOtherAccounts(keeping: userId)
      let g = services.makeOnboardingGate(userId: userId)
      gate = g
      async let left = PermissionAsk.load(services.health)
      await g.check()
      asks = await left
    }
    // Có mạng lại thì tự đọc lại, không bắt người dùng bấm "Thử lại".
    .onChange(of: services.sync.online) { _, online in
      guard online, let gate, case .failed = gate.state else { return }
      Task { await gate.check() }
    }
  }

  private func failed(_ gate: OnboardingGate) -> some View {
    VStack(spacing: DS.Spacing.md) {
      Image(systemName: "icloud.slash")
        .font(.title2)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
      Text(String(localized: "onboarding.gate.failed"))
        .font(DS.TextStyle.headline)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .multilineTextAlignment(.center)
        .accessibilityAddTraits(.isHeader)
      Text(String(localized: "onboarding.gate.failed.hint"))
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .multilineTextAlignment(.center)
      DSButton(String(localized: "onboarding.gate.retry"), style: .secondary) {
        Task {
          retrying = true
          await gate.check()
          retrying = false
        }
      }
      .disabled(retrying)
      Button(String(localized: "onboarding.gate.signOut")) {
        Task { await services.session.signOut() }
      }
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .frame(minHeight: 44)
    }
    .padding(DS.Spacing.lg)
    .phoneColumn()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { WarmPaper() }
  }
}

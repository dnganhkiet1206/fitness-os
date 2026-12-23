import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn Gói ASCND (làm lại 05/12 theo mock `docs/design/mocks/sleep-log-and-plans.html`, Kiệt
/// duyệt; ảnh Koa do Kiệt gửi).
///
/// - Hai gói Plus / Max đặt cạnh nhau; một bảng so sánh bên dưới. Chạm một gói thì cột của
///   gói đó sáng lên và nút mua đổi theo.
/// - Quyền lợi lấy từ `TierPlan.advertisedFeatures` — chỉ những gì bản
///   Release giao được hôm nay; 3D Debug không được quảng cáo là quyền lợi Max.
/// - Cửa hàng chưa mở (chưa có product ID): hiện giá GIẢ ĐỊNH, có nút Tháng / Năm và nhãn
///   "Giá giả định · cửa hàng chưa mở"; nút mua tắt. Có product thật: tên và giá do StoreKit
///   trả về, không hardcode, không có nút Tháng / Năm (mỗi gói một product).
/// - Khôi phục giao dịch luôn có cho người đã mua.
struct PaywallView: View {
  @State private var controller: PurchaseController
  var legalLang: AppPreferences.Lang?
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.openURL) private var openURL
  @State private var selected: PurchaseTier = .plus
  @State private var period: TierPlan.Period = .year
  @State private var access = PlanAccess.shared
  /// Đã cuộn qua ảnh Koa: thanh trên hiện nền để chữ không chạy dưới nút quay lại.
  @State private var pastHero = false
  /// Vệt sáng chạy dọc cột gói đang chọn (0 → 1) mỗi khi đổi gói.
  @State private var shine: CGFloat = 1
  /// Các dòng so sánh hiện lần lượt khi mở màn.
  @State private var rowsShown = false
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Tên thương hiệu, không dịch.
  private static let brand = "ASCND"

  init(controller: PurchaseController, legalLang: AppPreferences.Lang? = nil, initial: PurchaseTier = .plus) {
    _controller = State(initialValue: controller)
    self.legalLang = legalLang
    _selected = State(initialValue: initial == .max ? .max : .plus)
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
      VStack(spacing: 0) {
        hero
        VStack(alignment: .leading, spacing: 12) {
          if controller.state == .loading {
            HStack(spacing: 8) {
              ProgressView()
              Text("paywall.loading").font(DS.TextStyle.footnote)
            }
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          if hypothetical { periodPicker }
          // Chữ trợ năng: hai thẻ chồng lên nhau, giá không bị bóp nhỏ trong nửa màn.
          let cards = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 10))
          cards {
            pick(.plus)
            pick(.max)
          }
          comparison
          if !missingTiers.isEmpty {
            Text("paywall.v2.partial")
              .font(DS.TextStyle.sized(12.5))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
          }
          freeNote
          noticeView
          if case .failed(let failure) = controller.state {
            Button(String(localized: "paywall.error.retry")) { Task { await controller.load() } }
              .font(DS.TextStyle.footnote.weight(.semibold))
              .accessibilityIdentifier("paywall.retry")
            Text(message(for: failure))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          #if DEBUG
            debugTier
          #endif
          footerView
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.top, 4)
        .phoneColumn(680)
      }
      .padding(.bottom, DS.Spacing.lg)
    }
    .scrollIndicators(.hidden)
    .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 220 } action: { _, past in
      // Nền thanh trên hiện / ẩn: token `scrim` (12/12, cùng kiểu mờ dần của dải trạng thái).
      withAnimation(DSMotion.animation(DSMotion.scrim, reduceMotion: reduceMotion)) { pastHero = past }
    }
    .ignoresSafeArea(edges: .top)
    .background(DS.Color.background.swiftUI)
    .safeAreaInset(edge: .bottom) { buyBar }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button(restoreTitle) { Task { await controller.restore() } }
          .disabled(controller.restoring || controller.purchasingID != nil)
          .accessibilityIdentifier("paywall.restore")
      }
    }
    .toolbarBackground(DS.Color.background.swiftUI, for: .navigationBar)
    .toolbarBackground(pastHero ? .visible : .hidden, for: .navigationBar)
    .navigationBarTitleDisplayMode(.inline)
    .loadTask { await controller.load() }
    // Chọn gói / kỳ hạn: token `selection` (12/12, thay `.snappy` viết tay).
    .animation(DSMotion.animation(DSMotion.selection, reduceMotion: reduceMotion), value: selected)
    .animation(DSMotion.animation(DSMotion.selection, reduceMotion: reduceMotion), value: period)
    .accessibilityIdentifier("paywall.screen")
  }

  // MARK: - Ảnh đầu trang

  private var hero: some View {
    Color.clear
      .frame(height: 330)
      .overlay {
        Image("PlusKoa")
          .resizable()
          .scaledToFill()
          .accessibilityHidden(true)
      }
      .overlay {
        LinearGradient(
          stops: [
            .init(color: DS.Color.background.swiftUI.opacity(0), location: 0.45),
            .init(color: DS.Color.background.swiftUI.opacity(0.78), location: 0.78),
            .init(color: DS.Color.background.swiftUI, location: 1),
          ], startPoint: .top, endPoint: .bottom)
      }
      .overlay(alignment: .bottomLeading) {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 7) {
            Image("BrandMark").resizable().scaledToFit().frame(width: 20, height: 20)
            Text(verbatim: Self.brand)
              .font(DS.TextStyle.sized(12, .heavy)).tracking(1.7)
            Text(verbatim: PurchaseTier.plus.localizedName.uppercased())
              .font(DS.TextStyle.sized(12, .heavy)).tracking(1.7)
              .foregroundStyle(DS.Color.goldLight.swiftUI)
          }
          .accessibilityElement(children: .combine)
          Text("paywall.v2.headline")
            .font(DS.TextStyle.sized(28, .bold))
            .tracking(-0.6)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .padding(.horizontal, DS.Spacing.md)
        .padding(.bottom, 8)
        .phoneColumn(680, alignment: .leading)
      }
      .clipped()
  }

  // MARK: - Chọn gói

  private var periodPicker: some View {
    HStack(spacing: 2) {
      ForEach(TierPlan.Period.allCases, id: \.self) { p in
        let on = period == p
        Button {
          period = p
        } label: {
          HStack(spacing: 6) {
            Text(p == .month ? "paywall.v2.month" : "paywall.v2.year")
            if p == .year, let save = TierPlan.yearlySaving(selected) {
              Text(verbatim: "−\(save)%")
                .font(DS.TextStyle.sized(10.5, .bold))
                .foregroundStyle(DS.Color.readinessGreen.swiftUI)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(DS.Color.readinessGreen.swiftUI.opacity(0.12), in: Capsule())
            }
          }
          .font(DS.TextStyle.sized(13.5, .semibold))
          .foregroundStyle(on ? DS.Color.foreground.swiftUI : DS.Color.secondaryForeground.swiftUI)
          .frame(maxWidth: .infinity, minHeight: 36)
          .background {
            if on {
              RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(DS.Color.card.swiftUI)
                .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("paywall.period.\(p.rawValue)")
      }
    }
    .padding(3)
    .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }

  private static let gold = LinearGradient(
    colors: [
      Color(red: 0.91, green: 0.81, blue: 0.56), Color(red: 0.72, green: 0.58, blue: 0.25),
      Color(red: 0.95, green: 0.87, blue: 0.66), Color(red: 0.79, green: 0.65, blue: 0.34),
    ], startPoint: .topLeading, endPoint: .bottomTrailing)

  private func pick(_ tier: PurchaseTier) -> some View {
    let on = selected == tier
    let current = controller.tier == tier
    return Button {
      selected = tier
    } label: {
      VStack(alignment: .leading, spacing: 0) {
        // Chữ trợ năng: nhãn cao lên và từng che tên gói, nên nằm trong thẻ thay vì cưỡi lên mép.
        if tier == .plus, typeSize.isAccessibilitySize { popularTag.padding(.bottom, 8) }
        HStack(spacing: 7) {
          ZStack {
            Circle().strokeBorder(on ? .clear : DS.Color.controlOutline.swiftUI, lineWidth: 1.5)
            if on {
              Circle().fill(DS.Color.primary.swiftUI)
              Circle().fill(DS.Color.primaryForeground.swiftUI).frame(width: 7, height: 7)
            }
          }
          .frame(width: 19, height: 19)
          Text(verbatim: tier.localizedName).font(DS.TextStyle.sized(17, .bold))
        }
        .padding(.bottom, 9)
        Text(verbatim: priceText(tier))
          .font(DS.TextStyle.sized(20, .bold).monospacedDigit())
          .tracking(-0.5)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        Text(verbatim: priceSub(tier))
          .font(DS.TextStyle.sized(11))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Divider().padding(.vertical, 7)
        Text(verbatim: current ? String(localized: "paywall.v2.current") : pickNote(tier))
          .font(DS.TextStyle.sized(11.5, current ? .semibold : .regular))
          .foregroundStyle(current ? DS.Color.readinessGreen.swiftUI : DS.Color.secondaryForeground.swiftUI)
          .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
          .minimumScaleFactor(0.8)
      }
      .padding(13)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        on ? Color(red: 1, green: 0.99, blue: 0.97) : DS.Color.card.swiftUI,
        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
      )
      // Thẻ đang chọn luôn nền kem: chữ bên trong phải theo chế độ sáng. Trước 22/12, ở chế độ tối tên gói và
      // giá thành trắng trên trắng, không đọc được.
      .environment(\.colorScheme, on ? .light : scheme)
      .overlay {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .strokeBorder(on ? AnyShapeStyle(Self.gold) : AnyShapeStyle(DS.Color.border.swiftUI.opacity(0.7)), lineWidth: 1.5)
      }
      .shadow(color: on ? Color(red: 0.49, green: 0.4, blue: 0.2).opacity(0.28) : .clear, radius: 14, y: 8)
      .overlay(alignment: .topLeading) {
        if tier == .plus, !typeSize.isAccessibilitySize {
          popularTag.offset(x: 12, y: -10)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier("paywall.pick.\(tier.rawValue)")
  }

  private var popularTag: some View {
    Text("paywall.v2.popular")
      .font(DS.TextStyle.sized(10, .heavy)).tracking(0.8)
      .foregroundStyle(Color(red: 0.23, green: 0.18, blue: 0.05))
      .padding(.horizontal, 9).padding(.vertical, 4)
      .background(Self.gold, in: Capsule())
  }

  private func priceText(_ tier: PurchaseTier) -> String {
    if let p = product(tier) { return p.displayPrice }
    guard hypothetical else { return "—" }
    return TierPlan.hypotheticalPrice(tier, period).map(Self.vnd) ?? "—"
  }

  private func priceSub(_ tier: PurchaseTier) -> String {
    if let p = product(tier) {
      if let period = p.period { return Self.periodText(period) }
      return p.displayName
    }
    if hypothetical {
      return period == .year ? String(localized: "paywall.v2.perYear") : String(localized: "paywall.v2.perMonth")
    }
    return String(localized: "paywall.v2.unavailable")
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

  private func pickNote(_ tier: PurchaseTier) -> String {
    if hypothetical, period == .year, let y = TierPlan.hypotheticalPrice(tier, .year) {
      return String(localized: "paywall.v2.monthly \(Self.vnd(TierPlan.perMonth(yearPrice: y)))")
    }
    return tier == .plus ? String(localized: "paywall.v2.note.plus") : String(localized: "paywall.v2.note.max")
  }

  static func vnd(_ amount: Int) -> String {
    amount.formatted(.number.grouping(.automatic).locale(Locale(identifier: "vi_VN"))) + "đ"
  }

  // MARK: - So sánh

  private struct Row: Identifiable {
    let id: String
    let icon: String
    let label: String
    let plus: String?
    let max: String?
  }

  private var rows: [Row] {
    let ai = { (t: PurchaseTier) in TierPlan.dailyAI(t).map { String(localized: "paywall.v2.perDay \($0)") } }
    return [
      Row(id: "scanFood", icon: "camera.aperture", label: String(localized: "paywall.v2.f.scanFood"), plus: ai(.plus), max: ai(.max)),
      Row(id: "bodyCheck", icon: "figure.stand", label: String(localized: "paywall.v2.f.bodyCheck"), plus: "✓", max: "✓"),
      Row(id: "weekly", icon: "wand.and.sparkles", label: String(localized: "paywall.v2.f.weekly"), plus: "✓", max: "✓"),
      Row(id: "trends", icon: "chart.line.uptrend.xyaxis", label: String(localized: "paywall.v2.f.trends"), plus: "✓", max: "✓"),
    ]
  }

  /// Màu đồng đậm cho ký hiệu / dấu ✓ của gói đang chọn — đọc rõ trên nền kem.
  private static let bronze = Color(red: 0.56, green: 0.42, blue: 0.14)
  private static let cream = LinearGradient(
    colors: [Color(red: 1, green: 0.98, blue: 0.93), Color(red: 0.98, green: 0.93, blue: 0.82)],
    startPoint: .top, endPoint: .bottom)

  /// Bảng so sánh (Kiệt 05/12: "vẽ lại icon, bố cục đẹp hơn sang hơn"): một tông champagne —
  /// icon cùng kiểu (ô kem, ký hiệu đồng), cột gói đang chọn là MỘT khối kem viền vàng liền từ
  /// tiêu đề tới dòng cuối, đường kẻ chỉ chạy dưới phần chữ để không cắt ngang cột.
  private var comparison: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        Text("paywall.v2.compare")
          .lineLimit(1)
          .minimumScaleFactor(0.5)  // "COMPARAR" không gãy giữa từ ở cỡ chữ lớn
          .font(DS.TextStyle.sized(11, .heavy))
          .tracking(1.2)
          .textCase(.uppercase)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .padding(.trailing, 8)
          .frame(maxWidth: .infinity, alignment: .leading)
        column(header: PurchaseTier.plus.localizedName, tier: .plus)
        column(header: PurchaseTier.max.localizedName, tier: .max)
      }
      .frame(minHeight: 40)
      .padding(.top, 8)
      ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
        if i > 0 {
          Rectangle()
            .fill(DS.Color.border.swiftUI.opacity(0.55))
            .frame(height: 0.5)
            .padding(.leading, 38)
            .padding(.trailing, Self.compareColumn * 2 + 8)
        }
        HStack(spacing: 0) {
          HStack(spacing: 12) {
            FeatureTile(icon: r.icon)
            Text(verbatim: r.label)
              .font(DS.TextStyle.sized(13.5, .medium))
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 11)
          .padding(.trailing, 6)
          cell(r.plus, tier: .plus, index: i)
          cell(r.max, tier: .max, index: i)
        }
        .accessibilityElement(children: .combine)
        .opacity(rowsShown ? 1 : 0)
        .offset(y: rowsShown ? 0 : 10)
        .animation(reduceMotion ? nil : .smooth(duration: 0.45).delay(0.15 + 0.07 * Double(i)), value: rowsShown)
      }
    }
    .padding(.leading, 14)
    .padding(.trailing, 4)
    .padding(.bottom, 8)
    // Cột của gói đang chọn: MỘT khối liền (tô từng ô thì góc vuông / tròn lẫn lộn — Kiệt 05/12).
    .background(alignment: .trailing) {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .fill(Self.cream)
        .overlay {
          // Vệt sáng chạy từ tiêu đề xuống dòng cuối khi đổi gói.
          GeometryReader { g in
            LinearGradient(
              colors: [.white.opacity(0), .white.opacity(0.85), .white.opacity(0)], startPoint: .top, endPoint: .bottom
            )
            .frame(height: 110)
            .offset(y: -110 + shine * (g.size.height + 110))
          }
          .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
          .allowsHitTesting(false)
        }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Self.gold, lineWidth: 1))
        .frame(width: Self.compareColumn - 4)
        .padding(.vertical, 6)
        .padding(.trailing, (selected == .plus ? Self.compareColumn : 0) + 6)
    }
    .background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(DS.Color.border.swiftUI.opacity(0.6), lineWidth: 0.5)
    )
    .shadow(color: Color(red: 0.42, green: 0.33, blue: 0.15).opacity(0.08), radius: 12, y: 6)
    .onAppear {
      rowsShown = true
      sweep(delay: 0.5)
    }
    .onChange(of: selected) { sweep(delay: 0.12) }
  }

  /// Cho vệt sáng chạy lại từ đầu cột. Giảm chuyển động: không chạy.
  private func sweep(delay: Double) {
    guard !reduceMotion else { return }
    var reset = Transaction()
    reset.disablesAnimations = true
    withTransaction(reset) { shine = 0 }
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.85).delay(delay)) { shine = 1 }
  }

  /// Bề rộng một cột gói trong bảng so sánh (vừa "40/ngày" / "40/day" không bị cắt).
  private static let compareColumn: CGFloat = 76

  private func column(header: String, tier: PurchaseTier) -> some View {
    let on = selected == tier
    return Text(verbatim: header)
      .font(DS.TextStyle.sized(11.5, .heavy))
      .tracking(1.2)
      .textCase(.uppercase)
      .foregroundStyle(on ? AnyShapeStyle(Self.bronze) : AnyShapeStyle(DS.Color.mutedForeground.swiftUI))
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .padding(.horizontal, 6)
      .frame(width: Self.compareColumn)
      .frame(maxHeight: .infinity)
  }

  private func cell(_ value: String?, tier: PurchaseTier, index: Int) -> some View {
    let on = selected == tier
    return Group {
      switch value {
      case nil:
        Image(systemName: "minus")
          .font(DS.TextStyle.sized(12, .semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.4))
          .accessibilityLabel(Text(String(localized: "paywall.v2.notIncluded")))
      case "✓":
        Image(systemName: "checkmark")
          .font(DS.TextStyle.sized(13.5, .heavy))
          .foregroundStyle(on ? Self.bronze : DS.Color.mutedForeground.swiftUI.opacity(0.55))
          .accessibilityLabel(Text("paywall.v2.included"))
      case let text?:
        Text(verbatim: text)
          .font(DS.TextStyle.sized(12.5, on ? .bold : .semibold).monospacedDigit())
          .foregroundStyle(on ? DS.Color.foreground.swiftUI : DS.Color.secondaryForeground.swiftUI)
          .lineLimit(1)
          .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.35 : 0.8)
          .padding(.horizontal, typeSize.isAccessibilitySize ? 6 : 0)
      }
    }
    // Cột đang chọn là khối kem ở cả hai chế độ — chữ theo chế độ sáng (như thẻ gói).
    .environment(\.colorScheme, on ? .light : scheme)
    // Cột vừa chọn: dấu / số nảy lên lần lượt từng dòng; cột kia lùi nhỏ lại một chút.
    .scaleEffect(on ? 1 : 0.86)
    .animation(
      reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.48).delay(0.05 * Double(index)), value: selected)
    .frame(width: Self.compareColumn)
    .frame(maxHeight: .infinity)
  }

  private var freeNote: some View {
    Label {
      Text("paywall.v2.freeNote")
    } icon: {
      Image(systemName: "checkmark.seal.fill").foregroundStyle(Self.bronze)
    }
    .font(DS.TextStyle.sized(12.5))
    .foregroundStyle(DS.Color.secondaryForeground.swiftUI)
    .fixedSize(horizontal: false, vertical: true)
  }

  // MARK: - Nút mua

  private var buyBar: some View {
    let p = product(selected)
    let busy = p != nil && controller.purchasingID == p?.id
    let owned = controller.tier == selected
    return VStack(spacing: 7) {
      Button {
        if let p { Task { await controller.buy(p) } }
      } label: {
        HStack(spacing: 8) {
          if busy { ProgressView().tint(DS.Color.primaryForeground.swiftUI) }
          Text(verbatim: buyTitle(p, owned: owned))
            // Cỡ chữ rất lớn: xuống dòng rồi mới thu nhỏ, không cắt chữ trên nút mua.
            .multilineTextAlignment(.center)
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(0.7)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, 6)
        .font(DS.TextStyle.sized(17, .semibold))
        .foregroundStyle(p == nil || owned ? DS.Color.mutedForeground.swiftUI : DS.Color.primaryForeground.swiftUI)
        .frame(maxWidth: .infinity, minHeight: 54)
        // Nút tắt dùng màu đặc (không giảm opacity) để chữ phía sau không lộ qua.
        .background(p == nil || owned ? DS.Color.secondary.swiftUI : DS.Color.primary.swiftUI, in: Capsule())
      }
      .buttonStyle(.plain)
      .disabled(p == nil || owned || controller.purchasingID != nil || controller.restoring)
      .accessibilityIdentifier("paywall.buy.\(selected.rawValue)")
      Text(verbatim: buyDisclosure(p))
        .font(DS.TextStyle.sized(11.5, hypothetical ? .semibold : .regular))
        .foregroundStyle(hypothetical ? DS.Color.goldLight.swiftUI : DS.Color.mutedForeground.swiftUI)
        .multilineTextAlignment(.center)
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.top, 10)
    .padding(.bottom, 6)
    .phoneColumn(680)
    .background(DS.Color.background.swiftUI.ignoresSafeArea(edges: .bottom))
  }

  private func buyTitle(_ p: StoreProduct?, owned: Bool) -> String {
    if owned { return String(localized: "paywall.v2.current") }
    guard p != nil else {
      return hypothetical
        ? String(localized: "paywall.v2.closed") : String(localized: "paywall.v2.unavailable")
    }
    return String(localized: "paywall.v2.buy \(selected.localizedName)")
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
    Button(String(localized: "paywall.manage")) {
      if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
    }
    .multilineTextAlignment(.leading)
    .accessibilityIdentifier("paywall.manage")
    if let legalLang {
      NavigationLink {
        LegalView(lang: legalLang)
      } label: {
        Text("paywall.legal")
      }
      .accessibilityIdentifier("paywall.legal")
    }
  }

  private var footerView: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("paywall.v2.disclosure")
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Text("paywall.footer")
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      // Không đủ chỗ cho hai liên kết trên một hàng (tiếng Tây Ban Nha ở máy hẹp) thì xếp dọc, sát lề trái.
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 16) { footerLinks }
        VStack(alignment: .leading, spacing: 10) { footerLinks }
      }
      .font(DS.TextStyle.footnote)
    }
    .padding(.top, 6)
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

/// Thẻ thành viên ở đầu Cài đặt (thay hàng "Gói" chìm giữa danh sách): gói hiện tại, lượt AI
/// tuần này khi khoá có hiệu lực, chạm mở màn Gói. Controller giữ trong `@State` và dùng
/// chung với màn Gói nên gói vừa mua hiện ngay khi quay lại.
struct PlanSettingsRow: View {
  @State private var controller: PurchaseController
  @State private var access = PlanAccess.shared
  var legalLang: AppPreferences.Lang?

  init(controller: PurchaseController, legalLang: AppPreferences.Lang? = nil) {
    _controller = State(initialValue: controller)
    self.legalLang = legalLang
  }

  var body: some View {
    // Liên kết vô hình phía sau: trong `List`, NavigationLink thường thêm dấu ›  ngoài thẻ.
    MemberCard(tier: controller.tier, access: access)
      .background {
        NavigationLink {
          PaywallView(controller: controller, legalLang: legalLang)
        } label: {
          EmptyView()
        }
        .opacity(0)
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityIdentifier("settings.plan")
    .loadTask { await controller.load() }
  }
}

/// Mặt thẻ thành viên (tối, ánh vàng champagne) — dùng ở Cài đặt.
struct MemberCard: View {
  let tier: PurchaseTier
  let access: PlanAccess

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 7) {
        // Thẻ luôn tối nên luôn lấy bản logo trắng (`colorInvert` từng lật bản trắng thành đen ở chế độ tối).
        Image("BrandMark").resizable().scaledToFit().frame(width: 18, height: 18)
          .environment(\.colorScheme, .dark)
        Text(verbatim: "ASCND · \(tier.localizedName.uppercased())")
          .font(DS.TextStyle.sized(11, .heavy)).tracking(1.5)
      }
      .accessibilityElement(children: .combine)
      Group {
        if tier.isPaid {
          Text("paywall.v2.member.paid \(tier.localizedName)")
        } else {
          Text("paywall.v2.member.free")
        }
      }
      .font(DS.TextStyle.sized(20, .bold))
      .tracking(-0.4)
      .padding(.top, 12)
      Text("paywall.v2.member.sub")
        .font(DS.TextStyle.sized(12.5))
        .opacity(0.72)
        .padding(.top, 2)
      if access.enforced, !tier.isPaid {
        HStack(spacing: 18) {
          VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(access.usedThisWeek)/\(TierPlan.freeWeeklyAI)").font(DS.TextStyle.sized(15, .bold))
            Text("paywall.v2.member.uses").font(DS.TextStyle.sized(11)).opacity(0.85)
          }
          VStack(alignment: .leading, spacing: 0) {
            Text("paywall.v2.member.reset").font(DS.TextStyle.sized(15, .bold))
            Text(String(localized: "paywall.v2.member.resetSub")).font(DS.TextStyle.sized(11)).opacity(0.85)
          }
        }
        .padding(.top, 12)
      }
      HStack(spacing: 6) {
        Text(tier.isPaid ? "paywall.v2.member.manage" : "paywall.v2.member.cta")
        Image(systemName: "chevron.right").font(DS.TextStyle.sized(11, .bold))
      }
      .font(DS.TextStyle.sized(13, .bold))
      .foregroundStyle(Color(red: 0.17, green: 0.13, blue: 0.04))
      .padding(.horizontal, 14).padding(.vertical, 9)
      .background(
        LinearGradient(
          colors: [Color(red: 0.96, green: 0.87, blue: 0.65), Color(red: 0.85, green: 0.72, blue: 0.42)],
          startPoint: .leading, endPoint: .trailing),
        in: Capsule()
      )
      .padding(.top, 13)
    }
    .foregroundStyle(.white)
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      ZStack(alignment: .topTrailing) {
        LinearGradient(
          colors: [Color(red: 0.23, green: 0.19, blue: 0.34), Color(red: 0.11, green: 0.10, blue: 0.15)],
          startPoint: .topTrailing, endPoint: .bottomLeading)
        Circle()
          .fill(RadialGradient(
            colors: [Color(red: 0.85, green: 0.72, blue: 0.42).opacity(0.35), .clear], center: .center, startRadius: 0,
            endRadius: 85))
          .frame(width: 170, height: 170)
          .offset(x: 30, y: -40)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
  }
}

/// Biểu tượng của một dòng trong bảng so sánh gói: ký hiệu nét màu đồng chuyển sắc, không khung
/// (Kiệt 05/12: "vẽ lại icon… sang hơn", rồi "icon bỏ khung đi").
private struct FeatureTile: View {
  let icon: String

  var body: some View {
    Image(systemName: icon)
      .font(.system(size: 18, weight: .regular))
      .foregroundStyle(
        LinearGradient(
          colors: [Color(red: 0.74, green: 0.58, blue: 0.26), Color(red: 0.48, green: 0.35, blue: 0.10)],
          startPoint: .top, endPoint: .bottom)
      )
      .frame(width: 26, height: 26)
      .accessibilityHidden(true)
  }
}

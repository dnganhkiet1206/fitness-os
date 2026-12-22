import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Koa ở đầu tab Tiến bộ (22/12, đề xuất 5.3): Koa của người dùng, bậc đang đứng, còn bao nhiêu tới bậc sau.
/// Cùng câu chữ và thanh với thẻ Koa ở Hôm nay. Chạm: Hành trình của Koa.
struct ProgressKoaRow: View {
  let state: KoaGains.State
  let lang: AppPreferences.Lang
  let onTap: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let tier = KoaGains.tier(state.points)
    let layout = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
    Button(action: onTap) {
      layout {
        MascotFigureView(emotion: .proud, wearsOwn: true, size: 52, animated: false, build: tier.rank)
          .frame(width: 64, height: 64)
          .background(DS.Color.secondary.swiftUI.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: String(localized: "dp.gains \(KoaTierText.name(tier, lang: lang)) \(state.points)"))
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
          KoaTierBar(tier: tier)
          Text(verbatim: KoaTierText.toNext(tier, lang: lang))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if !typeSize.isAccessibilitySize {
          Image(systemName: "chevron.right")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
      }
      .padding(DS.Spacing.md)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .todayCard()
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier("progress.koa")
  }
}

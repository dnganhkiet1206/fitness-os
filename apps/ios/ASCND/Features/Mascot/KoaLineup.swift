import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Koa's body at the six ranks, one Koa at a time: the list picks which rank to look at. A rank not reached yet is a
/// silhouette, so the page shows what training is building without pretending it is already there.
///
/// Trang Hạng (22/12): một Koa trên bục, danh sách sáu hạng bên cạnh; chạm một hạng thì Koa đổi sang vóc dáng của
/// hạng ấy. Hạng đang ở mặc đồ của người dùng; hạng chưa tới là bóng. Trước đây vẽ sáu Koa cùng lúc (Kiệt: "chỉ nên
/// có 1 koa duy nhất").
struct KoaLineup: View {
  let ranks: [MascotRules.Rank]
  let current: Int
  let lang: AppPreferences.Lang

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var picked: Int?

  /// Bậc đang ở. Debug: `-koaRank 4` để xem trang ở bậc cao mà không cần đủ Gains.
  private var here: Int {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaRank"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
    #endif
    return current
  }

  var body: some View {
    let shown = min(max(0, picked ?? here), ranks.count - 1)
    let big = typeSize.isAccessibilitySize
    let layout = big
      ? AnyLayout(VStackLayout(spacing: DS.Spacing.md)) : AnyLayout(HStackLayout(alignment: .center, spacing: DS.Spacing.sm))
    DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        VStack(alignment: .leading, spacing: 4) {
          Text("mr.lineup").font(DS.TextStyle.headline)
          Text("mr.lineup.sub")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        layout {
          KoaLineupStage(rank: ranks[shown], build: shown, ahead: shown > here)
          VStack(spacing: 2) {
            ForEach(Array(ranks.enumerated()), id: \.offset) { i, rank in row(i, rank, shown: shown) }
          }
          .frame(maxWidth: .infinity)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .dsHaptic(.selection, trigger: picked)
  }

  private func row(_ i: Int, _ rank: MascotRules.Rank, shown: Int) -> some View {
    let tint = Color.rank(rank), on = i == shown
    return Button {
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { picked = i }
    } label: {
      HStack(spacing: 8) {
        Image(systemName: i < here ? "checkmark.circle.fill" : i == here ? "circle.inset.filled" : "circle")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(i <= here ? tint : DS.Color.mutedForeground.swiftUI.opacity(0.6))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: rank.name(lang))
            .font(DS.TextStyle.footnote.weight(on ? .bold : .semibold))
            .foregroundStyle(i > here && !on ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
          Text(String(localized: "koa.gains.at \(RankJourneyView.mark(i))"))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10)
      .frame(minHeight: 44)
      .background {
        if on { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.16)) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(on ? .isSelected : [])
  }
}

/// Bục của trang Hạng: một Koa ở vóc dáng của hạng đang xem.
private struct KoaLineupStage: View {
  let rank: MascotRules.Rank
  let build: Int
  let ahead: Bool

  var body: some View {
    let tint = Color.rank(rank)
    let koa = KoaSpotFigure(spot: .rank, size: 158, build: build)
    ZStack(alignment: .bottom) {
      Ellipse().fill(tint.opacity(ahead ? 0.16 : 0.4)).frame(width: 112, height: 14).blur(radius: 3).offset(y: 4)
      if ahead {
        // Bóng đặc giữ đúng đường viền vai, tay; để lộ rất nhẹ mặt cho khỏi thành mảng chết.
        // Cỡ lấy theo Koa: màu trần không có cỡ riêng nên phải nằm ở nền.
        koa.opacity(0.1).background { DS.Color.foreground.swiftUI.opacity(0.2).mask(koa) }
      } else {
        koa
      }
    }
    .padding(.vertical, DS.Spacing.sm)
    .frame(width: 164)
    .background {
      RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
        .fill(LinearGradient(colors: [tint.opacity(0.03), tint.opacity(0.2)], startPoint: .top, endPoint: .bottom))
    }
    .id(build)
    .transition(.opacity)
    .accessibilityHidden(true)
  }
}

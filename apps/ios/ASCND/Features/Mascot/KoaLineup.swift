import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Koa's body at each of the six ranks, drawn with the app's own Koa art. Ranks not reached yet are silhouettes, so
/// the page shows what training is building without pretending it is already there.
///
/// Trang Hạng (22/12): sáu vóc dáng của Koa, từ Newbie tới Mass Monster. Bậc đang ở mặc đồ của người dùng và đứng
/// dưới đèn; bậc đã qua hiện đủ màu; bậc chưa tới là bóng. Chỉ dùng hình Koa có sẵn, không vẽ lại.
struct KoaLineup: View {
  let ranks: [MascotRules.Rank]
  let current: Int
  let lang: AppPreferences.Lang

  @Environment(\.dynamicTypeSize) private var typeSize

  /// Bậc đang ở. Debug: `-koaRank 4` để xem trang ở bậc cao mà không cần đủ Gains.
  private var here: Int {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaRank"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
    #endif
    return current
  }

  private var count: Int { typeSize.isAccessibilitySize ? 2 : 3 }

  private var columns: [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs, alignment: .top), count: count)
  }

  @State private var gridWidth: CGFloat = 0

  /// Koa không rộng hơn cột của mình: máy 375 điểm thì cột hẹp hơn 112, tai đè lên viền ô bên cạnh.
  private var figureSize: CGFloat {
    guard gridWidth > 0 else { return 112 }
    return min(112, ((gridWidth - DS.Spacing.xs * CGFloat(count - 1)) / CGFloat(count)).rounded(.down))
  }

  var body: some View {
    DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        VStack(alignment: .leading, spacing: 4) {
          Text("mr.lineup").font(DS.TextStyle.headline)
          Text("mr.lineup.sub")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        LazyVGrid(columns: columns, spacing: DS.Spacing.md) {
          ForEach(Array(ranks.enumerated()), id: \.offset) { i, rank in
            KoaLineupTile(
              rank: rank, build: i, gains: RankJourneyView.mark(i), state: i == here ? .now : i < here ? .past : .ahead,
              lang: lang, size: figureSize)
          }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private struct KoaLineupTile: View {
  enum Standing { case past, now, ahead }
  let rank: MascotRules.Rank
  let build: Int
  let gains: Int
  let state: Standing
  let lang: AppPreferences.Lang

  let size: CGFloat

  var body: some View {
    let tint = Color.rank(rank)
    VStack(spacing: 2) {
      ZStack(alignment: .bottom) {
        // Vệt sáng dưới chân: chỉ bậc đang ở có đèn.
        Ellipse()
          .fill(state == .now ? tint.opacity(0.35) : DS.Color.foreground.swiftUI.opacity(0.08))
          .frame(width: size * 0.62, height: 9)
          .blur(radius: 2.5)
          .offset(y: 3)
        figure
      }
      .frame(maxWidth: .infinity)
      .padding(.top, DS.Spacing.sm)
      .padding(.bottom, DS.Spacing.sm)
      .background {
        if state == .now {
          RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(0.03), tint.opacity(0.2)], startPoint: .top, endPoint: .bottom))
            .overlay(
              RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous).strokeBorder(tint.opacity(0.55), lineWidth: 1))
        }
      }
      Text(verbatim: rank.name(lang))
        .font(DS.TextStyle.footnote.weight(state == .now ? .heavy : .semibold))
        .foregroundStyle(state == .ahead ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 4)
      Text(String(localized: "koa.gains.at \(gains)"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: "\(rank.name(lang)), \(String(localized: "koa.gains.at \(gains)"))"))
    .accessibilityAddTraits(state == .now ? .isSelected : [])
  }

  @ViewBuilder private var figure: some View {
    let koa = MascotFigureView(
      emotion: state == .now ? .proud : .idle, wearsOwn: state == .now, size: size, animated: false, build: build)
    if state == .ahead {
      // Bóng đặc giữ đúng đường viền vai, tay; để lộ rất nhẹ mặt cho khỏi thành mảng chết.
      // Cỡ lấy theo Koa: màu trần không có cỡ riêng nên phải nằm ở nền.
      koa.opacity(0.1).background { DS.Color.foreground.swiftUI.opacity(0.2).mask(koa) }
    } else {
      koa
    }
  }
}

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

  private var columns: [GridItem] {
    let n = typeSize.isAccessibilitySize ? 2 : 3
    return Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs, alignment: .top), count: n)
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
              lang: lang)
          }
        }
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

  private static let size: CGFloat = 112

  var body: some View {
    let tint = Color.rank(rank)
    VStack(spacing: 2) {
      ZStack(alignment: .bottom) {
        // Vệt sáng dưới chân: chỉ bậc đang ở có đèn.
        Ellipse()
          .fill(state == .now ? tint.opacity(0.35) : DS.Color.foreground.swiftUI.opacity(0.08))
          .frame(width: Self.size * 0.62, height: 9)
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
      emotion: state == .now ? .proud : .idle, wearsOwn: state == .now, size: Self.size, animated: false, build: build)
    if state == .ahead {
      // Bóng đặc giữ đúng đường viền vai, tay; để lộ rất nhẹ mặt cho khỏi thành mảng chết.
      // Cỡ lấy theo Koa: màu trần không có cỡ riêng nên phải nằm ở nền.
      koa.opacity(0.1).background { DS.Color.foreground.swiftUI.opacity(0.2).mask(koa) }
    } else {
      koa
    }
  }
}

/// Koa leaning on the top edge of the week card. The face follows the week; a week with nothing done yet looks calm,
/// never disappointed.
///
/// Koa chống tay lên mép thẻ "Tuần của Koa" (22/12): đủ tuần thì ăn mừng, đã có buổi thì vui, chưa có thì tò mò chờ.
struct KoaOnCard: View {
  let state: KoaWeek.State
  var size: CGFloat = 190

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var look: (KoaEmotion.Emotion, KoaGesture) {
    var done = state.done
    #if DEBUG
      // `-koaWeekDone 0|1|7`: xem ba nét mặt mà không cần đủ buổi.
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaWeekDone"), i + 1 < args.count, let n = Int(args[i + 1]) { done = n }
    #endif
    if state.target > 0, done >= state.target { return (.celebrate, .cheer) }
    return done > 0 ? (.happy, .taDa) : (.idle, .curious)
  }

  var body: some View {
    let (emotion, gesture) = look
    MascotFigureView(emotion: emotion, wearsOwn: true, gesture: gesture, size: size, animated: !reduceMotion)
      .frame(height: size * 0.82, alignment: .top)
      .frame(maxWidth: .infinity)
      // Cắt đúng mép thẻ (thẻ hơi trong, thân phía sau lộ thành vệt); phía trên chừa chỗ cho nhịp nảy.
      .mask { Rectangle().padding(.top, -40) }
      .accessibilityHidden(true)
  }
}

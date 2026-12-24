import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Koa at one place in the app, wearing the user's clothes. Face, pose and gesture come from `KoaSpot`, so every place
/// has its own Koa.
///
/// Koa của một nơi trong app (22/12), mặc đồ của người dùng. Dáng và nét mặt lấy từ `KoaSpot`.
struct KoaSpotFigure: View {
  let spot: KoaSpot
  var size: CGFloat = 160
  var animated = false
  /// Hạng vóc dáng; `nil` = người đang dùng.
  var build: Int?
  var interactive = false
  var stage = false
  var greet = false
  @Environment(AppServices.self) private var services: AppServices?

  /// Bề ngang đòn tạ so với Koa.
  private static let barSpan: CGFloat = 1.44

  var body: some View {
    let look = spot.look, rack = look.gesture == .rack
    KoaFigureView(
      expression: look.expression, pose: look.pose, gesture: look.gesture, gestureFace: false,
      worn: KoaEmotion.worn(services?.koaEquipped ?? [], emotion: .idle), size: size, animated: animated,
      build: build ?? services?.koaBuild ?? 0, interactive: interactive && !rack, stage: stage, greet: greet && !rack)
      .background(alignment: .bottom) {
        if rack {
          // Đòn tạ nằm đúng hai bàn tay. Chạm / chào làm tay rời đòn, nên dáng này không nhận chạm.
          let tall = size * KoaMath.aspect
          KoaBarbell(plate: size * 0.5, sag: size * 0.02)
            .frame(width: size * Self.barSpan, height: size * 0.5)
            .offset(y: size * 0.25 - tall * (300 - KoaBarbell.hand.y) / 300)
        }
      }
      // giữ chỗ cho hai đầu đòn tạ
      .padding(.horizontal, rack ? size * (Self.barSpan - 1) / 2 : 0)
      .accessibilityHidden(true)
  }
}

extension KoaSpot {
  /// Bên đứng hôm nay. Debug: `-koaLayout left|right`.
  @MainActor var layoutToday: Layout {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaLayout"), i + 1 < args.count, let l = Layout(rawValue: args[i + 1]) { return l }
    #endif
    return layout(on: LocalDate(SystemWallClock().nowMillis(), in: .current))
  }

  /// The week page: the face follows the week. A week with nothing done yet looks curious, never disappointed.
  ///
  /// Trang "Tuần của Koa": đủ tuần thì ăn mừng, đã có buổi thì khoe, chưa có thì tò mò chờ.
  @MainActor static func week(_ state: KoaWeek.State) -> KoaSpot {
    var done = state.done
    #if DEBUG
      // `-koaWeekDone 0|1|7`: xem ba nét mặt mà không cần đủ buổi.
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaWeekDone"), i + 1 < args.count, let n = Int(args[i + 1]) { done = n }
    #endif
    return state.target > 0 && done >= state.target ? .weekDone : done > 0 ? .weekSome : .weekFresh
  }
}

/// A page with nothing logged yet: Koa's scene, what goes here, and one button to start. Only for the user's own first
/// use; load errors, empty searches and the community keep the plain `DSEmptyState`.
///
/// Màn trống lần đầu: cảnh của Koa ở trên, bên dưới nói màn này để làm gì và một nút bắt đầu, tất cả trong một thẻ.
/// Màn lỗi, tìm không thấy và Cộng đồng vẫn dùng `DSEmptyState`.
struct KoaEmptyCard: View {
  let spot: KoaSpot
  let title: String
  var message: String?
  var actionTitle: String?
  var action: (() -> Void)?

  var body: some View {
    VStack(spacing: 0) {
      KoaSpotScene(spot: spot)
      VStack(alignment: .leading, spacing: 6) {
        Text(verbatim: title)
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        if let message {
          Text(verbatim: message)
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let actionTitle, let action {
          DSButton(actionTitle, style: .primary, action: action).padding(.top, DS.Spacing.sm)
        }
      }
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(DS.Spacing.card)
    }
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    .dsCard()
    .phoneColumn()
  }
}

/// The top of a recap page: the big number and what Koa says about it, with one Koa standing beside them.
///
/// Đầu trang tổng kết (22/12): con số lớn, câu Koa nói về nó, và một Koa đứng bên cạnh. Trước đây trang có hai Koa:
/// một ở giữa trên cùng, một ở cuối trang để nói câu ấy. Chữ rất lớn thì Koa lên trên.
struct KoaHero<Words: View>: View {
  let spot: KoaSpot
  var trailing = true
  var size: CGFloat = 128
  var build: Int?
  @ViewBuilder let words: Words
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let big = typeSize.isAccessibilitySize
    let layout = big
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Spacing.sm))
      : AnyLayout(HStackLayout(alignment: .center, spacing: DS.Spacing.sm))
    layout {
      if big || !trailing { koa }
      VStack(alignment: .leading, spacing: 6) { words }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
      if !big, trailing { koa }
    }
  }

  private var koa: some View { KoaSpotFigure(spot: spot, size: size, build: build) }
}

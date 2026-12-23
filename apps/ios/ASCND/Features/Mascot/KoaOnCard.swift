import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Koa leaning on the top edge of the card right below it. The caller stacks it on a card with zero spacing.
///
/// Koa tì tay lên mép thẻ ngay bên dưới (22/12). Chỗ gọi xếp Koa và thẻ sát nhau (khoảng cách 0).
struct KoaOnCard: View {
  let emotion: KoaEmotion.Emotion
  let gesture: KoaGesture?
  var size: CGFloat = 190
  var build: Int?
  /// Koa đứng yên (trang có ảnh chuẩn, hay trang đọc số liệu lâu).
  var still = false

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    MascotFigureView(emotion: emotion, wearsOwn: true, gesture: gesture, size: size, animated: !still && !reduceMotion, build: build)
      .frame(height: size * 0.82, alignment: .top)
      .frame(maxWidth: .infinity)
      // Cắt đúng mép thẻ (thẻ hơi trong, thân phía sau lộ thành vệt); phía trên chừa chỗ cho nhịp nảy.
      .mask { Rectangle().padding(.top, -40) }
      .accessibilityHidden(true)
  }
}

extension KoaOnCard {
  /// The week page: the face follows the week. A week with nothing done yet looks curious, never disappointed.
  ///
  /// Trang "Tuần của Koa": đủ tuần thì ăn mừng, đã có buổi thì vui, chưa có thì tò mò chờ.
  init(week state: KoaWeek.State) {
    var done = state.done
    #if DEBUG
      // `-koaWeekDone 0|1|7`: xem ba nét mặt mà không cần đủ buổi.
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaWeekDone"), i + 1 < args.count, let n = Int(args[i + 1]) { done = n }
    #endif
    if state.target > 0, done >= state.target {
      self.init(emotion: .celebrate, gesture: .cheer)
    } else if done > 0 {
      self.init(emotion: .happy, gesture: .taDa)
    } else {
      self.init(emotion: .idle, gesture: .curious)
    }
  }
}

/// A page with nothing logged yet: Koa leans on a card that says what goes here and how to start. Only for the user's
/// own first use; load errors, empty searches and the community keep the plain `DSEmptyState`.
///
/// Màn trống lần đầu (22/12): Koa tì tay lên thẻ nói màn này để làm gì và bắt đầu ở đâu, thay biểu tượng xám.
/// Màn lỗi, tìm không thấy và Cộng đồng vẫn dùng `DSEmptyState`.
struct KoaEmptyCard: View {
  enum Mood { case inviting, curious, sleepy }

  let symbol: String
  var mood: Mood = .inviting
  let title: String
  var message: String?
  var actionTitle: String?
  var action: (() -> Void)?

  private var koa: KoaOnCard {
    switch mood {
    case .inviting: KoaOnCard(emotion: .happy, gesture: .taDa)
    case .curious: KoaOnCard(emotion: .idle, gesture: .curious)
    case .sleepy: KoaOnCard(emotion: .drowsy, gesture: nil)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      koa
      DSCard {
        VStack(spacing: DS.Spacing.sm) {
          VStack(spacing: DS.Spacing.sm) {
            Image(systemName: symbol)
              .font(.title3.weight(.semibold))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .accessibilityHidden(true)
            Text(verbatim: title)
              .font(DS.TextStyle.headline)
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
            if let message {
              Text(verbatim: message)
                .font(DS.TextStyle.body)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          .multilineTextAlignment(.center)
          .accessibilityElement(children: .combine)
          if let actionTitle, let action {
            DSButton(actionTitle, style: .primary, action: action).padding(.top, DS.Spacing.sm)
          }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Spacing.sm)
      }
    }
    .phoneColumn()
  }
}

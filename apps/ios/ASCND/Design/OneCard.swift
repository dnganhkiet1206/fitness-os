import ASCNDDesignSystem
import SwiftUI

/// One card at a time. A page opened from a tab rises as a sheet; the same page opened from inside a sheet slides in
/// within that sheet, with a back arrow, instead of stacking a second one on top.
///
/// Một thẻ duy nhất (Kiệt 01/01/2027: "thay vì nhiều màn pop up, chỉ 1 thẻ thôi, trang di chuyển qua lại trong sheet luôn"):
/// - màn mở được thành tấm thì bọc bằng `PageStack` thay cho `NavigationStack`, nút đóng bằng `cardClose`;
/// - nơi mở dùng `.card(…)` thay cho `.sheet(…)`.
///
/// Vẫn mở riêng: máy ảnh, tấm ngắn hỏi một câu (`mediumSheet`), màn đang tập.
struct PageStack<Content: View>: View {
  @Environment(\.opensAsPage) private var asPage
  @ViewBuilder let content: Content

  var body: some View {
    if asPage {
      content
        .environment(\.opensAsPage, false)
        .environment(\.isCardPage, true)
    } else {
      // Đặt ở ngoài ngăn xếp: trang con chỉ thừa hưởng môi trường từ đây.
      NavigationStack { content }
        .environment(\.isCardPage, false)
        .environment(\.inCard, true)
    }
  }
}

extension EnvironmentValues {
  /// Đang ở trong một tấm có ngăn xếp trang: mở thêm màn thì trượt sang, không chồng tấm.
  @Entry var inCard = false
  /// Màn sắp dựng là một trang của tấm đang mở (`PageStack` đọc rồi xoá).
  @Entry var opensAsPage = false
  /// Nội dung `PageStack` đang là trang con, đã có mũi tên về.
  @Entry var isCardPage = false
  @Entry var cardDepth = 0
  /// Tấm cao vừa nội dung: có trang con thì cao hết cỡ.
  @Entry var cardGrowth: CardGrowth?
}

@Observable final class CardGrowth {
  var depth = 0
}

extension View {
  /// Opens `content` as a sheet, or as the next page when this view already is in one.
  ///
  /// Đặt BÊN TRONG `PageStack` / `NavigationStack` của màn mở nó. `onDismiss` chạy khi trang đã trượt đi hẳn.
  func card<Content: View>(
    isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content
  ) -> some View {
    modifier(CardPresenter(open: isPresented, onDismiss: onDismiss, page: content))
  }

  func card<Item: Identifiable, Content: View>(
    item: Binding<Item?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> Content
  ) -> some View {
    modifier(CardItemPresenter(item: item, onDismiss: onDismiss, page: content))
  }

  /// The button that leaves a card. As a page the system back arrow does that; only while something typed would be lost
  /// does our own arrow take its place, so leaving always asks first.
  ///
  /// Nút Đóng / Huỷ / Xong. Là trang con thì mũi tên của hệ thống thay nó; còn thứ chưa lưu thì mũi tên của ta hỏi trước.
  /// `arrow`: đang ở bước sau của chính màn ấy, nút là mũi tên về bước trước.
  func cardClose(
    _ title: String?, placement: ToolbarItemPlacement = .cancellationAction, dirty: Bool = false, disabled: Bool = false,
    arrow: Bool = false, id: String = "card.close", action: @escaping () -> Void
  ) -> some View {
    modifier(CardClose(title: title, placement: placement, dirty: dirty, disabled: disabled, arrow: arrow, id: id, action: action))
  }

  /// A screen that draws its own top, with its own close button: as a page it hides the bar and keeps the edge swipe.
  ///
  /// Màn tự vẽ phần đầu (ghi giấc ngủ).
  func cardWithoutBar() -> some View { modifier(CardWithoutBar()) }
}

private struct CardPresenter<Page: View>: ViewModifier {
  @Binding var open: Bool
  let onDismiss: (() -> Void)?
  @ViewBuilder let page: () -> Page
  @Environment(\.inCard) private var inCard
  @Environment(\.cardDepth) private var depth
  @Environment(\.cardGrowth) private var growth

  func body(content: Content) -> some View {
    if inCard {
      content
        .navigationDestination(isPresented: $open) {
          page()
            .environment(\.opensAsPage, true)
            .environment(\.inCard, true)
            .environment(\.cardDepth, depth + 1)
            // Trang đẩy thêm một trang nữa cũng "biến mất"; chỉ tính khi đã đóng thật.
            .onDisappear { if !open { onDismiss?() } }
        }
        .onChange(of: open, initial: true) { _, now in
          guard let growth else { return }
          if now { growth.depth = depth + 1 } else if growth.depth > depth { growth.depth = depth }
        }
    } else {
      content.sheet(isPresented: $open, onDismiss: onDismiss) {
        page().environment(\.opensAsPage, false)
      }
    }
  }
}

private struct CardItemPresenter<Item: Identifiable, Page: View>: ViewModifier {
  @Binding var item: Item?
  let onDismiss: (() -> Void)?
  @ViewBuilder let page: (Item) -> Page
  @Environment(\.inCard) private var inCard
  @State private var last = LastItem<Item>()

  func body(content: Content) -> some View {
    if inCard {
      // Không dùng `.navigationDestination(item:)` (xem `PushItem`).
      content.modifier(
        CardPresenter(open: Binding(get: { item != nil }, set: { if !$0 { item = nil } }), onDismiss: onDismiss) {
          if let shown = item ?? last.value {
            page(shown).onAppear { last.value = shown }
          }
        })
    } else {
      content.sheet(item: $item, onDismiss: onDismiss) { page($0).environment(\.opensAsPage, false) }
    }
  }
}

/// Giữ mục cuối để trang không trống trong lúc trượt về. Ghi vào không làm vẽ lại.
private final class LastItem<Item> { var value: Item? }

private struct CardClose: ViewModifier {
  /// `nil`: không có lối ra (đã lưu, màn tự đóng).
  let title: String?
  let placement: ToolbarItemPlacement
  let dirty: Bool
  let disabled: Bool
  let arrow: Bool
  let id: String
  let action: () -> Void
  @Environment(\.isCardPage) private var isPage

  private var ownArrow: Bool { arrow || isPage && (dirty || disabled) }

  func body(content: Content) -> some View {
    content
      .navigationBarBackButtonHidden(ownArrow || title == nil)
      .toolbar {
        if let title, !isPage, !arrow {
          ToolbarItem(placement: placement) {
            Button(title, action: action)
              .disabled(disabled)
              .accessibilityIdentifier(id)
          }
        } else if let title, ownArrow {
          ToolbarItem(placement: .topBarLeading) {
            Button(action: action) { Image(systemName: "chevron.backward").barIcon() }
              .disabled(disabled)
              .accessibilityLabel(Text(verbatim: title))
              .accessibilityIdentifier(id)
          }
        }
      }
  }
}

private struct CardWithoutBar: ViewModifier {
  @Environment(\.opensAsPage) private var asPage

  func body(content: Content) -> some View {
    if asPage {
      content.environment(\.opensAsPage, false).toolbar(.hidden, for: .navigationBar).keepsSwipeBack()
    } else {
      content
    }
  }
}

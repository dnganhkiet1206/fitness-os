import ASCNDDesignSystem
import SwiftUI

/// Sheet nửa màn, cao vừa đúng nội dung, chịu được chữ cỡ trợ năng.
///
/// Cao vừa nội dung (Kiệt 04/12: "các sheet thừa một khoảng"): trước đây detent `.medium` cố định
/// (~nửa màn) cao hơn nội dung ngắn (xác nhận mua, Tạm nghỉ, khẩu phần…) nên nội dung bị đặt giữa,
/// thừa một khoảng trống trên và dưới. Nay đo chiều cao nội dung và mở sheet đúng chiều cao đó
/// (`.height`), không quá `.large`.
///
/// Cỡ trợ năng (#795 đợt 2b, 03/11): `.medium` từng cắt nút "Bắt đầu nghỉ" dưới mép màn — cỡ trợ
/// năng thì mở `.large`; nội dung vẫn cao hơn màn thì cuộn được.
struct MediumSheet: ViewModifier {
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Chiều cao nội dung đã đo; 0 = chưa đo (lần dựng đầu).
  @State private var contentHeight: CGFloat = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    ScrollView {
      content
        .environment(\.inCard, false)
        // Làm tròn lên cả điểm (12/12, mượt như app Claude): chữ xuống dòng, ô nhập có con
        // trỏ… làm chiều cao đo lệch vài phần điểm mỗi lần dựng — trước đây mỗi lần như thế
        // lại đặt detent mới, sheet rung nhẹ khi gõ. Lần đo đầu đặt ngay (sheet đang mở lên
        // bằng chuyển động của hệ thống); các lần sau (mở rộng mục, thêm dòng) cao dần bằng
        // lò xo `modal` thay vì bật một cái.
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
          guard height != contentHeight else { return }
          let first = contentHeight == 0
          withAnimation(first ? nil : DSMotion.animation(DSMotion.modal, reduceMotion: reduceMotion)) {
            contentHeight = height
          }
        }
    }
    .scrollBounceBehavior(.basedOnSize)
    .oneSheetHeight(current)
    // iPad, iPhone Duo mở: tấm phủ đứng giữa màn và bỏ qua detent, nên phải nói riêng là cao vừa nội dung (22/12).
    .shortSheet()
    // Nền đặc cho MỌI tấm ngắn (Kiệt 16/10: thẻ trên bảng kính khó nhìn). Trước 22/12 mỗi nơi
    // tự đặt nên Tạm nghỉ và Khẩu phần còn là kính, tranh Koa phía sau lộ qua chữ.
    .presentationBackground(SheetSurface.short)
  }

  /// Detent theo chiều cao đã đo.
  private var current: PresentationDetent {
    if typeSize.isAccessibilitySize { return .large }
    guard contentHeight > 0 else { return .medium }
    return .height(contentHeight)
  }
}

/// The surface of a short sheet. In the dark theme the page behind is dimmed to almost the same black, so a sheet in the
/// page colour loses its edge; one step lighter keeps it readable as a panel on top.
///
/// Màu nền của tấm ngắn. Nền tối: trang phía sau bị che tối gần như trùng màu trang nên mép tấm biến mất; lấy sáng hơn
/// một bậc, cùng màu với các tấm ở màn chào.
enum SheetSurface {
  static let short = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(AuthHero.sheet)
      : UIColor(DS.Color.background.swiftUI).resolvedColor(with: traits)
  })

  /// Fill of a quiet element lying on a short sheet: a disabled button, a stepper, a small box of numbers. The usual
  /// `muted` is almost the same as `short` and would vanish there. Captions on it use `secondaryForeground` (about 5:1).
  ///
  /// Nền của phần tử phụ nằm trên tấm ngắn (nút chưa bấm được, nút − +, ô số). `muted` gần trùng `short` nên chìm mất;
  /// chữ nhỏ trên nền này dùng `secondaryForeground` để đủ tương phản (khoảng 5:1).
  static let inset = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(white: 1, alpha: 0.09)
      : UIColor(DS.Color.accent.swiftUI).resolvedColor(with: traits)
  })
}

extension View {
  /// Sheet cao vừa nội dung; chữ cỡ trợ năng thì cả màn và cuộn được (xem `MediumSheet`).
  func mediumSheet() -> some View { modifier(MediumSheet()) }

  /// A sheet that is a page: a list, a form or a long text. It opens at the given heights and lies on the page colour,
  /// never on the system's glass, so every sheet of the app is made of the same material.
  ///
  /// Tấm là một trang (danh sách, biểu mẫu, bài đọc): nền đặc màu trang. Tấm ngắn (hỏi, chọn, xác nhận) thì dùng
  /// `mediumSheet()`. Cả app chỉ có hai kiểu này (23/12: "các sheet đã cùng chất liệu chưa").
  /// Thanh nắm trên đầu chỉ có ở tấm kéo được nhiều cỡ (bảng Koa, tấm chi tiết); tấm một cỡ thì có nút Đóng / Huỷ.
  func pageSheet(_ heights: Set<PresentationDetent> = [.large]) -> some View {
    modifier(PageSheet(heights: heights))
  }

  /// A page sheet that is only as tall as what it holds, up to the full page: for reading and choosing. Forms that open
  /// the keyboard keep `pageSheet`, so the sheet does not grow and shrink while typing.
  ///
  /// Tấm trang cao vừa nội dung, dài quá thì cả trang rồi cuộn. Dùng cho tấm để đọc, để chọn (23/12: tấm RPE, tấm giải
  /// thích kế hoạch mở hết màn mà trống nửa dưới). Tấm có ô gõ thì giữ `pageSheet`, kẻo bàn phím lên xuống làm tấm giật.
  func fittedPageSheet() -> some View { modifier(FittedPageSheet()) }

  /// A page sheet around one control that does not scroll (the weight dial): a known height, taller with larger text.
  ///
  /// Tấm trang quanh một bộ nhập không cuộn (cái cân): cao đã biết trước, chữ to thì cao thêm. Mở hết màn thì cái cân
  /// trôi giữa hai khoảng trống (23/12).
  func pageSheet(height: CGFloat) -> some View { modifier(KnownHeightSheet(height: height)) }

  /// A sheet with exactly one height, which it keeps when the screen folds, turns or its window is resized.
  ///
  /// Tấm phủ chỉ có MỘT cỡ, và giữ đúng cỡ ấy khi gập máy, xoay hay kéo cửa sổ (xem `OneSheetHeight`).
  func oneSheetHeight(_ height: PresentationDetent) -> some View { modifier(OneSheetHeight(height: height)) }
}

/// On a wide screen SwiftUI swaps a sheet's heights for `.large`, and puts the real ones back only when they change. So
/// a sheet opened on the inner screen of an iPhone Duo and still open when it folds would jump to full height. Changing
/// the set for one pass whenever the sheet's width changes makes SwiftUI apply it again.
///
/// Trên màn rộng (iPad, iPhone Duo mở) SwiftUI thay cỡ của tấm bằng `.large` và chỉ đặt lại khi cỡ ta khai báo THAY ĐỔI.
/// Mở tấm ở màn trong rồi gập máy: nội dung vẫn vậy, cỡ khai báo vẫn vậy, nên tấm bật cao hết màn (22/12). Mỗi lần bề
/// ngang của tấm đổi, thêm một cỡ tạm trong đúng một nhịp để SwiftUI đặt lại.
private struct OneSheetHeight: ViewModifier {
  let height: PresentationDetent
  @State private var width: CGFloat = 0
  @State private var again = false

  func body(content: Content) -> some View {
    content
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { new in
        let old = width
        width = new
        guard old > 0, old != new else { return }
        again = true
        Task { again = false }
      }
      .presentationDetents(
        again ? [height, .fraction(0.99)] : [height],
        // Chỉ một cỡ nên cỡ đang chọn luôn là nó; hệ thống có ghi `.large` vào cũng bỏ qua.
        selection: Binding(get: { height }, set: { _ in }))
  }
}

private struct PageSheet: ViewModifier {
  let heights: Set<PresentationDetent>
  @Environment(\.opensAsPage) private var asPage

  func body(content: Content) -> some View {
    if asPage {
      content
    } else {
      content
        .presentationDetents(heights)
        .fullSheet()
        .presentationBackground(DS.Color.background.swiftUI)
    }
  }
}

private struct KnownHeightSheet: ViewModifier {
  @Environment(\.opensAsPage) private var asPage
  @State private var growth = CardGrowth()
  @ScaledMetric private var height: CGFloat
  @Environment(\.dynamicTypeSize) private var typeSize

  init(height: CGFloat) { _height = ScaledMetric(wrappedValue: height, relativeTo: .body) }

  func body(content: Content) -> some View {
    if asPage {
      content
    } else {
      content
        .environment(\.cardGrowth, growth)
        .oneSheetHeight(typeSize.isAccessibilitySize || growth.depth > 0 ? .large : .height(height.rounded()))
        .fullSheet()
        .presentationBackground(DS.Color.background.swiftUI)
    }
  }
}

private struct FittedPageSheet: ViewModifier {
  /// Là một trang của tấm đang mở (`OneCard`) thì tấm ấy giữ cỡ, trang không tự đặt.
  @Environment(\.opensAsPage) private var asPage
  /// Có trang con: tấm cao hết cỡ, và không đo theo trang con ấy.
  @State private var growth = CardGrowth()
  @State private var need: CGFloat = 0
  /// Vùng gạch Home: đã nằm trong lề dưới của trang cuộn, mà hệ thống còn cộng thêm một lần vào cỡ của tấm.
  @State private var strip: CGFloat = 0
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @ViewBuilder func body(content: Content) -> some View {
    if asPage { content } else { fitted(content) }
  }

  private func fitted(_ content: Content) -> some View {
    content
      .environment(\.cardGrowth, growth)
      .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { strip = $0 }
      // Cao của nội dung cộng thanh tiêu đề và thanh nút.
      .onScrollGeometryChange(for: CGFloat.self) { g in
        (g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom).rounded(.up)
      } action: { _, new in
        guard growth.depth == 0, abs(new - need) >= 1 else { return }
        withAnimation(need == 0 ? nil : DSMotion.animation(DSMotion.modal, reduceMotion: reduceMotion)) { need = new }
      }
      .oneSheetHeight(need > 0 && growth.depth == 0 && !typeSize.isAccessibilitySize ? .height(need - strip) : .large)
      .fullSheet()
      .presentationBackground(DS.Color.background.swiftUI)
  }
}

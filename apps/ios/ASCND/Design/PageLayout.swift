import ASCNDDesignSystem
import SwiftUI

/// How much room a page has, in three steps. Always measured from the page itself, never from the device or its
/// orientation: the same page can be a phone, an iPad window of any size, a sheet, or either screen of an iPhone Duo,
/// and it can change while it is on screen (rotating, resizing a window, folding).
///
/// Trang rộng bao nhiêu (Kiệt 22/12: "làm luôn cho ipad và iphone duo"). Đo từ chính trang, không hỏi máy gì hay
/// xoay hướng nào; gập máy, xoay iPad hay kéo cửa sổ là đổi ngay lúc đang xem.
enum PageWidth: Equatable {
  /// Dưới 600 điểm: mọi iPhone, màn ngoài iPhone Duo (466), cửa sổ iPad hẹp, tấm phủ. Đúng bố cục iPhone, không đổi.
  case compact
  /// 600–899: iPad dựng (744–834), iPhone Duo mở, dựng (669). Một cột, thẻ xếp lưới.
  case regular
  /// Từ 900: iPad nằm ngang, iPad 13 inch, iPhone Duo mở, nằm ngang (951). Hai cột.
  case wide

  init(_ width: CGFloat) {
    self = width >= 900 ? .wide : width >= 600 ? .regular : .compact
  }

  /// Bề rộng tối đa của nội dung ở trang chính: rộng hơn nữa thì mắt phải quét quá xa, nút dài vô nghĩa.
  fileprivate var limit: CGFloat {
    switch self {
    case .compact: .infinity
    case .regular: 780
    case .wide: 1180
    }
  }
}

extension EnvironmentValues {
  /// Bề rộng của trang đang chứa view này (`mainPage()` đặt). Ngoài trang chính: `compact`.
  @Entry var pageWidth: PageWidth = .compact
}

extension View {
  /// Root page of a tab: publishes how wide it is to its blocks and keeps the content centred on a wide screen.
  ///
  /// Trang gốc của một tab: báo bề rộng cho các khối bên trong (`pageWidth`, `PageColumns`) và giữ nội dung ở giữa.
  /// Gắn lên `ScrollView`.
  func mainPage() -> some View { modifier(MainPage()) }

  /// Any other page: one column of reading width in the middle. On an iPhone it changes nothing.
  ///
  /// Mọi trang còn lại: một cột vừa tầm đọc ở giữa. `ascndPage()` gọi sẵn; iPhone không đổi gì.
  func readableColumn(_ on: Bool = true) -> some View { modifier(ReadableColumn(on: on)) }

  /// A part of such a page that stays put above the scrolling content (a search field): same column as the content.
  ///
  /// Phần đứng yên phía trên nội dung cuộn (ô tìm kiếm) của những trang ấy: cùng cột với nội dung bên dưới.
  func inColumn() -> some View { modifier(InColumn()) }

  /// Screens that fill the window instead of scrolling as a page (sign-in, onboarding, resting between sets): their text
  /// and buttons stay about a phone wide, in the middle. On an iPhone it changes nothing.
  ///
  /// Màn phủ kín, không phải trang cuộn (đăng nhập, onboarding, màn nghỉ): chữ và nút giữ bề ngang cỡ một chiếc điện
  /// thoại, ở giữa. Nút dài hết 951 điểm thì chữ đứng một nơi, mép nút một nẻo.
  func phoneColumn(_ width: CGFloat = 520, alignment: Alignment = .center) -> some View {
    frame(maxWidth: width, alignment: alignment).frame(maxWidth: .infinity)
  }
}

extension View {
  /// Size of a full sheet on a wide screen: phone proportions and as tall as the screen allows. The system default is a
  /// small box in the middle that cuts screens drawn for a phone. On an iPhone nothing changes.
  ///
  /// Cỡ tấm phủ đủ màn trên iPad, iPhone Duo mở: dáng một chiếc điện thoại, cao hết mức màn cho phép. Mặc định của hệ
  /// thống là hộp nhỏ giữa màn, cắt mất nửa màn ghi cân, ghi ngủ. `ascndPage()` gọi sẵn; tấm nào không dùng nền chung
  /// thì tự gọi. Trên iPhone không đổi gì.
  func fullSheet() -> some View { ownRefreshOnly().presentationSizing(FullSheetSizing()) }

  /// Size of a short sheet on a wide screen: as tall as its content.
  ///
  /// Cỡ tấm phủ ngắn trên màn rộng: cao đúng nội dung (`mediumSheet()` gọi sẵn).
  func shortSheet(width: CGFloat = SheetSize.short) -> some View {
    ownRefreshOnly().presentationSizing(ShortSheetSizing(width: width))
  }

  /// Size of a sheet that fills whatever height it is given (a wheel, a ruler): half a phone screen.
  ///
  /// Cỡ tấm phủ tự giãn theo khung (bánh xe ngày, thước): cỡ nửa màn điện thoại, vì đo nội dung thì không ra số nào.
  func halfSheet(height: CGFloat = SheetSize.half.height) -> some View {
    ownRefreshOnly().presentationSizing(HalfSheetSizing(height: height))
  }

  /// A sheet does not take over the pull-to-refresh of the page it was opened from. Without this, pulling down inside a
  /// sheet opened from Today reloads Today behind it instead of closing the sheet. A sheet that has its own
  /// `refreshable` keeps it.
  ///
  /// Tấm phủ không thừa hưởng "kéo để tải lại" của trang phía sau, nên kéo xuống là đóng tấm (Kiệt 23/12: bảng nhiệm vụ
  /// của Koa kéo xuống chỉ thấy vòng xoay).
  @ViewBuilder func ownRefreshOnly() -> some View {
    if let refresh = SheetRefresh.key { environment(refresh, nil) } else { self }
  }

  /// Room under a row of buttons pinned to the bottom edge. The strip of the home indicator already is that room; a
  /// sheet in the middle of an iPad, or an iPhone with a home button, has no strip, so the buttons keep 16 points.
  ///
  /// Chỗ thở dưới hàng nút ghim ở đáy: có vạch home thì vạch ấy đã là chỗ thở; tấm phủ đứng giữa iPad (hay iPhone có
  /// nút Home) không có vạch, nút sẽ sát mép nên chừa 16 điểm.
  func barBottomRoom() -> some View { modifier(BarBottomRoom()) }
}

/// SwiftUI publishes `refresh` as read-only, but the value behind it can be written; `SheetRefreshTests` fails the day a
/// new iOS changes that.
enum SheetRefresh {
  static var key: WritableKeyPath<EnvironmentValues, RefreshAction?>? {
    \EnvironmentValues.refresh as? WritableKeyPath<EnvironmentValues, RefreshAction?>
  }
}

private struct BarBottomRoom: ViewModifier {
  @State private var strip: CGFloat = 0

  func body(content: Content) -> some View {
    content
      .padding(.bottom, strip > 0 ? DS.Spacing.sm : DS.Spacing.md)
      .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { strip = $0 }
  }
}

/// Số đo tấm phủ trên màn rộng.
enum SheetSize {
  static let full = CGSize(width: 580, height: 900)
  static let half = CGSize(width: short, height: 460)
  static let short: CGFloat = 480
}

private struct FullSheetSizing: PresentationSizing {
  func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
    ProposedViewSize(SheetSize.full)
  }
}

private struct HalfSheetSizing: PresentationSizing {
  let height: CGFloat

  func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
    ProposedViewSize(width: SheetSize.half.width, height: height)
  }
}

private struct ShortSheetSizing: PresentationSizing {
  let width: CGFloat

  func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
    ProposedViewSize(width: width, height: root.sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
  }
}

private struct MainPage: ViewModifier {
  @State private var width: CGFloat = 0

  func body(content: Content) -> some View {
    let page = PageWidth(width)
    let margin = page == .compact ? 0 : max(0, ((width - page.limit) / 2).rounded(.down))
    content
      .environment(\.pageWidth, page)
      // `nil` = giữ lề mặc định của hệ thống (0 là xoá lề, khác nhau ở `List`).
      .contentMargins(.horizontal, margin > 0 ? margin : nil, for: .scrollContent)
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
  }
}

private struct InColumn: ViewModifier {
  @ScaledMetric(relativeTo: .body) private var column: CGFloat = 680

  func body(content: Content) -> some View {
    content.frame(maxWidth: column, alignment: .leading).frame(maxWidth: .infinity)
  }
}

private struct ReadableColumn: ViewModifier {
  let on: Bool
  /// Chữ lớn thì cột nới theo, như `readableContentGuide` của hệ thống.
  @ScaledMetric(relativeTo: .body) private var column: CGFloat = 680
  /// Bề rộng của trang; trang hẹp để nguyên 0 nên iPhone không phải dựng lại lần nào.
  @State private var width: CGFloat = 0

  func body(content: Content) -> some View {
    let margin = on ? max(0, ((width - column) / 2).rounded(.down)) : 0
    content
      .contentMargins(.horizontal, margin > 0 ? margin : nil, for: .scrollContent)
      .onGeometryChange(for: CGFloat.self) { $0.size.width > 600 ? $0.size.width : 0 } action: { width = $0 }
      .fullSheet()
  }
}

/// Two groups of blocks: one under the other as on an iPhone, side by side once the page is wide. Switching between the
/// two keeps every block alive (same identity), so folding the phone mid-way loses nothing that was typed or opened.
///
/// Hai nhóm khối: trên iPhone nhóm sau nằm dưới nhóm trước; trang rộng thì đứng cạnh nhau. Đổi qua lại không dựng lại
/// khối nào, nên gập máy hay xoay iPad giữa chừng không mất gì đang gõ, đang mở.
struct PageColumns<Leading: View, Trailing: View>: View {
  var alignment: HorizontalAlignment = .center
  /// Phần bề ngang của cột trước khi đứng cạnh nhau.
  var split: CGFloat = 0.42
  @ViewBuilder let leading: Leading
  @ViewBuilder let trailing: Trailing
  @Environment(\.pageWidth) private var page

  var body: some View {
    let layout = page == .wide
      ? AnyLayout(SplitLayout(split: split, gap: DS.Spacing.lg))
      : AnyLayout(VStackLayout(alignment: alignment, spacing: DS.Spacing.md))
    layout {
      VStack(alignment: alignment, spacing: DS.Spacing.md) { leading }
      VStack(alignment: alignment, spacing: DS.Spacing.md) { trailing }
    }
  }
}

/// A collection (medals, photos): two across on an iPhone, three on a standing iPad or an unfolded iPhone Duo, four when
/// the page is wide. The page around it uses `mainPage()`.
///
/// Bộ sưu tập (huy chương, ảnh): iPhone hai ô một hàng, iPad dựng hay iPhone Duo mở ba ô, trang rộng bốn ô. Trang bọc
/// ngoài dùng `mainPage()`.
struct CollectionGrid<Content: View>: View {
  var spacing: CGFloat = DS.Spacing.sm
  @ViewBuilder let content: Content
  @Environment(\.pageWidth) private var page

  private var count: Int {
    switch page {
    case .compact: 2
    case .regular: 3
    case .wide: 4
    }
  }

  var body: some View {
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: count), spacing: spacing
    ) { content }
  }
}

/// Hai cột theo tỉ lệ, thẳng mép trên.
private struct SplitLayout: Layout {
  let split: CGFloat
  let gap: CGFloat

  private func widths(_ total: CGFloat, _ count: Int) -> [CGFloat] {
    guard count > 1 else { return [total] }
    let first = ((total - gap) * split).rounded(.down)
    return [first, total - gap - first]
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let total = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 900, height: 0)).width
    let heights = zip(subviews, widths(total, subviews.count)).map { $0.sizeThatFits(.init(width: $1, height: nil)).height }
    return CGSize(width: total, height: heights.max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX
    for (view, width) in zip(subviews, widths(bounds.width, subviews.count)) {
      view.place(at: CGPoint(x: x, y: bounds.minY), proposal: .init(width: width, height: nil))
      x += width + gap
    }
  }
}

import ASCNDDesignSystem
import SwiftUI

extension View {
  /// Nền giấy ấm của ASCND (`DS.Color.background`, #f7f4ef / #070708) cho một
  /// màn: phủ cả vùng an toàn, và ẩn nền mặc định của List / Form / ScrollView
  /// để không còn màn nào nền trắng hệ thống (chủ dự án, 2026-10-12). Thẻ và
  /// hàng giữ nền riêng của chúng nên vẫn tách khỏi trang.
  ///
  /// Màn đẩy vào một `NavigationStack` không thừa hưởng nền của màn gốc
  /// (`containerBackground` cũng không), nên mỗi màn tự gọi.
  ///
  /// Màn rộng (iPad, iPhone Duo mở): nội dung thành một cột ở giữa, nền vẫn phủ hết (`readableColumn`, 22/12).
  /// `column: false` cho màn tự xếp bề ngang (trang gốc của tab dùng `mainPage()`, trang nhiều cột).
  func ascndPage(column: Bool = true) -> some View {
    scrollContentBackground(.hidden)
      .readableColumn(column)
      .background { WarmPaper() }
      .ascndBarGlass()
  }

  /// Thanh điều hướng kiểu nhoè MỘT kiểu cho mọi sheet và màn con (Kiệt 19/12: "áp dụng kiểu blur này
  /// ở toàn bộ app, cả bản sáng"): khi nội dung cuộn dưới thanh thì thanh hiện lớp vật liệu mờ — nội
  /// dung chìm dần, tên màn đọc được — sáng và tối đều theo màu hệ thống. Ở đầu trang thanh vẫn trong
  /// suốt (nền "tự động"). Gọi kèm `.ascndPage()`, màn nào cần kiểu riêng thì đặt sau.
  func ascndBarGlass() -> some View {
    toolbarBackground(.regularMaterial, for: .navigationBar)
  }
}

/// Giấy ấm — MỘT nền cho mọi màn (13/10, chủ dự án: "màu giấy ấm bị mất"):
/// giấy `DS.Color.background` + một quầng cam rất nhạt cố định ở đầu trang.
/// Cố định, không đổi theo việc kế tiếp hay theo tab — để không còn "chỗ có
/// chỗ không". Reduce Transparency: giấy phẳng.
struct WarmPaper: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    ZStack(alignment: .top) {
      DS.Color.background.swiftUI
      if !reduceTransparency {
        GeometryReader { geo in
          // 05/12 (Kiệt: "tụt fps"): trước đây là Ellipse + `.blur(radius: 100)` — bộ lọc nhoè cỡ
          // cả màn, GPU chạy lại mỗi khung khi cuộn, ở 64 màn. Nay là gradient elip vẽ thẳng, cùng
          // dáng quầng: khung 1,6× elip cũ, độ đậm giảm theo đường cong nhoè Gauss (so điểm ảnh
          // với bản nhoè: lệch trung bình 0,6/255, tối đa 3/255).
          EllipticalGradient(stops: Self.glow(alpha: scheme == .dark ? 0.14 : 0.13), center: .center)
            .frame(width: geo.size.width * 1.4 * 1.6, height: geo.size.height * 0.6 * 1.6)
            .position(x: geo.size.width * 0.5, y: geo.size.height * 0.05)
        }
      }
    }
    .ignoresSafeArea()
    .accessibilityHidden(true)
  }

  /// Độ đậm theo bán kính chuẩn hoá (0 tâm → 1 mép khung): ½·(1 + erf(z/√2)), mép elip cũ ở
  /// 1/1,6, bề rộng chuyển 0,35 lần bán kính ấy — dáng của elip sau nhoè bán kính 100.
  static func glow(alpha: Double) -> [Gradient.Stop] {
    let color = DS.Color.metricOrangeGraphic.swiftUI
    let levels: [Double] = [0.998, 0.993, 0.982, 0.957, 0.909, 0.830, 0.716, 0.576, 0.424, 0.284, 0.170, 0.091, 0]
    return levels.enumerated().map { i, v in
      Gradient.Stop(color: color.opacity(alpha * v), location: Double(i) / Double(levels.count - 1))
    }
  }
}

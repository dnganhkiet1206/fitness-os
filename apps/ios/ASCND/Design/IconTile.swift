import SwiftUI

/// The round icon that opens a row: the symbol in the colour of its area on a 12 % wash of the same colour. The circle
/// grows with the text size, up to 44 pt, and the symbol is sized from the circle, so it never spills over the edge.
///
/// Vòng biểu tượng đầu hàng, dùng chung cả app (23/12: trước mười hai nơi tự vẽ, chữ rất lớn thì biểu tượng tràn ra
/// ngoài vòng).
struct IconTile: View {
  let symbol: String
  let tint: Color
  @ScaledMetric(relativeTo: .footnote) private var scaled: CGFloat = 32

  init(_ symbol: String, tint: Color) {
    self.symbol = symbol
    self.tint = tint
  }

  var body: some View {
    let side = min(44, max(32, scaled))
    Image(icon: symbol)
      .font(.system(size: side * 0.42, weight: .semibold))
      .foregroundStyle(tint)
      .frame(width: side, height: side)
      .background(tint.opacity(0.12), in: Circle())
      .accessibilityHidden(true)
  }
}

/// An icon by name: Apple's own, or one of ASCND's symbols with Koa (`koa…`, drawn by `tools/koa-symbols/gen.swift`).
///
/// Dùng chỗ nào đặt tên icon dưới dạng chữ. Koa chỉ đứng ở việc của Koa (phòng, lời nói, AI), không thay icon thường.
extension Image {
  init(icon name: String) {
    self = name.hasPrefix("koa") ? Image(name) : Image(systemName: name)
  }
}

extension UIImage {
  static func icon(_ name: String) -> UIImage? {
    name.hasPrefix("koa") ? UIImage(named: name) : UIImage(systemName: name)
  }
}

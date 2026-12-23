import ASCNDDesignSystem
import SwiftUI

/// The app's one progress bar: a thin capsule whose empty part is a tint of the text colour. Pages each drew their own,
/// from 3 to 8 points high, and some empty parts were so dark that a bar looked full at a glance.
///
/// Thanh tiến độ dùng chung (23/12): cao 5, phần trống cùng một sắc nhạt ở mọi trang.
struct ThinBar: View {
  let fraction: Double
  let tint: Color

  static let height: CGFloat = 5
  static let track = DS.Color.foreground.swiftUI.opacity(0.1)

  var body: some View {
    let f = min(1, max(0, fraction))
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Self.track)
        // có tiến độ thì ít nhất cũng thấy một chấm tròn
        Capsule().fill(tint).frame(width: f > 0 ? max(Self.height, geo.size.width * f) : 0)
      }
    }
    .frame(height: Self.height)
    .accessibilityHidden(true)
  }
}

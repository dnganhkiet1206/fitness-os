import ASCNDDesignSystem
import SwiftUI

/// A score on its scale: one coloured segment per band, as wide as the band, with a marker where the score stands.
/// The band the score falls in keeps its full colour and the others fade.
///
/// Thang điểm chia vùng (điểm giấc ngủ, điểm sẵn sàng): mỗi vùng một đoạn màu rộng đúng theo vùng, chấm tròn chỉ điểm.
struct BandScale: View {
  struct Band {
    let share: Double
    let color: Color
    let label: String
  }

  let bands: [Band]
  /// Vùng của điểm; `nil` khi chưa có điểm.
  let current: Int?
  /// Chỗ của điểm trên thang, 0…1.
  let position: Double?

  var body: some View {
    GeometryReader { geo in
      let gap: CGFloat = 3
      let width = max(0, geo.size.width - gap * CGFloat(bands.count - 1))
      VStack(alignment: .leading, spacing: 6) {
        ZStack(alignment: .leading) {
          HStack(spacing: gap) {
            ForEach(bands.indices, id: \.self) { i in
              Capsule()
                .fill(bands[i].color.opacity(current == nil || current == i ? 0.9 : 0.28))
                .frame(width: width * bands[i].share, height: 8)
            }
          }
          if let position {
            Circle()
              .fill(Color.white)
              .frame(width: 18, height: 18)
              .overlay(Circle().strokeBorder(DS.Color.foreground.swiftUI, lineWidth: 3))
              .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
              .offset(x: min(max(geo.size.width * position - 9, 0), geo.size.width - 18))
          }
        }
        .frame(height: 18)
        HStack(spacing: gap) {
          ForEach(bands.indices, id: \.self) { i in
            Text(verbatim: bands[i].label)
              .font(DS.TextStyle.sized(11.5, current == i ? .bold : .medium))
              .foregroundStyle(current == i ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
              .frame(width: width * bands[i].share)
          }
        }
      }
    }
    .frame(height: 40)
    .accessibilityHidden(true)
  }
}

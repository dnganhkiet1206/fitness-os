import ASCNDCore
import SwiftUI

/// Bàn tay Koa: cùng màu lông, ba vạch móng.
struct KoaPaw: View {
  var body: some View {
    ZStack(alignment: .bottom) {
      RoundedRectangle(cornerRadius: 17, style: .continuous)
        .fill(Color(red: 0.75, green: 0.78, blue: 0.81))
      RoundedRectangle(cornerRadius: 17, style: .continuous)
        .strokeBorder(Color(red: 0.54, green: 0.58, blue: 0.63), lineWidth: 1.5)
      HStack(spacing: 8) {
        ForEach(0..<3, id: \.self) { _ in
          Capsule().fill(Color(red: 0.54, green: 0.58, blue: 0.63)).frame(width: 2.5, height: 10)
        }
      }
      .padding(.bottom, 5)
    }
  }
}

import ASCNDDesignSystem
import SwiftUI

/// Trang con của phòng Koa (Hạng, Tuần của Koa): tiêu đề lớn trên nền chung của app.
struct RoomDetailPage<Content: View>: View {
  let title: String
  @ViewBuilder var content: () -> Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        Text(verbatim: title)
          .font(.largeTitle.bold())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .accessibilityAddTraits(.isHeader)
        content()
      }
      .padding(DS.Spacing.md)
    }
    .navigationTitle(Text(verbatim: ""))
    .navigationBarTitleDisplayMode(.inline)
    .readableColumn()
    .background { TodayAmbient(accent: nil) }
  }
}

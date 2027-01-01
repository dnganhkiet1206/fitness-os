import ASCNDDesignSystem
import SwiftUI

/// Các trang xin quyền tràn màn hình (Kiệt 01/01/2027): mỗi trang cho thấy thứ quyền ấy đem lại.
///
/// Mỗi trang có đúng một nút và nút ấy luôn mở hộp của hệ thống. App Store không cho màn báo trước có lối "để sau"
/// (5.1.1): chỗ từ chối là hộp của hệ thống, ngay sau đó.
struct PermissionStage: View {
  let userId: String
  @State var pages: [PermissionAsk]
  let finish: () -> Void
  @Environment(AppServices.self) private var services
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var index = 0
  @State private var asking = false

  private var page: PermissionAsk { pages[index] }

  var body: some View {
    ZStack(alignment: .bottom) {
      Color.black.ignoresSafeArea()
      scene
      VStack(alignment: .leading, spacing: 0) {
        words
          .id(page)
          .transition(.opacity)
        HStack {
          dots
          Spacer()
        }
        .padding(.top, DS.Spacing.lg)
        Button {
          asking = true
          Task { await next() }
        } label: {
          Text("permission.continue")
        }
        .buttonStyle(.wideFilled)
        .disabled(asking)
        .accessibilityIdentifier("permission.continue")
        .padding(.top, DS.Spacing.lg)
      }
      .padding(.horizontal, DS.Spacing.lg)
      .padding(.bottom, DS.Spacing.md)
      .phoneColumn()
    }
    .environment(\.colorScheme, .dark)
  }

  /// Hình tràn sau thanh trạng thái tới đáy máy, chữ đứng ở phần dưới.
  private var scene: some View {
    PermissionScene(ask: page)
      .id(page)
      .transition(.opacity)
      .ignoresSafeArea()
  }

  private var words: some View {
    // Chữ trợ năng dài hơn màn thì cuộn, nút vẫn ở dưới.
    ViewThatFits(in: .vertical) {
      copy
      ScrollView { copy }
    }
  }

  private var copy: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(page.title)
        .font(DS.TextStyle.sized(34, .bold))
        .tracking(-0.6)
        .accessibilityAddTraits(.isHeader)
      Text(page.detail)
        .font(DS.TextStyle.sized(17))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .foregroundStyle(DS.Color.foreground.swiftUI)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var dots: some View {
    if pages.count > 1 {
      HStack(spacing: 7) {
        ForEach(pages.indices, id: \.self) { i in
          Capsule()
            .fill(DS.Color.foreground.swiftUI.opacity(i == index ? 0.95 : 0.28))
            .frame(width: i == index ? 20 : 7, height: 7)
        }
      }
      .accessibilityElement()
      .accessibilityLabel(Text("permission.page \(index + 1) \(pages.count)"))
    }
  }

  private func next() async {
    let more = await page.request(services, userId: userId).filter { !pages.contains($0) }
    asking = false
    guard index + 1 < pages.count + more.count else {
      UserDefaults.standard.set(true, forKey: PermissionAsk.doneKey)
      finish()
      return
    }
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      pages.insert(contentsOf: more, at: index + 1)
      index += 1
    }
  }
}

extension PermissionAsk {
  var title: LocalizedStringResource {
    switch self {
    case .health: "permission.health.title"
    case .motion: "permission.motion.title"
    case .notifications: "permission.notifications.title"
    case .camera: "permission.camera.title"
    }
  }

  var detail: LocalizedStringResource {
    switch self {
    case .health: "permission.health.detail"
    case .motion: "permission.motion.detail"
    case .notifications: "permission.notifications.detail"
    case .camera: "permission.camera.detail"
    }
  }
}

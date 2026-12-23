import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Nút "Kết nối Apple Health" cho những trang nhắc người dùng nối mà trước đây không có chỗ bấm (Hoạt động, Sinh
/// trắc học). Ẩn khi máy không có Apple Health hoặc đã nối; nối xong gọi `onConnected` để trang đọc lại số.
struct ConnectHealthButton: View {
  let onConnected: () async -> Void
  @Environment(AppServices.self) private var services: AppServices?
  /// nil = chưa hỏi xong: nút đã dựng nhưng trong suốt. Không để nhóm rỗng, vì `.task` trên nhóm rỗng không chạy.
  @State private var connected: Bool?
  @State private var working = false

  var body: some View {
    // empty-group: chưa hỏi xong thì nút vẫn được dựng (trong suốt)
    Group {
      if let services, services.health.isAvailable, connected != true {
        Button {
          working = true
          Task {
            if let userId = services.session.session?.userId {
              try? await services.health.syncNow(userId: userId, lang: AppServices.appLang)
              services.startHealthObserving()
            }
            let on = await services.health.isConnected()
            connected = on
            working = false
            if on { await onConnected() }
          }
        } label: {
          Label("hcard.connect.title", systemImage: "heart")
        }
        .buttonStyle(.wideSoft(DS.Color.destructive.swiftUI))
        .disabled(working || connected == nil)
        .opacity(connected == nil ? 0 : 1)
        .accessibilityHidden(connected == nil)
      }
    }
    // load-task: hỏi quyền một lần trên máy, không đọc mạng
    .task { if let services { connected = await services.health.isConnected() } }
  }
}

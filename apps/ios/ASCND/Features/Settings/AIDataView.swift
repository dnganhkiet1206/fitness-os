import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Cài đặt › Quyền riêng tư › "Dữ liệu AI" (Evidence-Based Planning M6, 04/12/2026).
///
/// Trò chuyện chung với Koa đã ngừng (D6). Dữ liệu AI cũ vẫn là của người dùng: xem và xoá những điều Koa nhớ
/// (`CoachMemoryView`, xoá theo RLS của chính chủ), tải toàn bộ (trí nhớ, hội thoại, tin nhắn) bằng "Tải dữ liệu".
/// Không xoá gì trên máy chủ thay người dùng; xoá hẳn hội thoại trên máy chủ chờ quyết định D13.
struct AIDataView: View {
  let userId: String
  let makeMemory: () -> CoachMemoryBook?
  @State private var memory: CoachMemoryBook?

  var body: some View {
    PaperForm {
      Section {
        Text("aidata.intro")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      Section {
        if let memory {
          NavigationLink {
            CoachMemoryView(book: memory)
          } label: {
            Label("aidata.memory", systemImage: "brain.head.profile")
          }
          .accessibilityIdentifier("settings.aiData.memory")
        }
        NavigationLink {
          DataExportView(userId: userId)
        } label: {
          Label("aidata.export", systemImage: "square.and.arrow.down.on.square")
        }
        .accessibilityIdentifier("settings.aiData.export")
      } footer: {
        Text("aidata.footer").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .scrollContentBackground(.hidden)
    .ascndPage()
    .navigationTitle(Text("aidata.title"))
    .navigationBarTitleDisplayMode(.large)
    .task { if memory == nil { memory = makeMemory() } }
  }
}

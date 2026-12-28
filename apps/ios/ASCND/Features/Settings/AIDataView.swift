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
  @Environment(AppServices.self) private var services: AppServices?

  var body: some View {
    PaperForm {
      if let consent = services?.aiConsent {
        Section {
          Toggle(
            isOn: Binding(
              get: { consent.isAllowed },
              // Bật thì qua đúng màn hỏi, tắt thì ngừng gửi ngay.
              set: { on in if on { Task { _ = await consent.ask() } } else { consent.revoke() } })
          ) {
            Label("aidata.toggle", systemImage: "sparkles")
          }
          .accessibilityIdentifier("settings.aiData.allow")
          .dsHaptic(.toggle, trigger: consent.isAllowed)
        } footer: {
          Text("aidata.toggle.footer").foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        Section {
          AIDataSentList().padding(.vertical, DS.Spacing.xs)
        } header: {
          Text("aidata.sent.header")
        } footer: {
          Text("aiconsent.never").foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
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

import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Nhập lý do cho một quyết định quản trị; lý do ghi vào nhật ký. Là view thường (không phải `.alert`) để chạy được
/// cả trong sheet chồng sheet.
struct AdminReasonSheet: View {
  let title: String
  var message: String? = nil
  var requiresReason = false
  var confirmTitle: String
  var destructive = false
  /// Lý do đã bỏ khoảng trắng thừa.
  var onConfirm: (String) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var reason = ""

  private var canConfirm: Bool {
    !requiresReason || !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    NavigationStack {
      Form {
        if let message {
          Section {
            Text(verbatim: message)
              .font(DS.TextStyle.body)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
        Section {
          TextEditor(text: $reason)
            .frame(minHeight: 96)
            .accessibilityLabel(Text(requiresReason ? "admin.reason.required" : "admin.reason.optional"))
        } header: {
          Text(requiresReason ? "admin.reason.required" : "admin.reason.optional")
        } footer: {
          Text("admin.reason.audit")
        }
      }
      .navigationTitle(Text(verbatim: title))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(confirmTitle) {
            onConfirm(reason.trimmingCharacters(in: .whitespacesAndNewlines))
            dismiss()
          }
          .disabled(!canConfirm)
          .foregroundStyle(destructive ? DS.Color.destructive.swiftUI : DS.Color.primary.swiftUI)
        }
      }
    }
  }
}

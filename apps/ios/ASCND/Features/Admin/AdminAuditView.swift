import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Nhật ký quản trị: 200 dòng gần nhất, lọc theo việc. Chỉ đọc (server chỉ cho thêm).
struct AdminAuditScreen: View {
  let book: AdminBook

  /// Việc app còn ghi; dòng cũ của Cộng đồng vẫn nằm trong "Tất cả", hiện nguyên mã.
  static let actions = ["ROLE_CHANGE", "FEEDBACK_UPDATE"]

  var body: some View {
    content
      .navigationTitle(Text("admin.audit.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .refreshable { await book.load() }
      .loadTask { if book.phase == .loading { await book.load() } }
  }

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      DSLoadingView()
    case .failed:
      DSErrorView(
        message: book.failure.map(AdminText.text) ?? String(localized: "admin.loadfailed")
      ) { Task { await book.load() } }
    case .notStaff:
      DSEmptyState(
        systemImage: "shield.slash", title: String(localized: "admin.audit.title"),
        message: String(localized: "admin.notstaff"))
    case .ready:
      list
    }
  }

  private var list: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: DS.Spacing.md) {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: DS.Spacing.sm) {
            actionChip(label: String(localized: "admin.audit.all"), action: nil)
            ForEach(Self.actions, id: \.self) { a in
              actionChip(label: AdminText.auditAction(a), action: a)
            }
          }
        }
        .noPullRefresh()
        if book.audit.isEmpty {
          DSEmptyState(
            systemImage: "list.clipboard", title: String(localized: "admin.audit.title"),
            message: String(localized: "admin.audit.empty"))
        } else {
          DSCard {
            VStack(spacing: DS.Spacing.md) {
              ForEach(book.audit) { row in
                AdminAuditRowView(row: row)
              }
            }
          }
        }
      }
      .padding(DS.Spacing.md)
    }
  }

  private func actionChip(label: String, action: String?) -> some View {
    let selected = book.auditAction == action
    return Button {
      Task { await book.selectAuditAction(action) }
    } label: {
      Text(verbatim: label)
        .font(DS.TextStyle.footnote.weight(selected ? .semibold : .regular))
        .foregroundStyle(
          selected ? DS.Color.background.swiftUI : DS.Color.foreground.swiftUI)
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.sm)
        .background(
          selected ? DS.Color.foreground.swiftUI : DS.Color.secondary.swiftUI, in: Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

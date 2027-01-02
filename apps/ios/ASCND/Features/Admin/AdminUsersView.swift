import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Danh sách tài khoản cho admin; ô tìm chờ gõ dừng 300 ms rồi mới gọi (mỗi lượt quét cả `auth.users`).
struct AdminUsersScreen: View {
  let book: AdminBook
  @State private var query = ""
  @State private var openUser: String?
  @State private var searchTask: Task<Void, Never>?

  var body: some View {
    content
      .navigationTitle(Text("admin.users.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .refreshable { await book.load() }
      .loadTask { if book.phase == .loading { await book.load() } }
      .pushes($openUser) { id in AdminUserScreen(book: book, userId: id) }
      .onDisappear { searchTask?.cancel() }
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
        systemImage: "shield.slash", title: String(localized: "admin.users.title"),
        message: String(localized: "admin.notstaff"))
    case .ready:
      list
    }
  }

  private var list: some View {
    ScrollView {
      LazyVStack(spacing: DS.Spacing.md) {
        HStack(spacing: DS.Spacing.sm) {
          Image(systemName: "magnifyingglass")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
          TextField(text: $query, prompt: Text("admin.users.search")) {
            Text("admin.users.search")
          }
          .font(DS.TextStyle.body)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .submitLabel(.search)
        }
        .padding(.horizontal, DS.Spacing.md)
        .frame(minHeight: 44)
        .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onChange(of: query) { _, q in
          searchTask?.cancel()
          searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await book.searchUsers(q)
          }
        }
        if book.users.isEmpty {
          DSEmptyState(
            systemImage: "person.2.slash", title: String(localized: "admin.users.title"),
            message: String(localized: "admin.users.empty"))
        } else {
          ForEach(book.users) { row in
            Button { openUser = row.userId } label: {
              DSCard { AdminUserRowView(row: row) }
            }
            .buttonStyle(.plain)
          }
        }
      }
      .padding(DS.Spacing.md)
    }
  }
}

/// Một người: tên, vai trò, email.
struct AdminUserRowView: View {
  let row: AdminUserRow

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(spacing: DS.Spacing.sm) {
        Text(verbatim: row.name)
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
        Spacer(minLength: 0)
        Text(verbatim: AdminText.role(row.role))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .padding(.horizontal, DS.Spacing.sm)
          .padding(.vertical, DS.Spacing.xs)
          .background(DS.Color.secondary.swiftUI, in: Capsule())
      }
      if let email = row.email, !email.isEmpty, email != row.name {
        Text(verbatim: email)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

/// Một số liệu nhỏ (số to, nhãn dưới).
struct AdminStat: View {
  let label: String
  let value: Int
  var alert = false
  var warn = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: "\(value)")
        .font(DS.TextStyle.title2)
        .foregroundStyle(
          alert ? DS.Color.destructive.swiftUI
            : warn ? DS.Color.readinessYellow.swiftUI : DS.Color.foreground.swiftUI)
      Text(verbatim: label)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .accessibilityLabel(Text(verbatim: "\(label) · \(value)"))
  }
}

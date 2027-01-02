import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Một tài khoản cho admin: vai trò (đổi phải có lý do), lượt AI, nhật ký quản trị.
struct AdminUserScreen: View {
  let book: AdminBook
  let userId: String

  /// Vai trò đang định đổi sang.
  @State private var changing: AppRole?

  /// Hộp báo UIKit, hiện ngay khi gán (xem `ConfirmAlert`).
  private var message: String? {
    get { nil }
    nonmutating set { if let newValue { ConfirmAlert.ok(newValue) } }
  }

  var body: some View {
    content
      .navigationTitle(Text("admin.user.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .refreshable { await book.loadUser(id: userId) }
      .loadTask { await book.loadUser(id: userId) }
      .sheet(item: $changing) { role in
        let title = String(localized: "admin.role.changeto \(AdminText.role(role))")
        AdminReasonSheet(
          title: title, requiresReason: true, confirmTitle: String(localized: "common.save"), destructive: role == .user
        ) { reason in
          Task { await setRole(role, reason: reason) }
        }
      }
  }

  @ViewBuilder private var content: some View {
    switch book.userPhase {
    case .loading:
      DSLoadingView()
    case .failed:
      if book.userFailure == .gone {
        DSEmptyState(
          systemImage: "person.slash", title: String(localized: "admin.user.title"),
          message: String(localized: "admin.user.gone"))
      } else {
        DSErrorView(
          message: book.userFailure.map(AdminText.text) ?? String(localized: "admin.loadfailed")
        ) { Task { await book.loadUser(id: userId) } }
      }
    case .notStaff:
      DSEmptyState(
        systemImage: "shield.slash", title: String(localized: "admin.user.title"),
        message: String(localized: "admin.notstaff"))
    case .ready:
      if let d = book.userDetail {
        detailView(d)
      } else {
        DSEmptyState(
          systemImage: "person.slash", title: String(localized: "admin.user.title"),
          message: String(localized: "admin.user.gone"))
      }
    }
  }

  // MARK: - Nội dung

  private func detailView(_ d: AdminUserDetail) -> some View {
    ScrollView {
      LazyVStack(spacing: DS.Spacing.md) {
        profileCard(d)
        aiCard(d)
        roleCard(d)
        historyCard(d)
      }
      .padding(DS.Spacing.md)
    }
  }

  private func profileCard(_ d: AdminUserDetail) -> some View {
    DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        HStack(spacing: DS.Spacing.sm) {
          Text(verbatim: d.name)
            .font(DS.TextStyle.title2)
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Spacer(minLength: 0)
          Text(verbatim: AdminText.role(d.role))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .padding(.horizontal, DS.Spacing.sm)
            .padding(.vertical, DS.Spacing.xs)
            .background(DS.Color.secondary.swiftUI, in: Capsule())
        }
        if let email = d.email, !email.isEmpty {
          Text(verbatim: email)
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// Lượt AI & gói của người này (Kiệt 14/12/2026) — màn riêng, không có dữ liệu sức khoẻ.
  private func aiCard(_ d: AdminUserDetail) -> some View {
    NavigationLink {
      AdminUserAIScreen(userId: d.userId)
    } label: {
      DSCard {
        HStack(spacing: DS.Spacing.sm) {
          Label(String(localized: "admin.ops.account.title"), systemImage: "sparkles")
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Spacer(minLength: 0)
          Image(systemName: "chevron.right")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("admin.user.ai")
  }

  /// Đổi vai trò: một nút cho mỗi vai trò KHÁC vai trò hiện tại (mở sheet
  /// lý do bắt buộc). Không đổi vai trò của chính mình — màn ẩn nút, sổ và
  /// server cũng chặn. Hạ admin cuối cùng thì server chặn, màn hiện lỗi rõ
  /// (`.lastAdmin`).
  private func roleCard(_ d: AdminUserDetail) -> some View {
    DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        Text("admin.role.title")
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        if d.userId == book.userId {
          Text("admin.role.self")
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        } else {
          let busy = book.settingRole(user: d.userId)
          ForEach([AppRole.user, .admin].filter { $0 != d.role }, id: \.self) { role in
            DSButton(
              String(localized: "admin.role.changeto \(AdminText.role(role))"),
              style: .secondary
            ) { changing = role }
            .disabled(busy)
          }
          if busy { ProgressView().frame(maxWidth: .infinity) }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func historyCard(_ d: AdminUserDetail) -> some View {
    DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        Text("admin.history")
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        if d.history.isEmpty {
          Text("admin.history.empty")
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        } else {
          ForEach(d.history) { row in
            AdminAuditRowView(row: row)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func setRole(_ role: AppRole, reason: String) async {
    switch await book.setRole(user: userId, role: role, reason: reason) {
    case .done: message = String(localized: "admin.action.done")
    case .failed(let f): message = AdminText.text(f)
    case .ignored: break
    }
  }
}

extension AppRole: @retroactive Identifiable {
  public var id: String { rawValue }
}

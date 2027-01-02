import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Câu báo lỗi của các màn quản trị — mỗi loại một câu.
@MainActor
enum AdminText {
  static func text(_ f: AdminFailure) -> String {
    switch f {
    case .offline: String(localized: "admin.error.offline")
    case .forbidden: String(localized: "admin.error.forbidden")
    case .gone: String(localized: "admin.error.gone")
    case .lastAdmin: String(localized: "admin.role.lastadmin")
    case .server: String(localized: "admin.error.server")
    }
  }

  /// Tên hiển thị của một hành động trong nhật ký kiểm toán; hành động lạ
  /// (server thêm sau) hiện nguyên mã.
  static func auditAction(_ action: String) -> String {
    switch action {
    case "ROLE_CHANGE": String(localized: "admin.audit.rolechange")
    case "FEEDBACK_UPDATE": String(localized: "admin.audit.feedbackupdate")
    default: action
    }
  }

  static func date(_ iso: String) -> String {
    guard let t = EpochMillis(iso8601: iso) else { return iso }
    return Date(timeIntervalSince1970: TimeInterval(t.millis) / 1000)
      .formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(.app))
  }

  /// "3 giờ trước".
  static func ago(_ iso: String) -> String {
    guard let t = EpochMillis(iso8601: iso) else { return "" }
    return Date(timeIntervalSince1970: TimeInterval(t.millis) / 1000)
      .formatted(.relative(presentation: .named).locale(.app))
  }

  static func role(_ role: AppRole) -> String {
    switch role {
    case .user: String(localized: "admin.role.user")
    case .moderator: String(localized: "admin.role.moderator")
    case .admin: String(localized: "admin.role.admin")
    }
  }
}

/// Một dòng nhật ký: việc, người làm, lý do, thời gian.
struct AdminAuditRowView: View {
  let row: AdminAuditRow

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
        Text(verbatim: AdminText.auditAction(row.action))
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Spacer(minLength: 0)
        Text(verbatim: AdminText.ago(row.createdAt))
      }
      Text(
        verbatim: [row.actor ?? String(localized: "admin.role.system"), row.reason]
          .filter { !$0.isEmpty }.joined(separator: " · "))
        .lineLimit(2)
    }
    .font(DS.TextStyle.footnote)
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

public import Foundation

/// App roles, kept on the server and checked there on every admin call.
///
/// Quyền ở database, không ở nút bấm: client chỉ hỏi `my_app_role()` để biết nên vẽ gì. `moderator` là vai trò của
/// Cộng đồng cũ (gỡ 02/01/2027): app không cấp mới, chỉ còn đọc được nếu tài khoản nào đang giữ.
public enum AppRole: String, Sendable, Hashable, CaseIterable {
  case user, moderator, admin

  /// Giá trị lạ server thêm sau là người thường.
  public static func from(_ raw: String?) -> AppRole {
    raw == "admin" ? .admin : raw == "moderator" ? .moderator : .user
  }
}

/// Errors of the admin screens, one message each.
public enum AdminFailure: Error, Sendable, Hashable {
  case offline
  /// 42501: vai trò đã mất giữa chừng (hoặc chưa từng có).
  case forbidden
  /// P0002: thứ đang sửa không còn.
  case gone
  /// 22023 'cannot remove the last admin': không hạ admin cuối cùng.
  case lastAdmin
  case server(code: String?)

  static func map(_ error: any Error) -> AdminFailure { error as? AdminFailure ?? .server(code: nil) }
}

/// Loading state shared by every admin screen.
public enum AdminPhase: Sendable, Hashable {
  case loading
  case failed
  case ready
  /// Đã hỏi vai trò và người này không có quyền.
  case notStaff
}

/// Result of one admin decision.
public enum AdminDecision: Sendable, Hashable {
  case done
  case failed(AdminFailure)
  /// Không được phép, lý do trống khi bắt buộc, hay lệnh ấy đang chạy: không chạm server.
  case ignored
}

/// Counts sent by the server as a number or a numeric string.
enum AdminCount {
  static func of(_ v: JSONValue?) -> Int {
    switch v {
    case .number(let d)?: whole(d)
    case .string(let s)?: Double(s.trimmingCharacters(in: .whitespaces)).map(whole) ?? 0
    default: 0
    }
  }

  /// `NaN` thành 0; số khổng lồ không làm sập `Int(_:)`.
  private static func whole(_ d: Double) -> Int {
    guard d.isFinite, abs(d) < 1e15 else { return 0 }
    return Int(d)
  }
}

public import Foundation

/// Result of deleting an account (`delete-account`). 2xx only when everything is gone; `partial: true`
/// when something was destroyed before a failure.
///
/// Kết quả xoá tài khoản (`supabase/functions/delete-account` — App Store 5.1.1(v)).
///
/// Hàm trả 2xx CHỈ khi mọi thứ đã xoá; lỗi kèm `partial: true` khi đã có thứ bị
/// xoá (ảnh tiến trình) trước khi hỏng — app phải nói đúng điều ấy, không được nói
/// "chưa có gì bị xoá" khi ảnh đã mất.
public enum AccountDeletion: Sendable, Hashable {
  case deleted
  /// Không xoá xong; `partial` = đã có dữ liệu bị xoá.
  case failed(partial: Bool)
  /// Chưa tới được server — chắc chắn chưa có gì bị xoá.
  case offline
  /// Yêu cầu có thể đã tới server nhưng mất phản hồi (hết giờ, rớt mạng giữa
  /// chừng, lỗi lạ): có thể đã xoá xong. Không được nói "chưa có gì bị xoá";
  /// hàm phía server gọi lại an toàn (tài khoản đã mất → 200), nên bảo bấm lại.
  case unconfirmed
  /// Chưa có phiên (không gửi gì).
  case notSignedIn
  /// Server đòi đăng nhập lại (`403 reauth_required`, SEC-06): lần đăng nhập
  /// đã quá 10 phút hay phiên mở từ link email. Chưa có gì bị xoá.
  case reauthRequired

  /// Đọc phản hồi của hàm: mã HTTP + thân JSON (`{"ok":true}` / `{"error","partial"}`).
  public static func outcome(status: Int, body: Data?) -> AccountDeletion {
    if (200..<300).contains(status) { return .deleted }
    let object = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    if status == 403, object?["error"] as? String == "reauth_required" { return .reauthRequired }
    return .failed(partial: object?["partial"] as? Bool ?? false)
  }

  /// Lỗi trước khi yêu cầu kịp rời máy: không mạng, không phân giải / không nối
  /// được tới máy chủ, bắt tay TLS hỏng. Mọi lỗi khác (`timedOut`,
  /// `networkConnectionLost`, huỷ, lỗi lạ) có thể xảy ra SAU khi server đã nhận.
  public static let notSentCodes: Set<URLError.Code> = [
    .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
    .internationalRoamingOff, .dataNotAllowed, .callIsActive, .secureConnectionFailed,
  ]

  /// Đọc lỗi tầng vận chuyển (không có mã HTTP).
  public static func outcome(transport error: any Error) -> AccountDeletion {
    if let e = error as? URLError { return notSentCodes.contains(e.code) ? .offline : .unconfirmed }
    let ns = error as NSError
    if ns.domain == NSURLErrorDomain, notSentCodes.contains(where: { $0.rawValue == ns.code }) { return .offline }
    return .unconfirmed
  }
}

/// Port to the account-deletion function (Supabase implementation in `ASCNDBackend`).
///
/// Cổng gọi hàm xoá — bản Supabase ở `ASCNDBackend`.
public protocol AccountDeleter: Sendable {
  /// `appleAuthorizationCode`: mã của lần đăng nhập lại bằng Apple ngay trước
  /// đó — server dùng để thu hồi quyền Sign in with Apple (5.1.1(v)).
  func deleteAccount(appleAuthorizationCode: String?) async -> AccountDeletion
}

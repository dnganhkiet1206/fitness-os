public import ASCNDCore
import Foundation
import Supabase

/// The admin feedback inbox through `admin_feedback_list` / `admin_feedback_set` and signed URLs.
///
/// Hộp thư góp ý admin (Lát 2): hai RPC của migration `20261214090000_xsuite_feedback_admin.sql`
/// (quyền kiểm ở database — người không phải admin nhận 42501 → `.forbidden`) và link ký tạm 10
/// phút tới ảnh trong bucket riêng tư `feedback` (policy "Admins read feedback screenshots").
public struct SupabaseFeedbackAdmin: FeedbackAdminRemote {
  /// Link ảnh sống 10 phút: đủ xem, không thành đường dẫn lâu dài.
  static let signedURLSeconds = 600

  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  public func myRole() async throws -> String {
    do {
      let role: String = try await client.rpc("my_app_role").execute().value
      return role
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  public func feedbackList(
    status: FeedbackStatus, kind: Feedback.Kind?, beforeCreatedAt: String?, beforeId: String?, limit: Int
  ) async throws -> JSONValue {
    do {
      return try await client.rpc(
        "admin_feedback_list",
        params: ListParams(
          p_status: status.rawValue, p_kind: kind?.rawValue, p_before: beforeCreatedAt,
          p_before_id: beforeId, p_limit: limit)
      ).execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  public func setFeedback(id: String, status: FeedbackStatus, note: String?) async throws -> JSONValue {
    do {
      return try await client.rpc(
        "admin_feedback_set", params: SetParams(p_id: id, p_status: status.rawValue, p_note: note)
      ).execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  public func feedbackScreenshotURL(path: String) async throws -> URL {
    do {
      return try await client.storage.from(Feedback.bucket)
        .createSignedURL(path: path, expiresIn: Self.signedURLSeconds)
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  /// `nil` được mã hoá thành `null` để PostgREST chọn đúng hàm 5 tham số.
  struct ListParams: Encodable, Sendable {
    let p_status: String
    let p_kind: String?
    let p_before: String?
    let p_before_id: String?
    let p_limit: Int

    func encode(to encoder: any Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode(p_status, forKey: .p_status)
      try c.encode(p_kind, forKey: .p_kind)
      try c.encode(p_before, forKey: .p_before)
      try c.encode(p_before_id, forKey: .p_before_id)
      try c.encode(p_limit, forKey: .p_limit)
    }

    enum CodingKeys: String, CodingKey { case p_status, p_kind, p_before, p_before_id, p_limit }
  }

  struct SetParams: Encodable, Sendable {
    let p_id: String
    let p_status: String
    let p_note: String?

    func encode(to encoder: any Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode(p_id, forKey: .p_id)
      try c.encode(p_status, forKey: .p_status)
      try c.encode(p_note, forKey: .p_note)
    }

    enum CodingKeys: String, CodingKey { case p_id, p_status, p_note }
  }
}

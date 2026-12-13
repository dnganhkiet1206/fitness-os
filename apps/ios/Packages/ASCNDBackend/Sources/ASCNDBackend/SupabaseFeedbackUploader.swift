public import ASCNDCore
import Foundation
import Supabase

/// Uploads a feedback screenshot to the PRIVATE `feedback` bucket (folder = user id).
///
/// Tải ảnh chụp của một góp ý lên bucket riêng tư `feedback`. Policy storage chỉ cho chèn vào
/// thư mục của chính người dùng; không sửa, không xoá.
public struct SupabaseFeedbackUploader: FeedbackScreenshotUploader {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  public func upload(path: String, jpeg: Data) async throws {
    try await client.storage.from(Feedback.bucket)
      .upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg"))
  }
}

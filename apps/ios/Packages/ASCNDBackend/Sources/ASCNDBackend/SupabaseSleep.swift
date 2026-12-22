public import ASCNDCore
import Foundation
import Supabase

/// Deletes one night of sleep (`id` AND `user_id`) and returns rows deleted.
///
/// Xoá một đêm (`useDeleteSleepLog`): `delete().eq('id').eq('user_id')` rồi
/// `confirmWrite` — trả số hàng đã xoá để bên gọi phân biệt "đã xoá" với
/// "không có gì để xoá".
public struct SupabaseSleepLogRemover: SleepLogRemover {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  public func deleteNight(id: String, userId: String) async throws(RowStoreError) -> Int {
    do {
      let gone: [JSONValue] = try await client.table("sleep_logs")
        .delete()
        .eq("id", value: id)
        .eq("user_id", value: userId)
        .select("id")
        .execute().value
      return gone.count
    } catch {
      throw SupabaseRowStore.wrap(error)
    }
  }
}

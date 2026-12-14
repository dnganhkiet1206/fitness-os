@testable import ASCNDBackend
import Foundation
import Testing

/// Hộp thư góp ý admin (Lát 2): tham số nil vẫn phải gửi khoá `null`, nếu không PostgREST không
/// khớp đúng hàm (PGRST202) — cùng bài học với `WornParams` (Devin #967).
struct FeedbackAdminParamsTests {
  @Test func listParamsAlwaysCarryEveryKey() throws {
    let p = SupabaseFeedbackAdmin.ListParams(
      p_status: "new", p_kind: nil, p_before: nil, p_before_id: nil, p_limit: 0)
    let o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any]
    #expect(Set(o?.keys.map { $0 } ?? []) == ["p_status", "p_kind", "p_before", "p_before_id", "p_limit"])
    #expect(o?["p_kind"] is NSNull && o?["p_before"] is NSNull && o?["p_before_id"] is NSNull)
    #expect(o?["p_limit"] as? Int == 0)
  }

  /// `p_note: null` = giữ ghi chú (đổi trạng thái không được xoá ghi chú).
  @Test func setParamsSendNullNoteToKeepIt() throws {
    let p = SupabaseFeedbackAdmin.SetParams(p_id: "f", p_status: "done", p_note: nil)
    let o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any]
    #expect(o?.keys.contains("p_note") == true)
    #expect(o?["p_note"] is NSNull)
  }
}

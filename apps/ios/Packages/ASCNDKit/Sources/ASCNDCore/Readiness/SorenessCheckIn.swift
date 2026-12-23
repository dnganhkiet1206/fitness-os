import Foundation

/// One-tap soreness / illness check-in on Today (RDY-02): four soreness levels
/// (the first is "not sore", so a rested user can answer too) plus an illness toggle, written to the same manual `biometric_samples` row
/// the detailed 1–10 form uses, so the signal reaches readiness and
/// `TrainingCaution` exactly like a form entry.
///
/// Chip đau cơ / ốm một chạm trên Hôm nay (RDY-02, audit 16/12): trước đây
/// tín hiệu chủ quan duy nhất bắt được đau / ốm nằm sau form sinh trắc nhiều
/// bước. Bốn mức chip ghi cùng hàng `manual` với thang 1–10 chi tiết:
/// không đau = 1 (đúng nghĩa số 1 của form, thêm 23/12), nhẹ = 2 (không trừ điểm — chủ đích, chữ trên thẻ nói rõ), vừa = 5,
/// nhiều = 8 (≥ ngưỡng 7 của `DailyPlan.Recovery.highSorenessThreshold` nên
/// kế hoạch hôm nay tự nhẹ đi; ốm → nghỉ). Đây là tự báo của người dùng để
/// điều chỉnh buổi tập, không phải chẩn đoán y khoa.
public enum SorenessCheckIn {
  public enum Level: String, Sendable, Hashable, CaseIterable {
    case fine, light, moderate, high

    /// Giá trị 1–10 ghi vào `soreness_1_10` cho mức này.
    public var value: Int {
      switch self {
      case .fine: 1
      case .light: 2
      case .moderate: 5
      case .high: 8
      }
    }
  }

  /// Mức chip tương ứng một giá trị 1–10 đã ghi (kể cả từ form chi tiết):
  /// 1 không đau, 2–3 nhẹ, 4–6 vừa, 7–10 nhiều. Ngoài thang / không hữu hạn → `nil`
  /// (chưa trả lời), không đoán.
  public static func level(forSoreness soreness: Double?) -> Level? {
    guard let soreness, soreness.isFinite, soreness >= 1, soreness <= 10 else { return nil }
    if soreness >= 7 { return .high }
    if soreness >= 4 { return .moderate }
    return soreness < 1.5 ? .fine : .light
  }

  /// Đã trả lời hôm nay chưa: có đau cơ hợp lệ hoặc đã báo ốm. Đã trả lời thì
  /// thẻ thu về một dòng tóm tắt — không hỏi lặp mỗi lần mở Hôm nay.
  public static func answered(soreness: Double?, ill: Bool) -> Bool {
    ill || level(forSoreness: soreness) != nil
  }

  /// One tap on the chip row. The other half of today's report is preserved:
  /// picking a soreness level never clears illness, and toggling illness
  /// never clears soreness.
  public enum Action: Sendable, Hashable {
    case soreness(Level)
    case ill(Bool)
  }

  /// Trạng thái tự báo mới sau một chạm, từ trạng thái hiện tại của hôm nay.
  public static func applying(
    _ action: Action, soreness: Double?, ill: Bool
  ) -> (soreness: Int?, ill: Bool) {
    switch action {
    case .soreness(let level):
      return (level.value, ill)
    case .ill(let nowIll):
      // Giữ nguyên đau cơ đã báo (làm tròn về thang 1–10); giá trị hỏng thì bỏ.
      let kept = level(forSoreness: soreness) == nil ? nil : soreness.map { Int($0.rounded()) }
      return (kept, nowIll)
    }
  }
}

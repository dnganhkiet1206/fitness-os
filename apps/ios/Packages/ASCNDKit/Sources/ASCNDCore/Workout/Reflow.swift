public import Foundation

/// Smart rescheduling of the week (UI pending owner review).
///
/// Dời lịch thông minh (29/11, Kiệt chọn; mock `docs/design/mocks/dp-reflow-week.html` bản 2 — CHỜ DUYỆT,
/// phần giao diện chưa làm). Lời hứa V1: "giúp tôi tiếp tục khi lịch sống bị đảo lộn".
///
/// Hàm thuần: hôm qua lỡ một buổi trong lịch, hôm nay trống → đề xuất mang ĐÚNG buổi ấy sang hôm nay.
/// Chạm "Bắt đầu" = `PlanEditor.postpone(date: from, to: to)` (hai hàng đổi lịch, như dời tay); "Giữ lịch
/// như cũ" = không đổi gì, không hỏi lại trong ngày. Không bao giờ:
/// - chồng buổi (hôm nay đã có buổi, hay đã tập);
/// - đè ngày nghỉ người dùng đã đặt, hay ngày Tạm nghỉ;
/// - dời qua tuần khác (hôm nay là thứ Hai thì buổi Chủ nhật thuộc tuần trước);
/// - tạo hơn `KoaGains.maxActiveStreak` ngày tập liền ("Nghỉ là một phần của tập", 29/10);
/// - đề xuất "bỏ buổi" (bỏ qua đã là mặc định khi không làm gì);
/// - đề xuất buổi bù khi người dùng ốm hôm nay (`TrainingCaution.blocksTraining`, D3 04/12).
public enum Reflow {
  public struct Proposal: Sendable, Hashable {
    /// Ngày buổi bị lỡ (hôm qua).
    public let from: LocalDate
    /// Ngày nhận buổi (hôm nay).
    public let to: LocalDate
    public let templateId: String
  }

  /// - Parameters:
  ///   - snapshot: kế hoạch đã áp đổi lịch; `nil` = chưa đọc xong (không đoán).
  ///   - trained: các ngày có buổi tập đã ghi (mọi loại) — để biết hôm qua có lỡ không, hôm nay đã tập chưa.
  ///   - pause: Tạm nghỉ, nếu có.
  ///   - declinedToday: người dùng đã chọn "Giữ lịch như cũ" hôm nay.
  public static func proposal(
    today: LocalDate, snapshot: TemplateSnapshot?, trained: Set<LocalDate>, pause: KoaPause? = nil, declinedToday: Bool = false,
    caution: TrainingCaution? = nil, in tz: TimeZone = .current
  ) -> Proposal? {
    guard let snapshot, snapshot.overridesSupported, !declinedToday, caution?.blocksTraining != true else { return nil }
    let yesterday = today.adding(days: -1)
    // cùng tuần: thứ Hai không kéo buổi Chủ nhật của tuần trước
    guard yesterday.weekStart == today.weekStart else { return nil }
    // Tạm nghỉ hôm qua là nghỉ có chủ ý; Tạm nghỉ hôm nay thì không gợi buổi
    guard pause?.contains(yesterday) != true, pause?.contains(today) != true else { return nil }
    // hôm qua có buổi trong lịch mà không tập gì; buổi vừa lập hôm nay thì hôm qua chưa hề lỡ
    guard !trained.contains(yesterday), let template = snapshot.plan(for: yesterday, today: today).template,
      template.existed(on: yesterday, in: tz)
    else { return nil }
    // hôm nay trống thật: `.unplanned` = không buổi và không nghỉ đã đặt; và chưa tập
    guard snapshot.plan(for: today, today: today).status == .unplanned, !trained.contains(today) else { return nil }
    guard run(from: today, snapshot: snapshot) <= KoaGains.maxActiveStreak else { return nil }
    return Proposal(from: yesterday, to: today, templateId: template.id)
  }

  /// Số ngày tập liền nếu hôm nay thành ngày tập: hôm nay và các ngày có buổi trong lịch liền sau (nhìn tới
  /// tối đa một tuần). Không cần đếm lùi: hôm qua là ngày lỡ nên chuỗi phía trước đã đứt.
  static func run(from today: LocalDate, snapshot: TemplateSnapshot) -> Int {
    var n = 1
    for k in 1...7 {
      guard snapshot.plan(for: today.adding(days: k), today: today).template != nil else { break }
      n += 1
    }
    return n
  }
}

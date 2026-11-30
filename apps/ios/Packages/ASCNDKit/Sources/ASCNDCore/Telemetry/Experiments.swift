/// A/B experiment infrastructure: deterministic group assignment, built before real users exist.
///
/// Thí nghiệm A/B (#527, 29/11; báo cáo Phòng thí nghiệm ASCND số 1): hạ tầng dựng TRƯỚC ngày có người
/// dùng thật, để nhóm TestFlight đầu tiên đã đo được, không mất tháng dữ liệu đầu.
///
/// - Gán nhóm tất định trên máy: băm FNV-1a 64 bit của `"<tên>/<mã tài khoản>"`. Cùng người luôn cùng
///   nhóm, trên mọi máy, qua cài lại app, không cần server hay feature flag từ xa. Hai thí nghiệm khác tên
///   gán nhóm độc lập với nhau.
/// - Nhóm đi kèm MỌI sự kiện PostHog dưới khoá `exp` (`Telemetry.capture`), dạng token
///   `"<tên>:<nhóm>+<tên>:<nhóm>"`, qua danh sách cho phép của `TelemetryScrubber`. Không PII: chỉ tên
///   thí nghiệm và tên nhóm, không mã tài khoản.
/// - `all` hiện TRỐNG: chưa thí nghiệm nào chạy, app hành xử y như trước. Thêm một thí nghiệm là một
///   quyết định sản phẩm (Kiệt duyệt), kèm câu hỏi cần trả lời và chỉ số đo.
public enum Experiments {
  public struct Experiment: Sendable, Hashable {
    /// `[a-z0-9_]`, ngắn: đi vào token đo lường (≤ 64 ký tự cho cả nhãn).
    public let name: String
    /// Nhóm đầu tiên là nhóm đối chứng (hành vi hiện tại).
    public let variants: [String]
    /// `false` = ai cũng ở nhóm đối chứng và nhãn không nhắc tới thí nghiệm này.
    public let active: Bool
    /// Ngày bắt đầu (thí nghiệm đổi luật tính, như `missed_bonus`): luật mới chỉ áp từ ngày này.
    public let startedOn: LocalDate?

    public init(name: String, variants: [String], active: Bool, startedOn: LocalDate? = nil) {
      self.name = name
      self.variants = variants
      self.active = active
      self.startedOn = startedOn
    }

    public var control: String { variants.first ?? "control" }
  }

  /// Thưởng Gains nhỏ cho buổi trong lịch đầu tiên sau đúng một buổi lỡ (29/11; báo cáo Phòng thí nghiệm
  /// ASCND số 1; Kiệt giao agent quyết). **TẮT**: bật = đặt `active: true` và `startedOn` là ngày bật — một
  /// quyết định của Kiệt khi có TestFlight. Câu hỏi: thưởng có làm tăng tỉ lệ tập buổi kế tiếp sau một
  /// lần lỡ không (`comeback_session`, `workout_completed` theo nhãn `exp`).
  public static let missedBonus = Experiment(name: "missed_bonus", variants: ["control", "bonus"], active: false)

  /// Các thí nghiệm đang khai báo. Thí nghiệm tắt không đổi hành vi và không vào nhãn đo lường.
  public static let all: [Experiment] = [missedBonus]

  /// Ngày bắt đầu thưởng `missed_bonus` cho người này (`KoaGains.Week.comebackBonusFrom`); `nil` khi thí
  /// nghiệm tắt, chưa có ngày bắt đầu, hay người này ở nhóm đối chứng.
  public static func comebackBonusFrom(userId: String?, experiment e: Experiment = missedBonus) -> LocalDate? {
    guard e.active, let start = e.startedOn, variant(e, userId: userId) == "bonus" else { return nil }
    return start
  }

  /// Trần độ dài nhãn — trùng trần token của `TelemetryScrubber.isToken`.
  public static let maxLabelLength = 64

  /// Nhóm của `userId` trong `e`. Thí nghiệm tắt, không có nhóm, hay chưa đăng nhập → nhóm đối chứng.
  public static func variant(_ e: Experiment, userId: String?) -> String {
    guard e.active, e.variants.count > 1, let userId, !userId.isEmpty else { return e.control }
    let h = fnv1a64("\(e.name)/\(userId.lowercased())")
    return e.variants[Int(h % UInt64(e.variants.count))]
  }

  /// Nhãn gửi kèm sự kiện: các thí nghiệm ĐANG chạy, theo thứ tự khai báo. `nil` khi không có thí
  /// nghiệm nào chạy hay chưa đăng nhập. Nhãn dài quá trần thì cắt ở ranh giới thí nghiệm, không bao giờ
  /// gửi một token hỏng.
  public static func label(userId: String?, in list: [Experiment] = all) -> String? {
    guard let userId, !userId.isEmpty else { return nil }
    var parts: [String] = []
    var length = 0
    for e in list where e.active && e.variants.count > 1 {
      let part = "\(e.name):\(variant(e, userId: userId))"
      let next = length + (parts.isEmpty ? 0 : 1) + part.count
      guard next <= maxLabelLength else { break }
      parts.append(part)
      length = next
    }
    return parts.isEmpty ? nil : parts.joined(separator: "+")
  }

  /// FNV-1a 64 bit trên UTF-8 — ổn định qua phiên bản Swift và nền tảng (khác `Hasher`, có seed ngẫu
  /// nhiên mỗi lần chạy).
  static func fnv1a64(_ s: String) -> UInt64 {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for b in s.utf8 {
      h ^= UInt64(b)
      h = h &* 0x0000_0100_0000_01b3
    }
    return h
  }
}

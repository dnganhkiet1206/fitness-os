/// Koa trial: a deliberate, user-approved experiment.
///
/// Thí nghiệm có chủ đích của Koa (E1, 30/11 — `docs/research/LAB_REPORT_02.md`). Bước tiếp của Phòng thí nghiệm:
/// thay vì chờ tương quan tự hiện ra (thiếu sức mạnh — 25 % độ nhạy trên người dùng mô phỏng), Koa đề nghị một
/// thử nghiệm N-of-1: trong `days` ngày (mặc định 4 tuần), mỗi ngày Koa gán "làm" (A) hay "không" (B) theo khối hai ngày ngẫu nhiên có
/// cân bằng; cuối kỳ so kết quả hôm sau của ngày A với ngày B. Một giả thuyết, đăng ký trước, một phép kiểm.
///
/// Hàm thuần, có seed: cùng thí nghiệm luôn ra cùng lịch.
///
/// Evidence-Based Planning E3 (04/12/2026): the verdict no longer counts days with missing data as "did not follow
/// the schedule" (old denominator = all days), requires enough days with data (`minCoverage`), and only reports an
/// effect when the intention-to-treat comparison (by assignment) points the same way as the per-protocol one.
/// The invitation stays OFF (`offerEnabled`) until the owner re-approves Koa Lab (decision D8).
public enum KoaTrial {
  /// Whether the app may invite a NEW trial (D8, 04/12/2026: off). Running trials and stored state are kept.
  /// Lời mời thí nghiệm mới: tắt cho tới khi Kiệt duyệt lại (D8). Thí nghiệm đang chạy vẫn giữ.
  public static let offerEnabled = false
  /// Fraction of trial days that must have both the actual condition and the next-day outcome.
  /// Tỷ lệ ngày có ĐỦ dữ liệu (điều kiện + kết quả hôm sau) tối thiểu để kết luận.
  public static let minCoverage = 0.7
  /// 4 tuần (30/11, đo trên mô phỏng, nhiễu 8 %/ngày): hiệu ứng 10 % — 14 ngày bắt được 38 %, 28 ngày 72 %; dương tính giả
  /// ~5 % ở cả hai. Hai tuần chỉ đủ cho hiệu ứng rất lớn.
  public static let defaultDays = 28
  /// Tỷ lệ ngày làm đúng lịch tối thiểu (trên các ngày BIẾT điều kiện thực tế) để kết luận.
  public static let minAdherence = 0.7
  /// Một phép kiểm đăng ký trước → hai phía α = 0,05.
  public static let minZ = 1.96
  public static let minPercent = 3

  public struct Plan: Sendable, Hashable {
    public let pair: KoaLab.Pair
    public let start: LocalDate
    public let days: Int
    /// `true` = ngày A (làm), theo thứ tự từ `start`.
    public let schedule: [Bool]

    public func assigned(_ d: LocalDate) -> Bool? {
      let i = d.daysSinceEpoch - start.daysSinceEpoch
      return schedule.indices.contains(i) ? schedule[i] : nil
    }
    public var end: LocalDate { start.adding(days: days) }
  }

  /// Lịch khối hai ngày: mỗi khối một A một B, thứ tự trong khối ngẫu nhiên theo `seed` (cân bằng tuyệt đối, không để
  /// mọi ngày A rơi vào cuối tuần).
  public static func plan(_ pair: KoaLab.Pair, start: LocalDate, days: Int = defaultDays, seed: UInt64) -> Plan {
    var state = seed &+ 0x9E37_79B9_7F4A_7C15
    var out: [Bool] = []
    while out.count < days {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      let aFirst = (state >> 33) & 1 == 1
      out += aFirst ? [true, false] : [false, true]
    }
    return Plan(pair: pair, start: start, days: days, schedule: Array(out.prefix(days)))
  }

  public enum Verdict: Sendable, Hashable {
    /// Chưa hết kỳ.
    case running(day: Int)
    /// Làm đúng lịch quá ít, hay thiếu kết quả: không kết luận.
    case notEnough(adherence: Double)
    /// Có tác dụng với người này (chiều theo dấu %).
    case effect(percent: Int, daysA: Int, daysB: Int)
    /// Đủ dữ liệu nhưng không thấy khác biệt rõ — cũng là một kết quả.
    case noClearEffect(percent: Int, daysA: Int, daysB: Int)
  }

  /// - Parameters:
  ///   - did: điều kiện thực tế từng ngày (ngủ trước 23h…); thiếu = không biết.
  ///   - outcomes: kết quả theo ngày (ngày `d + 1` là kết quả của ngày `d`).
  public static func verdict(_ p: Plan, did: [LocalDate: Bool], outcomes: [LocalDate: Double], today: LocalDate) -> Verdict {
    let lastOutcome = p.end  // kết quả của ngày cuối nằm ở ngày `end`
    guard today > lastOutcome else { return .running(day: max(0, min(p.days, today.daysSinceEpoch - p.start.daysSinceEpoch))) }
    // Per-protocol (a, b): only days that followed the schedule. Intention-to-treat (ia, ib): every day with data,
    // grouped by ASSIGNMENT. Days without data are missing — neither adherent nor not (E3, 04/12).
    var a: [Double] = [], b: [Double] = [], ia: [Double] = [], ib: [Double] = []
    var known = 0, followed = 0
    for (i, isA) in p.schedule.enumerated() {
      let d = p.start.adding(days: i)
      guard let actual = did[d], let y = outcomes[d.adding(days: 1)], y.isFinite else { continue }
      known += 1
      if isA { ia.append(y) } else { ib.append(y) }
      guard actual == isA else { continue }
      followed += 1
      if isA { a.append(y) } else { b.append(y) }
    }
    let coverage = Double(known) / Double(p.days)
    let adherence = known > 0 ? Double(followed) / Double(known) : 0
    guard coverage >= minCoverage, adherence >= minAdherence, a.count >= 3, b.count >= 3 else {
      return .notEnough(adherence: adherence)
    }
    let ma = KoaLab.median(a), mb = KoaLab.median(b)
    guard mb > 0 else { return .notEnough(adherence: adherence) }
    let percent = Int(((ma - mb) / mb * 100).rounded())
    let mia = KoaLab.median(ia), mib = KoaLab.median(ib)
    // ITT phải cùng chiều với per-protocol: người tự chọn ngày "làm" có thể khác ngày "không" vì lý do khác.
    let ittAgrees = mib > 0 && (mia - mib).sign == (ma - mb).sign && mia != mib
    if abs(percent) >= minPercent, abs(KoaLab.mannWhitneyZ(a, b)) >= minZ, ittAgrees {
      return .effect(percent: percent, daysA: a.count, daysB: b.count)
    }
    return .noClearEffect(percent: percent, daysA: a.count, daysB: b.count)
  }
}

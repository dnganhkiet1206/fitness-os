public import ASCNDCore
public import Foundation

/// Người dùng mô phỏng (30/11, Kiệt: "Bạn tạo test rồi tự thử" — `docs/research/LAB_REPORT_02.md`).
///
/// Sinh lịch sử tập / ngủ / ăn / HRV có seed, với **hiệu ứng thật đã biết** (`truth`), để chạy Evidence Engine (E1–E3)
/// đầu cuối và đo xem nó tìm lại được sự thật hay bịa ra sự thật. **Chỉ kiểm cơ chế.** Người mô phỏng làm đúng xác suất
/// ta đặt; họ không quên, không chán, không hiểu sai — kết quả từ đây là [Mô phỏng], không phải bằng chứng về người thật.
public enum SyntheticUsers {
  public struct Persona: Sendable, Hashable {
    public var name: String
    /// Thứ có buổi trong lịch (T2 = 0 … CN = 6).
    public var planned: Set<Int>
    public var rest: Set<Int>
    /// Xác suất tập vào ngày có lịch / ngày không lịch.
    public var adherence: Double
    public var offPlan: Double
    /// Các đợt bỏ hẳn: (ngày bắt đầu tính từ đầu lịch sử, số ngày). Trong đợt bỏ, xác suất tập × 0,05.
    public var lapses: [(start: Int, days: Int)]
    public var earlyBedtime: Double
    public var proteinMet: Double
    public var walkOnRest: Double
    /// Hiệu ứng tương đối THẬT của mỗi cặp (0,08 = kết quả hôm sau cao hơn 8 % khi điều kiện đúng).
    public var truth: [KoaLab.Pair: Double]
    /// Độ nhiễu tương đối của kết quả (độ lệch chuẩn xấp xỉ).
    public var noise: Double

    public static func == (a: Persona, b: Persona) -> Bool { a.name == b.name }
    public func hash(into h: inout Hasher) { h.combine(name) }
  }

  public static let steady = Persona(
    name: "steady", planned: [0, 2, 4], rest: [5, 6], adherence: 0.9, offPlan: 0.05, lapses: [], earlyBedtime: 0.6,
    proteinMet: 0.5, walkOnRest: 0.5, truth: [.earlySleepVolume: 0.08, .proteinReadiness: 0.06, .restWalkHRV: 0.05], noise: 0.08)
  public static let chaotic = Persona(
    name: "chaotic", planned: [0, 1, 3, 4], rest: [], adherence: 0.55, offPlan: 0.1, lapses: [(40, 9), (95, 6)],
    earlyBedtime: 0.3, proteinMet: 0.35, walkOnRest: 0.2, truth: [.earlySleepVolume: 0.12], noise: 0.15)
  public static let relapser = Persona(
    name: "relapser", planned: [0, 2, 4], rest: [6], adherence: 0.85, offPlan: 0.03, lapses: [(50, 21)],
    earlyBedtime: 0.5, proteinMet: 0.6, walkOnRest: 0.4, truth: [.proteinReadiness: 0.1], noise: 0.1)
  /// Không cặp nào có hiệu ứng: mọi phát hiện trên người này là dương tính giả.
  public static let null = Persona(
    name: "null", planned: [0, 2, 4], rest: [5, 6], adherence: 0.85, offPlan: 0.05, lapses: [], earlyBedtime: 0.5,
    proteinMet: 0.5, walkOnRest: 0.5, truth: [:], noise: 0.1)
  public static let weekend = Persona(
    name: "weekend", planned: [5, 6], rest: [], adherence: 0.8, offPlan: 0.08, lapses: [], earlyBedtime: 0.4,
    proteinMet: 0.4, walkOnRest: 0.3, truth: [.restWalkHRV: 0.1], noise: 0.1)

  public static let all = [steady, chaotic, relapser, null, weekend]

  public struct History: Sendable {
    public let persona: Persona
    public let today: LocalDate
    public let days: [KoaGains.Day]
    public let week: KoaGains.Week
    public let rows: KoaLabData.Rows
    public let proteinTargetG: Double
    /// Ngày có buổi trong lịch mà không tập (để đo quay lại).
    public let missedPlanned: [LocalDate]
  }

  /// Lịch sử `length` ngày kết thúc HÔM QUA so với `today`, múi giờ UTC.
  public static func history(_ p: Persona, seed: UInt64, today: LocalDate, length: Int = 120) -> History {
    var r = SplitMix64(seed: seed ^ fnv(p.name))
    func u() -> Double { Double(r.next() >> 11) / Double(1 << 53) }
    func gauss() -> Double { (u() + u() + u() + u() - 2) * 1.7320508 }  // xấp xỉ chuẩn, phương sai ≈ 1
    let start = today.adding(days: -length)
    let week = KoaGains.Week(planned: p.planned, rest: p.rest)
    var days: [KoaGains.Day] = [], logs: [JSONValue] = [], sleeps: [JSONValue] = [], bio: [JSONValue] = []
    var missed: [LocalDate] = []
    var early: [LocalDate: Bool] = [:], protein: [LocalDate: Bool] = [:], restWalk: [LocalDate: Bool] = [:]
    for i in 0..<length {
      let d = start.adding(days: i)
      let lapsing = p.lapses.contains { i >= $0.start && i < $0.start + $0.days }
      let planned = week.isPlanned(d)
      let pTrain = (planned ? p.adherence : p.offPlan) * (lapsing ? 0.05 : 1)
      let trained = u() < pTrain
      if planned, !trained { missed.append(d) }
      // điều kiện của hôm nay (đêm nay, đạm hôm nay, đi bộ nếu là ngày nghỉ)
      early[d] = u() < p.earlyBedtime
      protein[d] = u() < p.proteinMet
      let walked = !trained && u() < p.walkOnRest
      if !trained, !planned { restWalk[d] = walked }
      if trained { days.append(.init(date: d, personalRecord: false, kind: .heavy)) }
      if walked { days.append(.init(date: d, personalRecord: false, kind: .walk)) }
      // kết quả của hôm nay chịu ảnh hưởng điều kiện của HÔM QUA
      let y = d.adding(days: -1)
      func lift(_ pair: KoaLab.Pair, _ on: Bool?) -> Double { on == true ? 1 + (p.truth[pair] ?? 0) : 1 }
      let volume = trained ? 5000 * (1 + p.noise * gauss()) * lift(.earlySleepVolume, early[y]) : 0
      let readiness = 65 * (1 + p.noise * gauss()) * lift(.proteinReadiness, protein[y])
      let hrv = 50 * (1 + p.noise * gauss()) * lift(.restWalkHRV, restWalk[y])
      logs.append(.object([
        "date": .string(d.description), "volume_load": .number(max(0, volume.rounded())),
        "protein_g": .number(protein[d]! ? 130 : 80), "readiness_score": .number(max(1, readiness.rounded())),
      ]))
      bio.append(.object(["hrv_rmssd_ms": .number(max(5, hrv)), "date_time": .string("\(d)T07:00:00Z")]))
      let bed = early[d]! ? "\(d)T22:\(String(format: "%02d", Int(u() * 50)))" : "\(d.adding(days: 1))T00:\(String(format: "%02d", Int(u() * 50)))"
      sleeps.append(.object(["bedtime": .string(bed + ":00Z")]))
    }
    return History(
      persona: p, today: today, days: days, week: week,
      rows: .init(dailyLogs: logs, sleeps: sleeps, biometrics: bio), proteinTargetG: 120, missedPlanned: missed)
  }

  /// FNV-1a: băm tên ổn định giữa các lần chạy (`hashValue` của Swift thì không).
  static func fnv(_ s: String) -> UInt64 {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
    return h
  }
}

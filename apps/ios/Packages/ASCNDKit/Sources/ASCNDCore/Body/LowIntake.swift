public import Foundation

/// Repeated very-low calorie days: a gentle safety reminder, never a score.
///
/// Kiệt 18/12 (soát theo nghiên cứu tâm lý hành vi): app đếm calo có liên quan với rối loạn ăn uống ở
/// một nhóm người, và ăn quá ít lâu ngày làm mất cơ. Nên khi ít nhất `minLowDays` trong bảy ngày TRƯỚC
/// hôm nay (`AverageWindow`) có ghi bữa mà tổng kcal dưới sàn an toàn (`FitnessCalc.calorieFloor`:
/// 1.200 nữ / 1.500 nam và khác), Dinh dưỡng nhắc nhẹ một lần. Không chê, không đổi mục tiêu, không
/// thưởng / phạt. Ngày ghi thiếu bữa cũng rơi vào đây, nên lời nhắc nói rõ "nếu chưa ghi đủ thì bỏ qua".
/// Hôm nay không tính (ngày chưa xong).
public struct LowIntake: Sendable, Hashable {
  /// Số ngày có ghi mà dưới sàn.
  public let lowDays: Int
  /// Số ngày có ghi bữa (kcal > 0) trong khung.
  public let loggedDays: Int
  /// Sàn kcal đã dùng.
  public let floor: Int

  public static let minLowDays = 5

  /// `daily`: hàng `daily_logs` (`date`, `kcal`). `nil` khi không có gì để nhắc.
  public static func check(daily: [JSONValue], sex: FitnessCalc.Sex, today: LocalDate) -> LowIntake? {
    let floor = FitnessCalc.calorieFloor(sex)
    var logged = 0, low = 0
    for r in daily {
      guard let d = r["date"]?.stringValue.flatMap(LocalDate.init), AverageWindow.contains(d, before: today) else { continue }
      let k = JS.number(r["kcal"])
      guard k.isFinite, k > 0 else { continue }
      logged += 1
      if k < Double(floor) { low += 1 }
    }
    guard low >= minLowDays else { return nil }
    return LowIntake(lowDays: low, loggedDays: logged, floor: floor)
  }
}

extension FitnessCalc {
  /// The safe minimum the app's own targets never go below; manual entries below it get a warning.
  ///
  /// Sàn an toàn mà mục tiêu tự tính không bao giờ xuống dưới (1.200 kcal nữ / 1.500 kcal nam và khác).
  public static func safeFloor(sex: String) -> Int { calorieFloor(Sex(rawValue: sex) ?? .other) }
}

extension ProfileForm {
  /// Manual calorie target below the safe floor: the floor to show in the warning, or `nil`.
  ///
  /// Kiệt 18/12: cảnh báo, vẫn cho lưu (có thể đang theo chỉ dẫn của bác sĩ). Ô trống / 0 là "chưa đặt",
  /// không cảnh báo.
  public var calorieBelowFloor: Int? {
    guard let k = ProfileForm.jsNumber(tdeeTargetKcal), k.isFinite, k > 0 else { return nil }
    let floor = FitnessCalc.safeFloor(sex: sex)
    return k < Double(floor) ? floor : nil
  }
}

extension CalorieAdviceMemory {
  var lowIntakeKey: String { "ascnd_low_intake_seen.\(userId)" }

  /// "Đã hiểu" ẩn lời nhắc ăn quá ít trong `snoozeDays` ngày.
  public func dismissLowIntake(_ day: LocalDate) { store.set(day.description, forKey: lowIntakeKey) }

  public func showsLowIntake(_ low: LowIntake?, today: LocalDate) -> Bool {
    guard low != nil else { return false }
    guard let seen = store.string(forKey: lowIntakeKey).flatMap(LocalDate.init) else { return true }
    return today >= seen.adding(days: Self.snoozeDays)
  }
}

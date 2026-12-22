/// Age limits the app has already promised, in one place.
///
/// The Terms and the Privacy Policy (`legal-content.json`) say ASCND is for people 16 and older and does
/// not knowingly collect data from anyone younger. Calorie-deficit formulas are written for adults, so
/// between 16 and 17 the app keeps the energy target at maintenance.
///
/// Luật tuổi app đã hứa, gom một chỗ (22/12). Trước đó màn làm quen nhận cả ngày sinh của trẻ 9 tuổi và
/// giao luôn mức ăn thiếu; `SmartGoals.isAdult` chỉ chặn phần hiệu chỉnh.
public enum AgeRules {
  /// "Bạn phải đủ 16 tuổi trở lên" (Điều khoản, mục điều kiện).
  public static let minimum = 16
  public static let adult = 18

  /// Tuổi 0…15. Ngày sinh ở tương lai hay quá 130 tuổi là ngày SAI, có câu báo riêng.
  public static func tooYoung(dob: LocalDate?, today: LocalDate) -> Bool {
    guard let dob else { return false }
    return (0..<minimum).contains(FitnessCalc.age(dob: dob, today: today))
  }

  /// The goal the energy formula may use: under 18, the goal with a deficit falls back to maintenance.
  ///
  /// Mục tiêu dùng để tính calo và đạm. Mục tiêu người dùng chọn vẫn lưu nguyên.
  public static func energyGoal(_ goal: String, dob: LocalDate?, today: LocalDate) -> String {
    holdsDeficit(goal, dob: dob, today: today) ? "maintain" : goal
  }

  /// Đang giữ mức ăn đủ thay cho mức ăn thiếu: màn kế hoạch nói ra lý do.
  public static func holdsDeficit(_ goal: String, dob: LocalDate?, today: LocalDate) -> Bool {
    guard goal == "cut", let dob else { return false }
    return (0..<adult).contains(FitnessCalc.age(dob: dob, today: today))
  }
}

import Foundation

/// What the rooftop billboard shows, and when it turns to the next poster.
///
/// Nội dung biển quảng cáo trên nóc nhà của sân thượng (Kiệt 24/12: "chuyển động đẹp hơn, nhiều dạng tin hiển thị hơn").
/// Mỗi tấm là một áp phích có chuyển động riêng; tấm có số chỉ hiện số thật của người dùng, chưa có thì bỏ qua.
/// Sau này quảng cáo của gói miễn phí chỉ là thêm một loại tấm ở đây.
public enum RoofSign: Sendable, Hashable {
  /// Logo trên nền tia nắng xoay chậm.
  case logo
  /// Đồng hồ kim chạy giờ thật, dưới là thứ và ngày.
  case clock(String)
  /// Đỉnh núi lúc bình minh: mặt trời lên, cờ bay.
  case peak
  /// Tuần này đã tập mấy buổi, từng ngày sáng lên lần lượt.
  case week(title: String, done: Int, target: Int, days: [Bool])
  /// Đĩa tạ trượt vào thanh đòn.
  case barbell
  /// Trái tim đập và nhịp chạy ngang.
  case pulse
  /// Kỷ lục mới nhất.
  case record(title: String, value: String, name: String)
  /// Thời tiết ngoài phòng.
  case weather(KoaWeather, String)
  /// Ba chữ lớn trượt vào từ hai bên.
  case words([String])

  /// Một tấm đứng bao lâu, và bao lâu cuối là đang lật.
  public static let hold = 7.5
  public static let turn = 1.5

  /// The posters for this person today, graphic ones between the ones with numbers.
  ///
  /// Các tấm của hôm nay: tấm hình xen giữa tấm có chữ và số.
  public static func posters(
    lang: String, date: String, week: KoaWeek.State?, record: StudioScene.Board?, weather: KoaWeather
  ) -> [RoofSign] {
    func say(_ vi: String, _ en: String, _ es: String) -> String { RoomBoard.say(lang, vi, en, es) }
    var out: [RoofSign] = [.logo, .clock(date), .peak]
    if let week, week.target > 0 {
      out.append(.week(title: RoomBoard.word(.week, lang: lang), done: week.done, target: week.target, days: week.days.map(\.trained)))
    }
    out += [.barbell, .words(say("TẬP,ĂN,NGỦ", "LIFT,EAT,SLEEP", "ENTRENA,COME,DUERME").split(separator: ",").map(String.init))]
    if let record { out.append(.record(title: RoomBoard.word(.record, lang: lang), value: record.value, name: record.detail?.caption ?? "")) }
    out.append(.pulse)
    let sky =
      switch weather {
      case .clear: say("TRỜI QUANG", "CLEAR", "DESPEJADO")
      case .cloudy: say("CÓ MÂY", "CLOUDY", "NUBLADO")
      case .rain: say("CÓ MƯA", "RAIN", "LLUVIA")
      case .fog: say("SƯƠNG MÙ", "FOG", "NIEBLA")
      case .snow: say("TUYẾT RƠI", "SNOW", "NIEVE")
      }
    out.append(.weather(weather, sky))
    return out
  }

  /// Which poster is up at time `t`, how long it has been there, and how far the turn to the next one has got (0…1).
  ///
  /// `slats`: tấm này lật bằng nan xoay; không thì cuộn lên. Hai kiểu thay phiên, đều là cách biển ngoài phố thật đổi hình.
  public struct Moment: Sendable, Hashable {
    public var now = 0, next = 0
    public var age = 0.0, turning = 0.0
    public var slats = true
  }

  public static func moment(_ t: Double, count: Int) -> Moment {
    guard count > 1 else { return Moment(age: max(0, t)) }
    let step = (t / hold).rounded(.down), at = t - step * hold
    let i = Int(step.truncatingRemainder(dividingBy: Double(count)) + Double(count)) % count
    return Moment(
      now: i, next: (i + 1) % count, age: at + turn, turning: max(0, (at - (hold - turn)) / turn),
      slats: Int(step.truncatingRemainder(dividingBy: 2)) == 0)
  }

  /// Bề rộng còn thấy của một nan (0…1) và nan đang cho xem tấm mới chưa. Nan bên trái quay trước.
  public static func slat(_ i: Int, of count: Int, turning: Double) -> (width: Double, new: Bool) {
    let late = 0.4 * Double(i) / Double(max(1, count - 1)), u = min(1, max(0, (turning - late) / 0.6))
    let e = u * u * (3 - 2 * u)
    return (abs(cos(e * .pi)), e >= 0.5)
  }
}

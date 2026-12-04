import ASCNDCore
import Foundation

/// Chữ hiện của bữa / nước / ngủ / tập — dùng chung ở Hôm nay (tách khỏi "Kể cho Koa" khi màn ấy gỡ, M7 04/12/2026).
enum SpokenLogDisplay {
  /// "22:30" from a sleep clock. Giờ ngủ / dậy dạng "22:30".
  static func hhmm(_ c: SleepLog.Clock) -> String { String(format: "%d:%02d", c.hour, c.minute) }

  static func slot(_ s: String, lang: AppPreferences.Lang) -> String {
    switch (s, lang) {
    case ("breakfast", .vi): "Bữa sáng"
    case ("lunch", .vi): "Bữa trưa"
    case ("dinner", .vi): "Bữa tối"
    case ("snack", .vi): "Bữa phụ"
    case ("breakfast", .es): "Desayuno"
    case ("lunch", .es): "Almuerzo"
    case ("dinner", .es): "Cena"
    case ("snack", .es): "Merienda"
    case ("breakfast", _): "Breakfast"
    case ("lunch", _): "Lunch"
    case ("dinner", _): "Dinner"
    default: "Snack"
    }
  }

  static func water(_ ml: Int, unit: Water.Unit) -> String {
    if unit == .oz { return "\(Int(Water.displayVolume(Double(ml), unit).rounded())) oz" }
    return ml >= 1000 ? "\((Double(ml) / 1000).formatted(.number.precision(.fractionLength(0...2)).locale(.app))) L" : "\(ml) ml"
  }

  static func sleep(bed: SleepLog.Clock, wake: SleepLog.Clock, lang: AppPreferences.Lang) -> String {
    var m = (wake.hour * 60 + wake.minute) - (bed.hour * 60 + bed.minute)
    if m <= 0 { m += 1440 }
    let h = m / 60, mm = m % 60
    switch lang {
    case .vi: return mm == 0 ? "\(h) tiếng" : "\(h) tiếng \(mm) phút"
    case .en: return mm == 0 ? "\(h) h" : "\(h) h \(mm) min"
    case .es: return mm == 0 ? "\(h) h" : "\(h) h \(mm) min"
    }
  }

  static func workout(_ w: SpokenLog.Workout, lang: AppPreferences.Lang) -> String {
    let names: [SpokenLog.Workout.Kind: [String]] = [
      .run: ["Chạy bộ", "Run", "Correr"], .walk: ["Đi bộ", "Walk", "Caminar"], .cycle: ["Đạp xe", "Cycling", "Bicicleta"],
      .swim: ["Bơi", "Swim", "Natación"], .yoga: ["Yoga", "Yoga", "Yoga"], .gym: ["Tập gym", "Workout", "Entrenamiento"],
      .other: ["Tập luyện", "Workout", "Entrenamiento"],
    ]
    let i: Int, minute: String
    switch lang {
    case .vi: (i, minute) = (0, "phút")
    case .en: (i, minute) = (1, "min")
    case .es: (i, minute) = (2, "min")
    }
    let name = names[w.kind]?[i] ?? ""
    guard let m = w.minutes else { return name }
    return "\(name) · \(m) \(minute)"
  }

  static func food(_ f: SpokenLog.Food, lang: AppPreferences.Lang) -> String {
    var parts: [String] = []
    if let g = f.grams {
      parts.append("\(Int(g.rounded())) g")
    } else if f.servings != 1 || f.unit != nil {
      parts.append(f.servings.formatted(.number.precision(.fractionLength(0...2)).locale(.app)))
      if let u = f.unit { parts.append(u) }
    }
    parts.append(f.name)
    return parts.joined(separator: " ")
  }
}

import Foundation

/// "1 bài" / "8 set": số đếm có dạng một và nhiều (tiếng Anh, Tây Ban Nha). Khoá `.one` riêng như quy ước của catalog.
enum CountText {
  static func exercises(_ n: Int) -> String {
    n == 1 ? String(localized: "wb.count.exercise.one") : String(localized: "wb.count.exercise.other \(n)")
  }

  static func sets(_ n: Int) -> String {
    n == 1 ? String(localized: "wb.count.set.one") : String(localized: "wb.count.set.other \(n)")
  }

  /// "4 bài · 8 set", thêm "· ~35 phút" khi có.
  static func session(exercises e: Int, sets s: Int, minutes: Int? = nil) -> String {
    ([exercises(e), sets(s)] + (minutes.map { [String(localized: "today.minutes \($0)")] } ?? [])).joined(separator: " · ")
  }

  /// Còn mấy rep ở một mức RPE.
  static func repsLeft(_ n: Int) -> String {
    n == 1 ? String(localized: "rpe.sheet.meaning.left.one") : String(localized: "rpe.sheet.meaning.left \(n)")
  }
}

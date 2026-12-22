import ASCNDCore
import Foundation
import Testing

@testable import ASCND

/// KOA-T40: con số trong câu của Koa dựng một chỗ; chưa có giấc ngủ thì không nói "0 giờ 0 phút".
@MainActor
@Suite struct KoaLineNumbersTests {
  @Test func noSleepMeansNoSleepLine() {
    #expect(KoaLineNumbers.slept(nil) == nil)
    #expect(KoaLineNumbers.slept(DailySignals()) == nil)
  }

  @Test func sleepIsFormattedOnce() {
    var s = DailySignals()
    s.sleepMinutes = 450
    #expect(KoaLineNumbers.slept(s) == String(localized: "today.d.sleep \(7) \(30)"))
  }

  /// Koa có một cách xưng hô: "mình / bạn" (22/12, đề xuất 5.2). Đọc bảng tiếng Việt trong gói app.
  @Test func koaSpeaksWithOnePronounPair() throws {
    let path = try #require(Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: "vi"))
    let table = try #require(NSDictionary(contentsOfFile: path) as? [String: Any])
    let koa = table.filter { $0.key.hasPrefix("koa.") || $0.key.hasPrefix("mr.") }.compactMapValues { $0 as? String }
    #expect(koa.count > 100)
    for (key, line) in koa {
      let words = Set(line.lowercased().split { !$0.isLetter }.map(String.init))
      #expect(words.isDisjoint(with: ["tớ", "cậu"]), "\(key): \(line)")
      #expect(!line.lowercased().contains("linh vật"), "\(key): \(line)")
    }
  }
}

import Foundation
import Testing

@testable import ASCNDCore

/// Biển quảng cáo trên nóc nhà (`RoofSign`).
@Suite struct RoofSignTests {
  @Test func showsOnlyRealNumbers() {
    let bare = RoofSign.posters(lang: "vi", date: "T5 24/12", week: nil, record: nil, weather: .clear)
    #expect(bare.count == 7)
    for p in bare {
      if case .week = p { Issue.record("chưa có tuần mà có tấm tuần") }
      if case .record = p { Issue.record("chưa có kỷ lục mà có tấm kỷ lục") }
    }
    #expect(Set(bare).count == bare.count)
  }

  @Test(arguments: ["vi", "en", "es"]) func wordsFollowTheLanguage(_ lang: String) {
    let all = RoofSign.posters(lang: lang, date: "", week: nil, record: RoomBoard.recordPage(nil, unit: .kg, lang: lang), weather: .snow)
    #expect(all.count == 8)
    #expect(all.contains { if case .words(let w) = $0 { w.count == 3 } else { false } })
  }

  /// Tấm nào cũng tới lượt, đổi đúng tấm đã báo trước, không nhảy hình lúc sang nhịp mới.
  @Test func turnsWithoutJumping() {
    var seen = Set<Int>()
    var last = RoofSign.moment(0, count: 9)
    for i in 1..<(30 * 80) {
      let m = RoofSign.moment(Double(i) / 30, count: 9)
      seen.insert(m.now)
      if m.now != last.now {
        #expect(m.now == last.next)
        #expect(last.turning > 0.97 && m.turning == 0)
        // tuổi của tấm mới chạy liền từ lúc nó bắt đầu lộ ra
        #expect(abs(m.age - (last.turning * RoofSign.turn + 1.0 / 30)) < 0.05)
      }
      last = m
    }
    #expect(seen.count == 9)
  }

  @Test func everySlatEndsFlat() {
    for i in 0..<7 {
      let a = RoofSign.slat(i, of: 7, turning: 0), b = RoofSign.slat(i, of: 7, turning: 1)
      #expect(a.width == 1 && !a.new)
      #expect(abs(b.width - 1) < 1e-9 && b.new)
    }
  }
}

@testable import ASCNDCore
import Foundation
import Testing

/// Bảng trên tường, sàn và thảm (Kiệt 23/12/2026).
struct RoomPanelTests {
  static func room(_ board: StudioScene.Board) -> StudioScene.Options {
    var o = StudioScene.Options()
    o.look = true
    o.board = board
    return o
  }
  static func texts(_ es: [KoaRender.Element]) -> [String] {
    es.flatMap { e -> [String] in
      let own: [String] = if case .string(let s)? = e.props["text"] { [s] } else { [] }
      return own + texts(e.kids)
    }
  }

  /// Mỗi trang có câu giải thích ở cả ba ngôn ngữ, không để người xem đoán con số là gì.
  @Test(arguments: ["vi", "en", "es"]) func everyPageExplainsItsNumber(lang: String) throws {
    let day = LocalDate("2026-12-23")!
    let week = KoaWeek.State(
      weekStart: LocalDate("2026-12-21")!,
      days: (0..<7).map { KoaWeek.Day(date: LocalDate("2026-12-21")!.adding(days: $0), planned: $0 % 2 == 0, rest: false, trained: $0 == 0) },
      target: 4, done: 1)
    let lift = GymStrength.Lift(key: "s", name: "Squat", main: .squat, sessions: 5, best: 118, first: 104, perBodyweight: nil)
    let boards: [StudioScene.Board?] = [
      RoomBoard.today(.planned("Push"), lang: lang), RoomBoard.today(.done(nil), lang: lang), RoomBoard.today(.rest, lang: lang),
      RoomBoard.today(.free, lang: lang), RoomBoard.week(week, today: day, lang: lang), RoomBoard.week(nil, today: day, lang: lang),
      RoomBoard.rankOnly(2, lang: lang), RoomBoard.rank(points: 150, name: "Lifter", caption: "40 Gains", lang: lang), RoomBoard.recordPage(nil, unit: .kg, lang: lang),
      RoomBoard.recordPage(PersonalRecord(exercise: "Bench", kind: .weight, value: 82.5, previous: 80, atWeight: nil), unit: .kg, lang: lang),
      RoomBoard.strengthPage([lift], unit: .kg, lang: lang),
    ]
    for b in boards {
      let b = try #require(b), d = try #require(b.detail)
      #expect(!b.word.isEmpty && !b.value.isEmpty && !d.caption.isEmpty)
      let shown = Self.texts(RoomPanel.tree(Self.room(b)))
      #expect(shown.contains(b.word) && shown.contains(b.value) && shown.contains(d.caption))
    }
  }

  @Test func theWeekMarksTrainedPlannedAndRestDays() throws {
    let start = LocalDate("2026-12-21")!, today = LocalDate("2026-12-23")!
    let days = (0..<7).map { KoaWeek.Day(date: start.adding(days: $0), planned: [0, 1, 4].contains($0), rest: false, trained: $0 == 0) }
    let d = try #require(RoomBoard.week(.init(weekStart: start, days: days, target: 3, done: 1), today: today, lang: "en").detail)
    // thứ Ba có trong lịch nhưng đã qua: không còn là việc phải làm
    #expect(d.days.map(\.mark) == [.trained, .rest, .rest, .rest, .planned, .rest, .rest])
    #expect(d.days.map(\.today) == [false, false, true, false, false, false, false])
    #expect(d.progress == 1.0 / 3)
  }

  /// Mũi tên lên và màu xanh chỉ khi số thật sự tăng.
  @Test func onlyARealGainIsShownAsAGain() {
    let up = PersonalRecord(exercise: "Bench", kind: .weight, value: 82.5, previous: 80, atWeight: nil)
    let first = PersonalRecord(exercise: "Bench", kind: .weight, value: 60, previous: 0, atWeight: nil)
    #expect(RoomBoard.recordPage(up, unit: .kg, lang: "en").detail?.good == true)
    #expect(RoomBoard.recordPage(first, unit: .kg, lang: "en").detail?.good == false)
    let flat = GymStrength.Lift(key: "s", name: "Squat", main: .squat, sessions: 5, best: 100, first: 104, perBodyweight: nil)
    #expect(RoomBoard.strengthPage([flat], unit: .kg, lang: "en")?.detail?.aside == "")
  }

  /// "+2%" has two wide signs: the arrow stands in front of the figure, never on top of it (Kiệt 28/12).
  @Test func theArrowLeavesRoomForTheWideSigns() {
    #expect(RoomPanel.width("+2%", 10) > 21)
    #expect(RoomPanel.width("+12%", 9.4) + 10.8 < 46)
  }

  @Test func switchedOffTheBoardShowsNothing() {
    var b = RoomBoard.today(.rest, lang: "en")
    b.off = true
    #expect(Self.texts(RoomPanel.tree(Self.room(b))).isEmpty)
  }

  /// Bảng treo dưới bậu cửa, trên tai Koa đứng giữa bục (tai bắt đầu ở y ≈ 234), trong khung điện thoại.
  @Test func theBoardHangsClearOfTheSillAndKoasEars() {
    let r = RoomPanel.rect
    #expect(r.y >= 180 && r.y + r.h <= 236)
    #expect(RoomPanel.power.x - 13 > 272, "hộp nút nằm bên phải tai Koa")
  }

  /// Sàn và thảm là hai món riêng: mỗi món chỉ đổi phần của mình, không đụng tường, đồ đạc hay sân khấu.
  @Test func floorAndRugAreSeparateItems() throws {
    let base = Self.room(RoomBoard.today(.rest, lang: "en"))
    let items = MascotShop.decor.filter { RoomGround.spots.contains($0.slot ?? "") }
    #expect(Set(items.map(\.slot)) == ["floor", "rug"])
    for light in [true, false] {
      var plain = base
      plain.light = light
      var seen: Set<[KoaRender.Element]> = [StudioTall.tree(plain, layer: "floor")]
      for it in items {
        var o = plain
        o.decor = MascotShop.decorChoice(equipped: [it.key])
        #expect(it.slot == "floor" ? RoomGround.Floor(rawValue: it.koaId!) != nil : RoomGround.Rug(rawValue: it.koaId!) != nil, "\(it.key)")
        #expect(seen.insert(StudioTall.tree(o, layer: "floor")).inserted, "\(it.key) trông y như mẫu khác")
        for layer in StudioTall.layers where layer.id != "floor" {
          #expect(StudioTall.tree(o, layer: layer.id) == StudioTall.tree(plain, layer: layer.id), "\(it.key) đổi lớp \(layer.id)")
        }
        #expect(StudioScene.tree(o) == StudioScene.tree(plain), "\(it.key) đổi đồ đạc")
        #expect(!MascotShop.conflictingKeys(it.key).contains { !$0.hasPrefix("decor_\(it.slot!)_") })
      }
    }
  }
}

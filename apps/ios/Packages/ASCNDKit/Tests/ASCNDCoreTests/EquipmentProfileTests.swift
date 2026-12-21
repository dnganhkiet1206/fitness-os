import ASCNDCore
import Foundation
import Testing

/// WRK-04 — profile thiết bị lọc cứng ở màn chọn bài: available ≠ preference,
/// tạm thời có hạn tự hết, bài không rõ thiết bị không bị ẩn oan, chưa khai
/// thì không đổi hành vi cũ.

private func ex(_ id: String, _ equipment: String?) -> LibraryExercise {
  LibraryExercise(id: id, userId: nil, name: id, muscleGroup: "chest", equipment: equipment, kind: nil)
}

private let now = EpochMillis(1_800_000_000_000)
private let library = [
  ex("bench", "barbell"), ex("db-press", "dumbbell"), ex("pushup", "bodyweight"),
  ex("fly", "cable"), ex("swing", "kettlebell"), ex("mystery", "other"), ex("blank", nil),
  ex("custom", "sandbag"),
]

@Suite struct EquipmentProfileTests {
  @Test func unsetProfileFiltersNothing() {
    let p = EquipmentProfile()
    #expect(!p.isSetUp)
    #expect(p.visible(library, now: now).map(\.id) == library.map(\.id))
    #expect(p.hidden(library, now: now).isEmpty)
  }

  @Test func availableIsAHardFilterAndUnknownIsNeverHidden() {
    let p = EquipmentProfile(available: [.dumbbell, .bodyweight])
    #expect(p.visible(library, now: now).map(\.id) == ["db-press", "pushup", "mystery", "blank", "custom"])
    #expect(p.hidden(library, now: now).map(\.id) == ["bench", "fly", "swing"])
    #expect(p.missingEquipment(in: library, now: now) == [.barbell, .cable, .kettlebell])
    #expect(p.verdict(equipment: "other", now: now) == .unknownEquipment)
    #expect(p.verdict(equipment: nil, now: now) == .unknownEquipment)
    #expect(p.verdict(equipment: "barbell", now: now) == .unavailable(.barbell))
  }

  @Test func bodyweightIsAlwaysAvailable() {
    // Khai rỗng / quên không tạ: bài không tạ vẫn hiện.
    let p = EquipmentProfile(available: [])
    #expect(p.visible(library, now: now).map(\.id).contains("pushup"))
    #expect(p.effectiveAvailable(now: now) == [.bodyweight])
  }

  @Test func filterOffShowsEverythingButKeepsProfile() {
    var p = EquipmentProfile(available: [.bodyweight])
    p.filterOn = false
    #expect(p.visible(library, now: now).count == library.count)
    #expect(p.hidden(library, now: now).isEmpty)
    #expect(p.available == [.bodyweight])
  }

  @Test func preferenceRanksButNeverHidesOrRescues() {
    // Thích tạ đòn nhưng không có tạ đòn: bench vẫn ẩn (unavailable ≠ preference).
    let p = EquipmentProfile(available: [.dumbbell, .bodyweight, .cable], preferred: [.barbell, .cable])
    let visible = p.visible(library, now: now)
    #expect(!visible.map(\.id).contains("bench"))
    // Thích cáp: fly lên đầu, các bài còn lại giữ thứ tự, không bài nào mất.
    let ranked = p.preferredFirst(visible)
    #expect(ranked.first?.id == "fly")
    #expect(Set(ranked.map(\.id)) == Set(visible.map(\.id)))
    #expect(ranked.count == visible.count)
  }

  @Test func temporaryOverridesThenExpiresBackToNormal() {
    var p = EquipmentProfile(available: Set(Equipment.allCases))
    p.temporary = .init(available: [.bodyweight], until: now + 86_400_000)
    #expect(p.isTemporaryActive(now: now))
    #expect(p.visible(library, now: now).map(\.id) == ["pushup", "mystery", "blank", "custom"])
    // Hết hạn: profile thường trở lại nguyên vẹn, không cần ai tắt.
    let after = now + 86_400_000
    #expect(!p.isTemporaryActive(now: after))
    #expect(p.visible(library, now: after).count == library.count)
    #expect(p.available == Set(Equipment.allCases))
  }

  @Test func temporaryWorksBeforeNormalProfileIsSetUp() {
    var p = EquipmentProfile()
    p.temporary = .init(available: [.dumbbell], until: now + 1000)
    #expect(p.visible(library, now: now).map(\.id) == ["db-press", "pushup", "mystery", "blank", "custom"])
    #expect(p.visible(library, now: now + 1000).count == library.count)
  }

  @Test func seededFromOnboardingPlace() {
    #expect(EquipmentProfile.seeded(place: .gym).available == Set(Equipment.allCases))
    #expect(EquipmentProfile.seeded(place: .dumbbell).available == [.dumbbell, .bodyweight])
    #expect(EquipmentProfile.seeded(place: .bodyweight).available == [.bodyweight])
    // Người tập tạ đơn ở nhà: bài tạ đòn / cáp / máy ẩn, bài không rõ thiết bị vẫn hiện.
    let home = EquipmentProfile.seeded(place: .dumbbell)
    #expect(home.hidden(library, now: now).map(\.id) == ["bench", "fly", "swing"])
  }

  @Test func expandedCanonicalKeys() {
    #expect(Equipment.canonical("kettlebell") == .kettlebell)
    #expect(Equipment.canonical("Kettle Bell") == .kettlebell)
    #expect(Equipment.canonical("band") == .band)
    #expect(Equipment.canonical("resistance band") == .band)
    #expect(Equipment.canonical("medicine ball") == .medicineBall)
    #expect(Equipment.canonical("exercise ball") == .exerciseBall)
    #expect(Equipment.canonical("foam roll") == .foamRoll)
    #expect(Equipment.canonical("foam roller") == .foamRoll)
    #expect(Equipment.canonical("ez bar") == .ezBar)
    #expect(Equipment.canonical("ez-bar") == .ezBar)
    // Vẫn khớp nguyên chữ, `other` vẫn không canonical.
    #expect(Equipment.canonical("band pull apart") == nil)
    #expect(Equipment.canonical("other") == nil)
    #expect(Equipment.allCases.count == 11)
    #expect(Equipment.label("ez bar", .vi) == "Đòn EZ")
    #expect(Equipment.label("band", .es) == "Banda elástica")
    #expect(Equipment.matchKey("kettlebell") == "kettlebell")
  }

  @Test func codableRoundTripToleratesUnknownKeys() throws {
    var p = EquipmentProfile(available: [.dumbbell], preferred: [.cable], filterOn: false)
    p.temporary = .init(available: [.band], until: now + 5000)
    let data = try JSONEncoder().encode(p)
    #expect(try JSONDecoder().decode(EquipmentProfile.self, from: data) == p)
    // Khoá của bản mới hơn: bỏ khoá lạ, giữ phần còn lại.
    let future = Data(#"{"available":["dumbbell","sauna"],"preferred":[],"filterOn":true}"#.utf8)
    #expect(try JSONDecoder().decode(EquipmentProfile.self, from: future).available == [.dumbbell])
  }
}

private final class MemoryStore: EquipmentProfileStore, @unchecked Sendable {
  var data: [String: Data] = [:]
  func load(userId: String) -> Data? { data[userId] }
  func save(userId: String, _ data: Data) { self.data[userId] = data }
}

private struct FixedClock: WallClock {
  let date: Date
  func now() -> Date { date }
}

@MainActor
@Suite struct EquipmentProfileBookTests {
  @Test func persistsPerAccountAndSeedsOnlyWhenUnset() {
    let store = MemoryStore()
    let clock = FixedClock(date: now.date)
    let book = EquipmentProfileBook(userId: "U1", store: store, clock: clock)
    #expect(!book.profile.isSetUp)
    book.seedIfUnset(place: .dumbbell)
    #expect(book.profile.available == [.dumbbell, .bodyweight])
    // Gieo lại không đè lựa chọn đã có.
    book.seedIfUnset(place: .gym)
    #expect(book.profile.available == [.dumbbell, .bodyweight])
    // Đọc lại từ kho: cùng profile, theo tài khoản.
    let reopened = EquipmentProfileBook(userId: "u1", store: store, clock: clock)
    #expect(reopened.profile == book.profile)
    #expect(!EquipmentProfileBook(userId: "u2", store: store, clock: clock).profile.isSetUp)
  }

  @Test func temporaryAndTogglePersist() {
    let store = MemoryStore()
    let book = EquipmentProfileBook(userId: "u1", store: store, clock: FixedClock(date: now.date))
    book.setAvailable([.barbell, .dumbbell])
    book.setTemporary(available: [.bodyweight], until: now + 86_400_000)
    #expect(book.profile.isTemporaryActive(now: book.now))
    #expect(book.profile.available == [.barbell, .dumbbell, .bodyweight])
    book.clearTemporary()
    #expect(book.profile.temporary == nil)
    book.setFilterOn(false)
    #expect(!book.profile.filterOn)
    // Khai lại thiết bị là bật lọc lại.
    book.setAvailable([.cable])
    #expect(book.profile.filterOn)
    #expect(book.profile.available == [.cable, .bodyweight])
  }
}

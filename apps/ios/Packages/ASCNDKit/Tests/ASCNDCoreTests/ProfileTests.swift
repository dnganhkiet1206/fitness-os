import ASCNDCore
import Foundation
import Testing

/// Hồ sơ (#425) — `useProfile` + `app/edit-profile.tsx` @ fac9ac2.

private let today = LocalDate("2026-10-05")!

private let storedRow: JSONValue = .object([
  "user_id": .string("U1"), "name": .string("Kiệt"), "dob": .string("1995-06-15"), "sex": .string("male"),
  "activity_level": .string("high"), "training_level": .string("advanced"), "dietary_preference": .null,
  "height_cm": .number(176), "weight_kg": .string("78.5"), "goal": .string("cut"),
  "tdee_target_kcal": .number(2300), "macro_protein_g": .null, "water_target_ml": .number(2700),
  "units_weight": .string("lbs"), "units_height": .null, "sleep_target_bedtime": .string("22:30:00"),
  "allergies": .array([.string("Sữa"), .string("Peanuts"), .string("Mango")]),
  "disliked_foods": .array([.string("okra"), .string("liver")]), "onboarding_completed": .bool(true),
])

struct ProfileModelTests {
  /// Câu báo cận nói theo đơn vị đang gõ, và gõ đúng hai đầu cận thì được nhận (22/12).
  /// Mục tiêu gõ nhầm thì không lưu được; trống và 0 là chưa đặt.
  @Test func typingSlipsInTargetsAreRefused() {
    var f = ProfileForm()
    f.tdeeTargetKcal = "2200"
    f.waterTargetMl = "2500"
    f.sleepTargetHours = "7.5"
    f.macroFiberG = "0"
    #expect(f.badTargets.isEmpty && f.updateRow() != nil)
    f.tdeeTargetKcal = "22000"
    f.waterTargetMl = "25000"
    f.sleepTargetHours = "80"
    #expect(f.badTargets == [.kcal, .water, .sleep])
    f.macroProteinG = "-5"
    #expect(f.badTargets.contains(.protein))
    #expect(f.updateRow() == nil)
  }

  @Test func boundsSpeakTheTypedUnit() throws {
    for (field, unit, lo, hi) in [
      (ProfileEntry.Field.height, "cm", 100, 250), (.height, "in", 40, 98), (.weight, "kg", 20, 400), (.weight, "lbs", 45, 881),
    ] {
      let b = ProfileEntry.boundsText(field, unit: unit)
      #expect(b.min == lo && b.max == hi && b.unit == unit)
      let range = field == .height ? FitnessCalc.heightBounds : FitnessCalc.weightBounds
      for end in [b.min, b.max] {
        let metric = try #require(Double(ProfileEntry.metric(field, display: String(end), unit: unit)))
        #expect(range.contains(metric), "\(end) \(unit)")
      }
    }
  }

  /// Đọc khoan dung (số dạng chuỗi), cột null là nil — không có số bịa.
  @Test func rowDecodes() throws {
    let p = try #require(Profile(row: storedRow))
    #expect(p.userId == "u1" && p.weightKg == 78.5 && p.heightCm == 176 && p.macroProteinG == nil)
    #expect(p.dob == LocalDate("1995-06-15") && p.unitsHeight == nil && p.onboardingCompleted == true)
    #expect(Profile(row: .object(["name": .string("x")])) == nil, "không có user_id")
  }

  /// Form mở trên hồ sơ: mặc định của RN chỉ cho cột trống; số trống là ô
  /// trống; giờ cắt về HH:MM; dị ứng nhãn Việt về khoá.
  @Test func formSeedsFromProfile() throws {
    let f = ProfileForm(try #require(Profile(row: storedRow)))
    #expect(f.weightKg == "78.5" && f.heightCm == "176" && f.macroProteinG == "")
    #expect(f.dietaryPreference == "omnivore" && f.unitsHeight == "cm" && f.unitsWeight == "lbs")
    #expect(f.sleepTargetBedtime == "22:30" && f.sleepTargetWaketime == "07:00")
    #expect(f.allergies == ["Dairy", "Peanuts", "Mango"])
    #expect(f.dislikes == "okra, liver")
  }

  /// Chiều cao / cân nặng: trống ghi null, sai dạng / ngoài cận khoá nút Lưu.
  @Test func statsBlankOrValidOrRefused() {
    var f = ProfileForm()
    #expect(!f.statsBad && f.updateRow()?["height_cm"] == .null && f.updateRow()?["weight_kg"] == .null)
    for bad in ["17", "251", "1e2", "17O", "-170"] {
      f.heightCm = bad
      #expect(f.statsBad && f.updateRow() == nil, "\(bad)")
    }
    f.heightCm = " 182.5 "
    f.weightKg = "401"
    #expect(f.statsBad)
    f.weightKg = "80"
    #expect(f.updateRow()?["height_cm"]?.doubleValue == 182.5 && f.updateRow()?["weight_kg"]?.doubleValue == 80)
  }

  /// Mục tiêu theo `Number(x) || null`: trống / 0 / chữ → null.
  @Test func targetsWriteNumberOrNull() throws {
    var f = ProfileForm()
    f.tdeeTargetKcal = "2400"
    f.macroProteinG = "0"
    f.macroCarbsG = "abc"
    f.macroFatG = " 70 "
    let row = try #require(f.updateRow())
    #expect(row["tdee_target_kcal"]?.doubleValue == 2400 && row["macro_fat_g"]?.doubleValue == 70)
    #expect(row["macro_protein_g"] == .null && row["macro_carbs_g"] == .null && row["water_target_ml"] == .null)
    #expect(row["dob"] == .null && row["sleep_target_bedtime_set"]?.boolValue == true)
    #expect(row["dob_confirmed"]?.boolValue == false)
    #expect(row["user_id"] == nil, "update theo eq('user_id'), không ghi user_id")
  }

  /// `Number(x) || null` đúng như JS, kể cả các dạng `Double(_:)` của Swift
  /// đọc khác. Cột phải: giá trị của chính node —
  /// `node -e 'console.log(Number(x) || null)'` (`±Infinity` → `null` khi
  /// `JSON.stringify` gửi đi).
  @Test func numberOrNullMatchesJavaScript() throws {
    let table: [(String, Double?)] = [
      ("", nil), ("  ", nil), ("0", nil), ("-0", nil), ("12", 12), ("+12", 12), (" 12.5 ", 12.5), ("1e3", 1000),
      ("1E-2", 0.01), (".5", 0.5), ("5.", 5), ("-.5", -0.5), ("0x1A", 26), ("0X1a", 26), ("-0x10", nil),
      ("0b101", 5), ("0o17", 15), ("0x", nil), ("0b2", nil), ("Infinity", nil), ("-Infinity", nil),
      ("infinity", nil), ("inf", nil), ("nan", nil), ("NaN", nil), ("1_000", nil), ("12abc", nil),
      ("\u{FEFF}42", 42), ("42\u{85}", nil), ("\u{A0}42\u{3000}", 42), ("1e400", nil), ("0.0", nil),
      ("00012", 12), ("1.2.3", nil), ("+-1", nil), ("٤٢", nil), ("１２", nil),
    ]
    for (text, js) in table {
      var f = ProfileForm()
      f.tdeeTargetKcal = text
      if let js, js < 0 {
        #expect(f.badTargets == [.kcal] && f.updateRow() == nil, "đọc ra số âm: mục tiêu ngoài cận")
        continue
      }
      let row = try #require(f.updateRow())
      #expect(row["tdee_target_kcal"] == js.map(JSONValue.number) ?? .null, "Number(\(text.debugDescription)) || null")
    }
  }

  /// Ô số đo: "trống" theo `trim()` của JS — BOM là trống, NEL thì không.
  @Test func statBlankUsesJavaScriptTrim() {
    var f = ProfileForm()
    f.heightCm = "\u{FEFF} "
    f.weightKg = "\u{85}"
    #expect(f.height == .blank)
    #expect(f.weight == .outOfRange)
  }

  /// "Tính lại": thiếu số đo thì từ chối và nói đúng ô thiếu, không đụng mục
  /// tiêu đang có (từng ra 2539 kcal cho một hồ sơ trống).
  @Test func recalcRefusesWithoutStats() {
    var f = ProfileForm()
    f.tdeeTargetKcal = "2100"
    #expect(f.recalcTargets(today: today) == [.heightCm, .weightKg, .dob])
    #expect(f.tdeeTargetKcal == "2100")
    f.heightCm = "176"
    f.weightKg = "78"
    f.dob = "1995-06-15"
    f.goal = "cut"
    #expect(f.recalcTargets(today: today).isEmpty)
    let plan = FitnessCalc.planFromEntry(
      heightText: "176", weightText: "78", dob: LocalDate("1995-06-15"), sex: .male, goal: "cut",
      activityLevel: "moderate", today: today
    ).plan
    #expect(f.tdeeTargetKcal == plan.map { String($0.targetKcal) } && f.waterTargetMl == plan.map { String($0.waterMl) })
  }

  /// Sửa thông tin cũng theo luật tuổi: không đổi được thành dưới 16, 16–17 không có mức ăn thiếu.
  @Test func ageRulesApplyWhenEditing() {
    let old = LocalDate("1996-01-02")!
    let teen = LocalDate("2009-01-02")!
    let child = LocalDate("2016-01-02")!
    var f = ProfileForm()
    #expect(!f.dobTooYoung(saved: nil, today: today), "để trống là hợp lệ")
    f.dob = child.description
    #expect(f.dobTooYoung(saved: old, today: today) && !f.dobTooYoung(saved: child, today: today))
    f.dob = teen.description
    #expect(!f.dobTooYoung(saved: old, today: today))
    f.heightCm = "170"
    f.weightKg = "70"
    f.goal = "cut"
    #expect(f.recalcTargets(today: today).isEmpty)
    let cut = f.tdeeTargetKcal
    f.goal = "maintain"
    #expect(f.recalcTargets(today: today).isEmpty && f.tdeeTargetKcal == cut)
  }

  @Test func dislikesAndAllergies() {
    #expect(FoodPreferences.parseDislikes(" okra, ,liver ,") == ["okra", "liver"])
    // `s.trim()` của JS: BOM / NBSP bỏ, NEL giữ (node: ["cà tím", "\u0085x"]).
    #expect(FoodPreferences.parseDislikes("\u{FEFF}cà tím\u{A0},\u{85}x") == ["cà tím", "\u{85}x"])
    #expect(FoodPreferences.canonicalAllergy("hải sản") == "Shellfish")
    #expect(FoodPreferences.canonicalAllergy("Kiwi") == "Kiwi")
  }

  @Test func units() {
    #expect(Units.displayWeight(80, unit: "lbs") == 176.4)
    #expect(Units.displayWeight(80, unit: "kg") == 80)
    #expect(abs(Units.weightToKg(176.4, unit: "lbs") - 80.01) < 0.01)
    #expect(Units.displayHeight(180, unit: "in") == 70.9)
    #expect(Units.heightToCm(70, unit: "in") == 177.8)
  }
}

private actor Source: ProfileSource {
  var row: JSONValue?
  var down = false
  init(_ r: JSONValue?) { row = r }
  func setDown(_ d: Bool) { down = d }
  func profile(userId: String) async throws -> JSONValue? {
    if down { throw URLError(.notConnectedToInternet) }
    return row
  }
}
private actor Writer: ProfileWriter {
  var rows: [JSONValue] = []
  var fail: (any Error)?
  func setFail(_ e: (any Error)?) { fail = e }
  func update(userId: String, row: JSONValue) async throws {
    if let f = fail { throw f }
    rows.append(row)
  }
}
private actor Cache: ProfileCache {
  var store: [String: Profile] = [:]
  func load(userId: String) async throws -> Profile? { store[userId] }
  func save(userId: String, _ profile: Profile) async throws { store[userId] = profile }
}

/// Nguồn hồ sơ giữ câu trả lời tới khi test thả.
private actor GatedSource: ProfileSource {
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private(set) var calls = 0
  func profile(userId: String) async throws -> JSONValue? {
    calls += 1
    await withCheckedContinuation { waiters.append($0) }
    return storedRow
  }
  func releaseAll() {
    waiters.forEach { $0.resume() }
    waiters = []
  }
}

@MainActor
struct ProfileBookTests {
  /// Busy-probe (#527 A-NEXT 2): đếm lượt đọc đang bay; hai lượt chồng nhau
  /// thì lượt xong trước không hạ cờ của lượt kia.
  @Test func refreshIsCountedForTheBusyProbe() async {
    let source = GatedSource()
    let book = ProfileBook(userId: "u1", source: source, writer: Writer(), cache: Cache())
    #expect(!book.isRefreshing)
    let a = Task { await book.refresh() }
    let b = Task { await book.refresh() }
    while await source.calls < 2 { await Task.yield() }
    #expect(book.isRefreshing)
    await source.releaseAll()
    await a.value
    await b.value
    #expect(!book.isRefreshing)
    #expect(book.profile?.weightKg == 78.5)
  }

  @Test func loadsAndCachesPerUser() async throws {
    let source = Source(storedRow)
    let cache = Cache()
    let book = ProfileBook(userId: "u1", source: source, writer: Writer(), cache: cache)
    await book.load()
    #expect(book.profile?.weightKg == 78.5)
    await source.setDown(true)
    let again = ProfileBook(userId: "u1", source: source, writer: Writer(), cache: cache)
    await again.load()
    #expect(again.profile?.weightKg == 78.5 && again.failure == .offline)
    let other = ProfileBook(userId: "u2", source: source, writer: Writer(), cache: cache)
    await other.load()
    #expect(other.profile == nil, "người khác không thấy hồ sơ trên máy")
  }

  /// Hàng của người khác (RLS hỏng) không thành hồ sơ của mình.
  @Test func foreignRowIsIgnored() async {
    let book = ProfileBook(userId: "u2", source: Source(storedRow), writer: Writer(), cache: Cache())
    await book.load()
    #expect(book.profile == nil)
  }

  /// Lưu: đúng hàng của form; hồ sơ trên máy theo ngay.
  @Test func saveUpdatesTheLocalProfile() async throws {
    let writer = Writer()
    let book = ProfileBook(userId: "u1", source: Source(storedRow), writer: writer, cache: Cache())
    await book.load()
    var f = book.makeForm()
    f.weightKg = "80"
    f.goal = "bulk"
    try await book.save(f)
    #expect(await writer.rows.count == 1)
    #expect(book.profile?.weightKg == 80 && book.profile?.goal == "bulk" && book.profile?.onboardingCompleted == true)
  }

  /// Gộp tên: chỉ cột `name`; trống / không đổi → không ghi.
  @Test func saveNameWritesOnlyTheName() async throws {
    let writer = Writer()
    let book = ProfileBook(userId: "u1", source: Source(storedRow), writer: writer, cache: Cache())
    await book.load()
    try await book.saveName("  Đặng Anh Kiệt ")
    #expect(await writer.rows == [.object(["name": .string("Đặng Anh Kiệt")])])
    #expect(book.profile?.name == "Đặng Anh Kiệt" && book.profile?.weightKg == 78.5)
    try await book.saveName("Đặng Anh Kiệt")
    try await book.saveName("   ")
    #expect(await writer.rows.count == 1)
  }

  @Test func saveFailuresAreNamed() async {
    let writer = Writer()
    let book = ProfileBook(userId: "u1", source: Source(storedRow), writer: writer, cache: Cache())
    await book.load()
    var bad = book.makeForm()
    bad.heightCm = "17"
    await #expect(throws: ProfileSaveFailure.invalidStats) { try await book.save(bad) }
    await writer.setFail(ProfileSaveFailure.nothingWritten)
    await #expect(throws: ProfileSaveFailure.nothingWritten) { try await book.save(book.makeForm()) }
    await writer.setFail(URLError(.notConnectedToInternet))
    await #expect(throws: ProfileSaveFailure.offline) { try await book.save(book.makeForm()) }
    #expect(book.profile?.weightKg == 78.5, "lưu hỏng không đổi hồ sơ trên máy")
  }
}

public import Foundation

/// Workout builder draft — pure part; writing is `PlanEditor.create`.
///
/// Bản nháp của builder buổi tập (#527 Phase 2) — phần thuần của
/// `app/workout-builder.tsx` @ fac9ac2. Ghi là việc của `PlanEditor.create`.
///
/// RN behavior (giữ nguyên):
/// - chạm một bài trong thư viện là thêm / bỏ nó (`toggle`), mặc định 3 × 10,
///   0 kg, RPE 7, nghỉ 90 giây (`DEFAULTS`);
/// - loại buổi GỢI Ý từ nhóm cơ đã chọn (`inferType`), người dùng chọn đè được;
/// - tên GỢI Ý từ hai nhóm cơ nhiều bài nhất ("Ngực & Tay sau"), bốn nhóm trở
///   lên là "Toàn thân"; gõ tên thì tên gõ thắng, để trống thì tên gợi ý;
/// - tổng số set và số phút ước tính (`estimatedMinutes`, `prescription.ts:86`).
public struct TemplateDraft: Sendable, Hashable {
  /// `TYPES` (`workout-builder.tsx:52`), đúng chuỗi lưu ở `workout_templates.type`.
  public enum Kind: String, Sendable, Hashable, CaseIterable {
    case push, pull, legs, upper, lower
    case fullBody = "full_body"
    case strength, hypertrophy, cardio, custom
  }

  /// Dạng tên gợi ý (`suggestedName`, `:345`); chữ là việc của màn.
  public enum NameShape: Sendable, Hashable {
    /// Chưa chọn bài nào: không gợi ý.
    case none
    /// Có bài nhưng không bài nào có nhóm cơ: tiêu đề builder (`nWbTitle`).
    case title
    /// Bốn nhóm trở lên (`nWbTypeFullBody`).
    case fullBody
    case one(MuscleGroup)
    case two(MuscleGroup, MuscleGroup)
  }

  /// `DEFAULTS` (`:150`).
  public static let defaultSets = 3
  public static let defaultReps = 10
  public static let defaultRpe = 7
  public static let defaultRest = 90

  public private(set) var items: [TemplateExercise] = []
  /// Tên người dùng gõ; chỉ dùng khi `nameTouched`.
  public var name = ""
  public var nameTouched = false
  /// Loại người dùng chọn; `nil` = theo gợi ý.
  public var pickedType: Kind?

  public init(items: [TemplateExercise] = []) {
    self.items = items
  }

  /// A draft of a saved template, to edit it. A type the builder has no chip for (`community`) leaves `pickedType` empty.
  ///
  /// Bản nháp để sửa một buổi đã lưu.
  public init(editing t: WorkoutTemplate) {
    items = t.exercises
    name = t.name
    nameTouched = true
    pickedType = t.type.flatMap(Kind.init(rawValue:))
  }

  // MARK: - Sửa

  /// `toggle` (`:376`): có rồi thì bỏ, chưa có thì thêm cuối với mặc định.
  public mutating func toggle(id: String, name: String) {
    if items.contains(where: { $0.exerciseId == id }) {
      items.removeAll { $0.exerciseId == id }
    } else {
      items.append(TemplateExercise(
        exerciseId: id, exerciseName: name, sets: Self.defaultSets, reps: Self.defaultReps, weightKg: 0,
        rpe: Self.defaultRpe, restSeconds: Self.defaultRest))
    }
  }

  public func contains(_ id: String) -> Bool { items.contains { $0.exerciseId == id } }

  /// `patch` (`:390`): đổi các số của một bài; trường `nil` giữ nguyên.
  public mutating func patch(
    _ index: Int, sets: Int? = nil, reps: Int? = nil, weightKg: Double? = nil, rpe: Int? = nil, restSeconds: Int? = nil,
    warmupSets: Int? = nil
  ) {
    guard items.indices.contains(index) else { return }
    let e = items[index]
    items[index] = TemplateExercise(
      exerciseId: e.exerciseId, exerciseName: e.exerciseName, sets: sets ?? e.sets, reps: reps ?? e.reps,
      weightKg: weightKg ?? e.weightKg, rpe: rpe ?? e.rpe, restSeconds: restSeconds ?? e.restSeconds,
      warmupSets: warmupSets ?? e.warmupSets)
  }

  /// `move` (`:394`): ngoài danh sách thì không làm gì.
  public mutating func move(from: Int, to: Int) {
    guard items.indices.contains(from), items.indices.contains(to) else { return }
    let moved = items.remove(at: from)
    items.insert(moved, at: to)
  }

  /// Kéo thả trong danh sách (`List.onMove`, 19/10).
  public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
    // `Array.move(fromOffsets:)` là của SwiftUI; Core tự làm cùng phép ấy.
    let moving = source.filter { items.indices.contains($0) }.map { items[$0] }
    let before = source.filter { $0 < destination }.count
    var rest = items.enumerated().filter { !source.contains($0.offset) }.map(\.element)
    rest.insert(contentsOf: moving, at: min(rest.count, max(0, destination - before)))
    items = rest
  }

  public mutating func remove(at index: Int) {
    guard items.indices.contains(index) else { return }
    items.remove(at: index)
  }

  // MARK: - Đọc

  /// Nhóm cơ xếp theo số bài, nhiều trước; bằng nhau thì nhóm gặp trước
  /// đứng trước (`groupCounts` theo thứ tự chèn của `Map`, `sort` ổn định).
  /// - Parameter muscleGroup: `muscle_group` của bài theo id (thư viện).
  public func ranking(muscleGroup: (String) -> String?) -> [MuscleGroup] {
    Self.ranking(items.map { $0.exerciseId.flatMap(muscleGroup) })
  }

  public static func ranking(_ muscleGroups: [String?]) -> [MuscleGroup] {
    var order: [MuscleGroup] = []
    var counts: [MuscleGroup: Int] = [:]
    for g in muscleGroups {
      for k in MuscleGroup.keys(for: g) {
        if counts[k] == nil { order.append(k) }
        counts[k, default: 0] += 1
      }
    }
    return order.enumerated()
      .sorted { a, b in
        let ca = counts[a.element] ?? 0, cb = counts[b.element] ?? 0
        return ca != cb ? ca > cb : a.offset < b.offset
      }
      .map(\.element)
  }

  public static func nameShape(itemCount: Int, ranked: [MuscleGroup]) -> NameShape {
    guard itemCount > 0 else { return .none }
    switch ranked.count {
    case 0: return .title
    case 1: return .one(ranked[0])
    case 2, 3: return .two(ranked[0], ranked[1])
    default: return .fullBody
    }
  }

  /// `inferType` (`:179`).
  public static func inferType(_ groups: Set<MuscleGroup>) -> Kind {
    let push: Set<MuscleGroup> = [.chest, .shoulders, .triceps]
    let pull: Set<MuscleGroup> = [.back, .biceps]
    let lower: Set<MuscleGroup> = [.legs, .glutes, .calves]
    if groups.isEmpty { return .custom }
    if groups.isSubset(of: [.cardio]) { return .cardio }
    if groups.isSubset(of: [.abs]) { return .custom }
    if groups.isSubset(of: push) { return .push }
    if groups.isSubset(of: pull) { return .pull }
    if groups.isSubset(of: lower) { return .legs }
    if groups.isSubset(of: lower.union([.abs])) { return .lower }
    if groups.isSubset(of: push.union(pull).union([.abs])) { return .upper }
    return .fullBody
  }

  /// Loại sẽ lưu: chọn tay thắng gợi ý (`tType`, `:341`).
  public func type(ranked: [MuscleGroup]) -> Kind {
    pickedType ?? Self.inferType(Set(ranked))
  }

  public var totalSets: Int { items.reduce(0) { $0 + $1.sets } }

  /// `estimatedMinutes` (`prescription.ts:86`): mỗi set = reps × 3 giây + nghỉ;
  /// làm tròn phút, tối thiểu 1.
  public static func estimatedMinutes(_ items: [(sets: Int?, reps: Int?, restSeconds: Int?)]) -> Int {
    let seconds = items.reduce(0) { s, it in
      s + (it.sets ?? 0) * ((it.reps ?? 0) * 3 + (it.restSeconds ?? defaultRest))
    }
    let minutes = (Double(seconds) / 60 + 0.5).rounded(.down)
    return max(1, Int(minutes))
  }

  public var estimatedMinutes: Int {
    Self.estimatedMinutes(items.map { ($0.sets, $0.reps, $0.restSeconds) })
  }

  /// `visible` (`:302`): nhóm đang chọn và chữ tìm (không phân biệt hoa
  /// thường); không cắt số lượng. Có chữ tìm thì xếp theo độ khớp (18/10).
  /// 15/11: `usage` (số buổi đã tập) và `favorites` (id có sao) đưa bài quen
  /// thuộc lên trước — khi tìm (`ExerciseSearch.rank`) và khi chưa gõ
  /// (`personalFirst` khi `personal` bật; tắt thì giữ thứ tự server như RN).
  public static func visible(
    _ library: [LibraryExercise], group: MuscleGroup?, search: String, usage: [String: Int] = [:],
    favorites: Set<String> = [], personal: Bool = false
  ) -> [LibraryExercise] {
    let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let inGroup = library.filter { e in group.map { e.muscles.contains($0) } ?? true }
    guard !q.isEmpty else {
      return personal ? ExerciseSearch.personalFirst(inGroup, usage: usage, favorites: favorites) : inGroup
    }
    return ExerciseSearch.rank(inGroup, query: q, usage: usage, favorites: favorites)
  }

  /// Nút ± của ô tạ (`workout-set-sheet.tsx:163`): bước 2.5 kg / 5 lb, kẹp
  /// [0, 500 kg] / [0, 1100 lb] theo SỐ ĐANG HIỆN (`displayWeight`), lưu lại
  /// kg 2 chữ số lẻ (`tidy(weightToKg(n))`) — bước 2.5 không trôi thành
  /// 82.50000000000001.
  public static func stepLoad(_ kg: Double, unit: WeightUnit, up: Bool) -> Double {
    let step = unit == .kg ? 2.5 : 5
    let maxShown = unit == .kg ? 500.0 : 1100
    let shown = unit.display(kg)
    let next = min(maxShown, max(0, shown + (up ? step : -step)))
    return (unit.toKg(next) * 100 + 0.5).rounded(.down) / 100
  }

  /// Ô tìm của danh sách buổi tập (`templates.tsx:57`): tên hoặc loại chứa
  /// chữ tìm; mới trước (`newestFirst`).
  public static func listed(_ templates: [WorkoutTemplate], search: String) -> [WorkoutTemplate] {
    let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return templates.sorted(by: WorkoutTemplate.newestFirst).filter {
      q.isEmpty || $0.name.lowercased().contains(q) || ($0.type ?? "").lowercased().contains(q)
    }
  }

  // MARK: - Chống trùng (Kiệt 14/12)

  /// What saving would duplicate: a template with the same exercises (in the same order), or one
  /// with the same name (accents, case and spacing ignored).
  ///
  /// Lưu sẽ trùng gì: buổi có đúng các bài này (cùng thứ tự), hay buổi cùng tên (bỏ dấu, hoa
  /// thường, khoảng trắng).
  public enum Duplicate: Sendable, Hashable {
    /// Cùng các bài (tên có thể khác).
    case sameExercises(WorkoutTemplate)
    /// Cùng tên, bài khác — `free` là tên còn trống gợi ý ("Tập ngực 2").
    case sameName(WorkoutTemplate, free: String)
  }

  public static func nameKey(_ name: String) -> String { FoodSearch.nameKey(name) }

  /// Bài của buổi so theo id thư viện, thiếu id thì theo tên.
  public static func exerciseKeys(_ list: [TemplateExercise]) -> [String] {
    list.map { $0.exerciseId?.lowercased() ?? "n:" + PersonalRecords.exerciseKey($0.exerciseName) }
  }

  public static func duplicate(
    name: String, exercises: [TemplateExercise], in templates: [WorkoutTemplate]
  ) -> Duplicate? {
    let keys = exerciseKeys(exercises)
    if !keys.isEmpty, let same = templates.first(where: { exerciseKeys($0.exercises) == keys }) {
      return .sameExercises(same)
    }
    let key = nameKey(shownPart(name).head)
    guard !key.isEmpty, let same = templates.first(where: { nameKey(shownPart($0.name).head) == key }) else { return nil }
    return .sameName(same, free: freeName(name, in: templates))
  }

  /// The name a template is saved under: the wanted one, or the next free number when it is taken. A name that already
  /// carries such a number counts on from it instead of gaining a second one.
  ///
  /// "Tập ngực" đã có → "Tập ngực 2", rồi "Tập ngực 3"… "Tập ngực 2" trùng thì cũng thành "Tập ngực 3", không thành
  /// "Tập ngực 2 2". Số là một phần của tên ("Ngày 1", không có buổi "Ngày") thì giữ nguyên rồi mới thêm số.
  ///
  /// Danh sách chỉ hiện phần trước " — " (`WorkoutHistoryView.shortName`), nên so trùng và thêm số ở phần ấy:
  /// "Full Body B — Lưng" → "Full Body B 2 — Lưng".
  public static func freeName(_ name: String, in templates: [WorkoutTemplate]) -> String {
    let (head, tail) = shownPart(name)
    let taken = Set(templates.map { nameKey(shownPart($0.name).head) })
    guard taken.contains(nameKey(head)) else { return head + tail }
    var (base, n) = (head, 2)
    if let space = head.lastIndex(of: " "), let number = Int(head[head.index(after: space)...]), (2..<1000).contains(number) {
      let stem = head[..<space].trimmingCharacters(in: .whitespaces)
      if taken.contains(nameKey(stem)) { (base, n) = (stem, number + 1) }
    }
    while taken.contains(nameKey("\(base) \(n)")) { n += 1 }
    return "\(base) \(n)\(tail)"
  }

  /// Phần tên danh sách hiện, và phần còn lại (gồm cả " — ").
  private static func shownPart(_ name: String) -> (head: String, tail: String) {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let dash = name.range(of: " — ") else { return (name, "") }
    let head = name[..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
    return head.isEmpty ? (name, "") : (head, String(name[dash.lowerBound...]))
  }

  /// Tên sẽ lưu (`shownName.trim() || suggestedName`, `:454`).
  public func finalName(suggested: String) -> String {
    let shown = (nameTouched ? name : suggested).trimmingCharacters(in: .whitespacesAndNewlines)
    return shown.isEmpty ? suggested : shown
  }
}

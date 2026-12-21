public import Foundation
public import Observation

/// The equipment a user actually has, as a hard filter for exercise pickers (WRK-04).
///
/// Thiết bị người dùng THẬT SỰ có — điều kiện cứng của mọi gợi ý chọn bài
/// (thư viện, builder, thêm bài trong buổi, và substitution sau này), không
/// còn chỉ là nhãn hiển thị trên thẻ bài.
///
/// Ba khái niệm tách bạch, không trộn:
/// - **available** (`available`): có thiết bị này. Bài cần thiết bị ngoài tập
///   này bị ẨN khỏi màn chọn bài, kèm giải thích + một chạm xem tất cả.
/// - **preference** (`preferred`): thích dùng hơn — chỉ đẩy bài lên trước khi
///   chưa tìm kiếm, KHÔNG bao giờ ẩn bài khác và KHÔNG cứu được bài cần thiết
///   bị không có (unavailable ≠ preference).
/// - **temporary** (`temporary`): đi du lịch / khách sạn / phòng lạ — một tập
///   thiết bị tạm thời có hạn, hết hạn tự quay về profile thường, không sửa
///   profile thường.
///
/// Luật không phá vỡ:
/// - Chưa khai (`available == nil`) = không lọc gì cả. Người dùng cũ không bị
///   đổi hành vi cho tới khi tự khai (hoặc onboarding gieo từ nơi tập).
/// - Bài không khai thiết bị, hoặc thiết bị không nhận ra (`other`, chữ tự do)
///   KHÔNG bao giờ bị ẩn — ẩn oan tệ hơn hiện thừa; nhãn gốc vẫn hiện trên thẻ.
/// - `bodyweight` luôn có: cơ thể luôn mang theo được, không ai "không có"
///   nó. Tập hiệu dụng luôn gộp `.bodyweight` dù đã lưu thế nào.
/// - Profile chỉ lọc danh sách ỨNG VIÊN chọn bài. Kế hoạch / mẫu buổi / buổi
///   đang tập đã có không bao giờ bị sửa hay ẩn vì profile đổi.
public struct EquipmentProfile: Sendable, Hashable, Codable {
  /// A temporary equipment set (travel / hotel) that expires on its own.
  ///
  /// Tập thiết bị tạm thời, tự hết hạn — hết hạn là profile thường trở lại
  /// nguyên vẹn, người dùng không phải nhớ tắt.
  public struct Temporary: Sendable, Hashable, Codable {
    public var available: Set<Equipment>
    public var until: EpochMillis

    public init(available: Set<Equipment>, until: EpochMillis) {
      self.available = available
      self.until = until
    }

    private enum CodingKeys: String, CodingKey { case available, until }

    public init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      // Khoá lạ (bản mới hơn ghi, tệp hỏng) bỏ qua từng khoá, không hỏng cả profile.
      available = Set((try c.decodeIfPresent([String].self, forKey: .available) ?? [])
        .compactMap { Equipment.canonical($0) })
      until = try c.decode(EpochMillis.self, forKey: .until)
    }

    public func encode(to encoder: any Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode(available.map(\.rawValue).sorted(), forKey: .available)
      try c.encode(until, forKey: .until)
    }
  }

  /// Thiết bị có thường ngày; `nil` = chưa khai (không lọc).
  public var available: Set<Equipment>?
  /// Thiết bị thích dùng hơn — chỉ xếp hạng, không ẩn bài nào.
  public var preferred: Set<Equipment>
  /// Lọc đang bật. Tắt là xem tất cả (một chạm trên chip), profile giữ nguyên.
  public var filterOn: Bool
  /// Chế độ tạm thời đang đặt (có thể đã hết hạn — `effectiveAvailable` tự bỏ).
  public var temporary: Temporary?

  public init(
    available: Set<Equipment>? = nil, preferred: Set<Equipment> = [], filterOn: Bool = true,
    temporary: Temporary? = nil
  ) {
    self.available = available
    self.preferred = preferred
    self.filterOn = filterOn
    self.temporary = temporary
  }

  private enum CodingKeys: String, CodingKey { case available, preferred, filterOn, temporary }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    available = try c.decodeIfPresent([String].self, forKey: .available)
      .map { Set($0.compactMap { Equipment.canonical($0) }) }
    preferred = Set((try c.decodeIfPresent([String].self, forKey: .preferred) ?? [])
      .compactMap { Equipment.canonical($0) })
    filterOn = try c.decodeIfPresent(Bool.self, forKey: .filterOn) ?? true
    temporary = try c.decodeIfPresent(Temporary.self, forKey: .temporary)
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encodeIfPresent(available?.map(\.rawValue).sorted(), forKey: .available)
    try c.encode(preferred.map(\.rawValue).sorted(), forKey: .preferred)
    try c.encode(filterOn, forKey: .filterOn)
    try c.encodeIfPresent(temporary, forKey: .temporary)
  }

  /// Đã khai thiết bị chưa (kể cả khai rỗng — chỉ không tạ).
  public var isSetUp: Bool { available != nil }

  /// Chế độ tạm thời còn hạn ở thời điểm `now` không.
  public func isTemporaryActive(now: EpochMillis) -> Bool {
    temporary.map { now < $0.until } ?? false
  }

  /// Tập thiết bị hiệu dụng ở `now`: tạm thời còn hạn thắng profile thường;
  /// luôn gộp `.bodyweight`. `nil` = chưa khai và không có tạm thời → không lọc.
  /// Tạm thời dùng được cả khi chưa khai profile thường (khách sạn trước khi
  /// kịp khai nhà mình có gì).
  public func effectiveAvailable(now: EpochMillis) -> Set<Equipment>? {
    if let temporary, now < temporary.until {
      return temporary.available.union([.bodyweight])
    }
    return available?.union([.bodyweight])
  }

  /// Why an exercise is shown or hidden — the explanation pickers render.
  ///
  /// Vì sao một bài hiện hay ẩn — màn chọn bài (và substitution) dùng đúng
  /// verdict này để giải thích, không tự suy lại.
  public enum Verdict: Sendable, Hashable {
    /// Hiện: có thiết bị, hoặc lọc đang tắt / chưa khai.
    case available
    /// Hiện: bài không khai thiết bị hoặc thiết bị không nhận ra — không ẩn oan.
    case unknownEquipment
    /// Ẩn: bài cần thiết bị này mà người dùng không có (ở thời điểm xét).
    case unavailable(Equipment)
  }

  public func verdict(equipment raw: String?, now: EpochMillis) -> Verdict {
    guard filterOn, let effective = effectiveAvailable(now: now) else { return .available }
    guard let gear = Equipment.canonical(raw) else { return .unknownEquipment }
    return effective.contains(gear) ? .available : .unavailable(gear)
  }

  public func verdict(_ exercise: LibraryExercise, now: EpochMillis) -> Verdict {
    verdict(equipment: exercise.equipment, now: now)
  }

  /// Bài được hiện trong màn chọn bài, giữ nguyên thứ tự đầu vào.
  public func visible(_ list: [LibraryExercise], now: EpochMillis) -> [LibraryExercise] {
    guard filterOn, effectiveAvailable(now: now) != nil else { return list }
    return list.filter {
      if case .unavailable = verdict($0, now: now) { return false }
      return true
    }
  }

  /// Bài bị ẩn vì thiếu thiết bị — đếm cho dòng giải thích "ẩn N bài…".
  public func hidden(_ list: [LibraryExercise], now: EpochMillis) -> [LibraryExercise] {
    guard filterOn, effectiveAvailable(now: now) != nil else { return [] }
    return list.filter {
      if case .unavailable = verdict($0, now: now) { return true }
      return false
    }
  }

  /// Thiết bị đang thiếu trong `list`, theo thứ tự khai báo của `Equipment`
  /// — để dòng giải thích gọi tên được ("cần Tạ đòn, Cáp").
  public func missingEquipment(in list: [LibraryExercise], now: EpochMillis) -> [Equipment] {
    var missing = Set<Equipment>()
    for e in list {
      if case .unavailable(let gear) = verdict(e, now: now) { missing.insert(gear) }
    }
    return Equipment.allCases.filter { missing.contains($0) }
  }

  /// Preference chỉ xếp hạng: bài dùng thiết bị thích đứng trước, ổn định
  /// trong từng nhóm. Gọi SAU `visible` — thích một thiết bị không có không
  /// đưa bài của nó trở lại.
  public func preferredFirst(_ list: [LibraryExercise]) -> [LibraryExercise] {
    guard !preferred.isEmpty else { return list }
    var liked: [LibraryExercise] = []
    var rest: [LibraryExercise] = []
    for e in list {
      if let gear = Equipment.canonical(e.equipment), preferred.contains(gear) {
        liked.append(e)
      } else {
        rest.append(e)
      }
    }
    return liked + rest
  }

  /// Profile gieo từ nơi tập của onboarding — chọn một lần ở onboarding thành
  /// profile bền, sửa được sau này. Phòng gym = mọi khoá; tạ đơn ở nhà =
  /// tạ đơn + không tạ (dây kháng lực tự thêm nếu có); không tạ = chỉ không tạ.
  public static func seeded(place: StarterPrograms.Place) -> EquipmentProfile {
    switch place {
    case .gym: EquipmentProfile(available: Set(Equipment.allCases))
    case .dumbbell: EquipmentProfile(available: [.dumbbell, .bodyweight])
    case .bodyweight: EquipmentProfile(available: [.bodyweight])
    }
  }
}

/// Storage for one account's equipment profile (app: on device, per account).
///
/// Nơi giữ profile thiết bị của một tài khoản (app: trên máy, theo tài khoản —
/// như sao yêu thích; chưa đồng bộ server, không migration trong lát này).
public protocol EquipmentProfileStore: Sendable {
  func load(userId: String) -> Data?
  func save(userId: String, _ data: Data)
}

/// One account's equipment profile, observable so every picker re-filters at once.
///
/// Profile thiết bị của một tài khoản — một bản dùng chung cho thư viện,
/// builder và sheet thêm bài: đổi ở một nơi, mọi màn chọn bài lọc lại ngay.
@MainActor @Observable
public final class EquipmentProfileBook {
  public let userId: String
  public private(set) var profile: EquipmentProfile
  @ObservationIgnored private let store: any EquipmentProfileStore
  @ObservationIgnored private let clock: any WallClock

  public init(userId: String, store: any EquipmentProfileStore, clock: any WallClock = SystemWallClock()) {
    self.userId = userId.lowercased()
    self.store = store
    self.clock = clock
    profile = store.load(userId: userId.lowercased())
      .flatMap { try? JSONDecoder().decode(EquipmentProfile.self, from: $0) } ?? EquipmentProfile()
  }

  public var now: EpochMillis { EpochMillis(clock.now()) }

  private func persist() {
    if let data = try? JSONEncoder().encode(profile) { store.save(userId: userId, data) }
  }

  /// Khai / sửa thiết bị có thường ngày. Khai lần đầu cũng bật lọc lại —
  /// người vừa khai là người muốn lọc.
  public func setAvailable(_ available: Set<Equipment>) {
    profile.available = available.union([.bodyweight])
    profile.filterOn = true
    persist()
  }

  /// Thích dùng hơn (chỉ xếp hạng). Đặt tuyệt đối, không đảo — bấm hai lần
  /// vì lag vẫn ra trạng thái người dùng thấy.
  public func setPreferred(_ gear: Equipment, _ on: Bool) {
    if on { profile.preferred.insert(gear) } else { profile.preferred.remove(gear) }
    persist()
  }

  /// Một chạm trên chip: tắt / bật lọc, profile giữ nguyên.
  public func setFilterOn(_ on: Bool) {
    profile.filterOn = on
    persist()
  }

  /// Bật chế độ tạm thời tới `until` (du lịch / khách sạn). Profile thường
  /// không đổi; hết hạn tự quay về.
  public func setTemporary(available: Set<Equipment>, until: EpochMillis) {
    profile.temporary = EquipmentProfile.Temporary(
      available: available.union([.bodyweight]), until: until)
    profile.filterOn = true
    persist()
  }

  /// Tắt chế độ tạm thời ngay, về profile thường.
  public func clearTemporary() {
    profile.temporary = nil
    persist()
  }

  /// Gieo từ onboarding nếu chưa khai gì — không bao giờ đè lựa chọn đã có.
  public func seedIfUnset(place: StarterPrograms.Place) {
    guard !profile.isSetUp, profile.temporary == nil else { return }
    profile = EquipmentProfile.seeded(place: place)
    persist()
  }
}

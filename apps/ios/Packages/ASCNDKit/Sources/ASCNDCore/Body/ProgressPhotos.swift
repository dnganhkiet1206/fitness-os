public import Foundation
public import Observation

/// Progress photos: every photo of the account, newest first, with signed URLs.
///
/// Ảnh tiến trình (#527) — `app/progress-photos.tsx`, `hooks/use-progress-photos.ts`,
/// `lib/photo-urls.ts` @ fac9ac2.
///
/// Như RN: mọi ảnh của tài khoản, mới → cũ theo `(date, id)`, đọc hết theo
/// trang 200 (#179); ảnh nằm trong bucket RIÊNG TƯ `progress-photos`, chỉ xem
/// qua URL ký 1 giờ, ký từng loạt 100, cùng một đường dẫn ký một lần, ký hỏng
/// thì ô vẫn còn (không có ảnh) — một lần ký hỏng không làm cả thư viện "không
/// đọc được"; chụp → JPEG, đường dẫn `"{uid}/{ngày}-{tư thế}-{ms}.jpg"` (thư mục
/// đầu là uid — chính sách Storage chặn theo nó), rồi ghi hàng; xoá HÀNG TRƯỚC
/// (0 hàng là lỗi) rồi mới xoá file (xoá file thử lại một lần, vẫn hỏng thì
/// báo lỗi thay vì để mồ côi lặng lẽ); so sánh hai ảnh với cân / vòng eo gần nhất
/// không sau ngày ảnh. Mọi thao tác ghi chỉ khi có mạng — không qua hàng đợi.
///
/// Khác RN: tấm so sánh chỉ lấy lần cân / đo trong 30 ngày tới ngày ảnh — đúng
/// điều chú thích `CompareSheet` của RN mô tả mà code RN chưa làm (quá 30 ngày
/// là "—", không phải một số của năm ngoái); số cân theo đơn vị của tài khoản (RN luôn "kg");
/// ghi hàng hỏng sau khi đã tải ảnh lên thì xoá luôn file vừa tải (RN để lại
/// file mồ côi).
public enum ProgressPhotos {
  public enum Pose: String, Sendable, Hashable, CaseIterable { case front, side, back }

  public struct Photo: Sendable, Hashable, Identifiable {
    public let id: String
    public let date: LocalDate?
    public let path: String
    public let pose: String
    public let notes: String?
  }

  public static let bucket = "progress-photos"
  public static let page = 200
  public static let signChunk = 100
  /// Giây sống của URL ký.
  public static let signSeconds = 3600
  /// Links older than this are signed again before use (five minutes of margin).
  /// Đường dẫn cũ hơn mức này thì ký lại trước khi dùng (chừa năm phút).
  public static let signFreshMillis: Int64 = 55 * 60 * 1000
  /// Bucket nhận tối đa 5 MiB, chỉ `image/jpeg` (`20260812120000`).
  public static let maxBytes = 5_242_880
  /// `photo-size.ts`: cạnh dài tối đa và chất lượng JPEG.
  public static let maxEdge = 1920.0
  public static let jpegQuality = 0.6

  public static func photo(_ row: JSONValue) -> Photo? {
    guard let id = row["id"]?.stringValue, let path = row["photo_url"]?.stringValue else { return nil }
    return Photo(
      id: id, date: row["date"]?.stringValue.flatMap { LocalDate(String($0.prefix(10))) }, path: path,
      pose: row["pose"]?.stringValue ?? "front", notes: row["notes"]?.stringValue)
  }

  /// Đường dẫn trong bucket: thư mục đầu là uid của phiên.
  public static func objectPath(userId: String, date: LocalDate, pose: Pose, millis: Int64) -> String {
    "\(userId)/\(date)-\(pose.rawValue)-\(millis).jpg"
  }

  /// Đường dẫn cần ký: bỏ URL tuyệt đối (ảnh cũ lưu cả URL), bỏ trùng, giữ thứ
  /// tự xuất hiện đầu; chia loạt `chunk`.
  public static func signBatches(_ paths: [String], chunk: Int = signChunk) -> [[String]] {
    var seen = Set<String>()
    let unique = paths.filter { !$0.hasPrefix("http") && seen.insert($0).inserted }
    return stride(from: 0, to: unique.count, by: chunk).map { Array(unique[$0..<min($0 + chunk, unique.count)]) }
  }

  /// URL hiển thị của một ảnh: URL tuyệt đối dùng thẳng; còn lại theo bảng đã
  /// ký, chưa ký được → `nil` (RN: rơi về chính đường dẫn — ảnh không hiện).
  public static func displayURL(_ path: String, signed: [String: URL]) -> URL? {
    path.hasPrefix("http") ? URL(string: path) : signed[path]
  }

  /// Đường dẫn trong bucket để xoá (ảnh cũ lưu cả URL công khai).
  public static func storagePath(_ photoURL: String) -> String {
    guard photoURL.hasPrefix("http") else { return photoURL }
    let parts = photoURL.components(separatedBy: "/\(bucket)/")
    return parts.count > 1 ? parts[1] : ""
  }

  /// The day a picture was taken, from its EXIF `DateTimeOriginal` ("2026:11:03 08:12:44", camera wall clock).
  /// `nil` when missing, malformed or in the future.
  ///
  /// Ngày chụp ghi trong ảnh (22/12): ảnh cũ chọn từ thư viện mà ghi ngày hôm nay thì cân nặng, vòng eo ở tấm so
  /// sánh và đường mỡ cơ thể đều lấy nhầm ngày.
  public static func captureDate(exif: String?, today: LocalDate) -> LocalDate? {
    guard let exif else { return nil }
    guard let day = LocalDate(exif.prefix(10).replacingOccurrences(of: ":", with: "-")), day <= today else { return nil }
    return day
  }

  // MARK: - So sánh

  public struct Reading: Sendable, Hashable {
    public let date: String
    public let value: Double
    public init(date: String, value: Double) {
      self.date = date
      self.value = value
    }
  }

  public struct Comparison: Sendable, Hashable {
    /// kg.
    public let weightBefore: Double?
    public let weightAfter: Double?
    public let waistBefore: Double?
    public let waistAfter: Double?
    /// Hiệu làm tròn 0.1 (kg / cm).
    public let weightDelta: Double?
    public let waistDelta: Double?
  }

  /// `nearestOnOrBefore`: lần đo muộn nhất không sau `date`; bằng ngày thì lần
  /// đứng trước trong danh sách giữ chỗ.
  static func nearestOnOrBefore(_ rows: [Reading], _ date: String) -> Reading? {
    var best: Reading?
    for r in rows where r.date <= date {
      if best == nil || r.date > best!.date { best = r }
    }
    return best
  }

  /// Cửa sổ của tấm so sánh: lần đo phải trong [ngày ảnh − 30, ngày ảnh].
  public static let compareWindowDays = 30

  /// Tấm so sánh: `before` là ảnh cũ hơn. `weights` (kg) và `waists` (cm) cũ → mới.
  /// `windowDays == nil` là đúng code RN (không giới hạn).
  public static func compare(
    beforeDate: String, afterDate: String, weights: [Reading], waists: [Reading],
    windowDays: Int? = compareWindowDays
  ) -> Comparison {
    let near = { (rows: [Reading], date: String) -> Reading? in
      guard let windowDays, let day = LocalDate(date) else { return nearestOnOrBefore(rows, date) }
      let from = day.adding(days: -windowDays).description
      return nearestOnOrBefore(rows.filter { $0.date >= from }, date)
    }
    let wb = near(weights, beforeDate), wa = near(weights, afterDate)
    let mb = near(waists, beforeDate), ma = near(waists, afterDate)
    let delta = { (a: Reading?, b: Reading?) -> Double? in
      guard let a, let b else { return nil }
      return JS.round((b.value - a.value) * 10) / 10
    }
    return Comparison(
      weightBefore: wb?.value, weightAfter: wa?.value, waistBefore: mb?.value, waistAfter: ma?.value,
      weightDelta: delta(wb, wa), waistDelta: delta(mb, ma))
  }

  /// `deltaText`: `+1.5` / `-0.4` / `0`, `—` khi thiếu số.
  public static func deltaText(_ v: Double?, unit: String) -> String {
    guard let v else { return "—" }
    return (v > 0 ? "+" : "") + ReadinessEngine.jsString(v) + unit
  }

  /// Cân trên tấm so sánh theo đơn vị của tài khoản: `72.5kg` / `159.8lb`.
  public static func weightText(_ kg: Double, unit: WeightUnit) -> String {
    ReadinessEngine.jsString(JS.round(unit.convert(kg) * 10) / 10) + unit.label
  }

  /// Hiệu cân theo đơn vị của tài khoản: `+1.5kg` / `-3.3lb` / `—`.
  public static func weightDeltaText(_ kg: Double?, unit: WeightUnit) -> String {
    deltaText(kg.map { JS.round(unit.convert($0) * 10) / 10 }, unit: unit.label)
  }

  /// Vòng eo theo đơn vị chiều dài của tài khoản (`units_height`), như màn
  /// Số đo: `80.25cm` / `31.6in`. Cột lưu vẫn là cm.
  public static func waistText(_ cm: Double, unit: MeasurementLog.LengthUnit = .cm) -> String {
    unit == .inches
      ? ReadinessEngine.jsString(JS.round(cm / Units.cmPerIn * 10) / 10) + "in"
      : ReadinessEngine.jsString(cm) + "cm"
  }

  /// Hiệu vòng eo theo đơn vị của tài khoản: `+1.5cm` / `-0.6in` / `—`.
  public static func waistDeltaText(_ cm: Double?, unit: MeasurementLog.LengthUnit = .cm) -> String {
    deltaText(
      cm.map { unit == .inches ? JS.round($0 / Units.cmPerIn * 10) / 10 : $0 },
      unit: unit.label)
  }

  /// Hai ảnh đã chọn, cũ bên trái (theo ngày, rồi thứ tự chọn).
  public static func ordered(_ a: Photo, _ b: Photo) -> (Photo, Photo) {
    let da = a.date?.description ?? "", db = b.date?.description ?? ""
    return db < da ? (b, a) : (a, b)
  }
}

/// Photo storage on the server. Throws `ProgressPhotosFailure`.
///
/// Kho ảnh trên server. Ném `ProgressPhotosFailure`.
public protocol ProgressPhotoRemote: Sendable {
  /// Một trang hàng `progress_photos` của tài khoản.
  func rows(userId: String, from: Int) async throws -> [JSONValue]
  /// Ký một loạt đường dẫn; đường dẫn ký hỏng không có trong kết quả.
  func sign(paths: [String], expiresIn: Int) async throws -> [String: URL]
  func upload(path: String, jpeg: Data) async throws
  func insert(userId: String, date: LocalDate, path: String, pose: String) async throws
  /// Xoá hàng (lọc `id` VÀ `user_id`), trả số hàng đã xoá.
  func deleteRow(id: String, userId: String) async throws -> Int
  func removeObject(path: String) async throws
}

public enum ProgressPhotosFailure: Error, Sendable, Hashable {
  case offline
  /// Ảnh quá 5 MiB sau khi nén.
  case tooLarge
  case server
}

/// The photo library of ONE account.
///
/// Thư viện ảnh của MỘT tài khoản.
@MainActor @Observable
public final class ProgressPhotosBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed
    case ready
  }

  public enum Outcome: Sendable, Hashable {
    case done
    /// Xoá không chạm hàng nào (`nCxNothingWrittenPhoto`).
    case nothingWritten
    case busy
    case failed(ProgressPhotosFailure)
  }

  public let userId: String
  public private(set) var phase: Phase = .loading
  /// Mới → cũ.
  public private(set) var photos: [ProgressPhotos.Photo] = []
  public private(set) var urls: [String: URL] = [:]
  public private(set) var uploading = false
  public private(set) var deleting: String?

  /// A picture whose upload failed, kept so the user can try again instead of taking it a second time. In memory only:
  /// body photos are never written to disk by the app.
  ///
  /// Ảnh tải lên hỏng (22/12): giữ lại để bấm "Thử lại". Trước đây ảnh vừa chụp mất luôn, phải chụp lại từ đầu.
  public struct Pending: Sendable, Hashable {
    public let jpeg: Data
    public let pose: ProgressPhotos.Pose
    public let date: LocalDate
  }
  public private(set) var pending: Pending?

  @ObservationIgnored private let remote: any ProgressPhotoRemote
  /// Đọc cân / vòng eo cho tấm so sánh (`useWeightHistory(365)`, `useBodyMeasurements`).
  @ObservationIgnored private let store: (any RowStore)?
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  @ObservationIgnored private var closed = false

  public init(
    userId: String, remote: any ProgressPhotoRemote, store: (any RowStore)? = nil,
    clock: any WallClock = SystemWallClock(), timeZone: TimeZone = .autoupdatingCurrent
  ) {
    self.userId = userId
    self.remote = remote
    self.store = store
    self.clock = clock
    self.timeZone = timeZone
  }

  public func close() {
    closed = true
    pending = nil
  }

  public func url(_ p: ProgressPhotos.Photo) -> URL? { ProgressPhotos.displayURL(p.path, signed: urls) }

  @ObservationIgnored private var signedAt: EpochMillis?
  @ObservationIgnored private var signing: Task<Void, Never>?
  /// Counts finished reads, so a picture that failed to download can try again after a refresh.
  /// Số lượt đọc xong: ảnh tải hỏng thử lại sau khi kéo làm mới.
  public private(set) var reads = 0

  /// A link that still works. Links live one hour and this book lives as long as the app, so photos opened later used
  /// to be grey boxes for good. `force`: the server refused the current link.
  ///
  /// Đường dẫn còn dùng được (22/12). Đường dẫn chỉ sống một giờ mà sổ này sống theo app: mở lại app sau đó, mọi ảnh
  /// là ô xám cho tới khi tắt hẳn app. Nhiều ảnh hỏi cùng lúc thì ký một lượt.
  public func freshURL(_ p: ProgressPhotos.Photo, force: Bool = false) async -> URL? {
    if p.path.hasPrefix("http") { return url(p) }
    let fresh = signedAt.map { clock.nowMillis().millis - $0.millis < ProgressPhotos.signFreshMillis } ?? false
    if !force, fresh, let link = url(p) { return link }
    if signing == nil {
      signing = Task {
        await sign(photos)
        signing = nil
      }
    }
    await signing?.value
    return url(p)
  }

  /// Ký hỏng một loạt thì giữ đường dẫn đang có của loạt ấy.
  private func sign(_ list: [ProgressPhotos.Photo]) async {
    let at = clock.nowMillis()
    var signed: [String: URL] = [:]
    var whole = true
    for batch in ProgressPhotos.signBatches(list.map(\.path)) {
      do {
        signed.merge(try await remote.sign(paths: batch, expiresIn: ProgressPhotos.signSeconds)) { _, new in new }
      } catch {
        whole = false
      }
    }
    guard !closed else { return }
    urls.merge(signed) { _, new in new }
    if whole { signedAt = at }
  }

  /// Đọc hết theo trang rồi ký. Lần đầu hỏng → lỗi (≠ trống); đọc lại hỏng giữ
  /// ảnh cũ. Ký hỏng không làm hỏng lượt đọc.
  public func load() async {
    var all: [JSONValue] = []
    do {
      while true {
        let page = try await remote.rows(userId: userId, from: all.count)
        all += page
        if page.count < ProgressPhotos.page { break }
      }
    } catch {
      guard !closed else { return }
      if phase != .ready { phase = .failed }
      return
    }
    let list = all.compactMap(ProgressPhotos.photo)
    await sign(list)
    guard !closed else { return }
    photos = list
    reads += 1
    phase = .ready
  }

  /// Ngày hôm nay theo đồng hồ của sổ — trần của ngày chụp.
  public var today: LocalDate { LocalDate(clock.nowMillis(), in: timeZone) }

  /// Tải lại ảnh đang giữ.
  public func retryPending() async -> Outcome {
    guard let p = pending else { return .busy }
    return await upload(jpeg: p.jpeg, pose: p.pose, date: p.date)
  }

  /// Bỏ ảnh đang giữ.
  public func dropPending() { if !uploading { pending = nil } }

  /// Tải ảnh (JPEG đã nén) lên rồi ghi hàng của ngày chụp (`date`, mặc định hôm nay, không quá hôm nay). Ghi hàng hỏng → xoá
  /// file vừa tải (không để mồ côi).
  public func upload(jpeg: Data, pose: ProgressPhotos.Pose, date: LocalDate? = nil) async -> Outcome {
    guard !uploading, !closed else { return .busy }
    guard jpeg.count <= ProgressPhotos.maxBytes else { return .failed(.tooLarge) }
    uploading = true
    defer { uploading = false }
    let now = clock.nowMillis()
    let today = LocalDate(now, in: timeZone)
    let day = min(date ?? today, today)
    pending = Pending(jpeg: jpeg, pose: pose, date: day)
    let path = ProgressPhotos.objectPath(userId: userId, date: day, pose: pose, millis: now.millis)
    do {
      try await remote.upload(path: path, jpeg: jpeg)
    } catch {
      return .failed(Self.failure(error))
    }
    do {
      try await remote.insert(userId: userId, date: day, path: path, pose: pose.rawValue)
    } catch {
      try? await remote.removeObject(path: path)
      return .failed(Self.failure(error))
    }
    pending = nil
    await load()
    return .done
  }

  /// Xoá hàng trước (phải chạm đúng một hàng của mình), rồi mới xoá file.
  /// Xoá file thử lại một lần; vẫn hỏng thì báo lỗi — hàng đã xoá, file còn
  /// lại không được lặng lẽ thành mồ côi.
  public func delete(_ p: ProgressPhotos.Photo) async -> Outcome {
    guard deleting == nil, !closed else { return .busy }
    deleting = p.id
    defer { deleting = nil }
    let touched: Int
    do {
      touched = try await remote.deleteRow(id: p.id, userId: userId)
    } catch {
      return .failed(Self.failure(error))
    }
    guard touched > 0 else {
      await load()
      return .nothingWritten
    }
    let path = ProgressPhotos.storagePath(p.path)
    if !path.isEmpty {
      var lastError: (any Error)?
      for _ in 0..<2 {
        do {
          try await remote.removeObject(path: path)
          lastError = nil
          break
        } catch {
          lastError = error
        }
      }
      if let lastError {
        await load()
        return .failed(Self.failure(lastError))
      }
    }
    await load()
    return .done
  }

  /// Tấm so sánh cho hai ảnh (cũ trước): cân 365 ngày + vòng eo của mọi lần
  /// đo. Đọc hỏng → thiếu số ("—"), không phải lỗi màn.
  public func comparison(_ before: ProgressPhotos.Photo, _ after: ProgressPhotos.Photo) async
    -> ProgressPhotos.Comparison
  {
    let today = LocalDate(clock.nowMillis(), in: timeZone)
    var weights: [ProgressPhotos.Reading] = []
    var waists: [ProgressPhotos.Reading] = []
    if let store {
      let me = RowQuery.Filter.eq("user_id", .string(userId))
      let w = try? await store.select(
        RowQuery(
          table: "weight_logs", columns: "date, weight_kg",
          filters: [me, .gte("date", .string(today.adding(days: -365).description))],
          order: RowQuery.Order(column: "date", ascending: true)))
      weights = (w ?? []).compactMap { r in
        guard let d = r["date"]?.stringValue else { return nil }
        return ProgressPhotos.Reading(date: d, value: JS.number(r["weight_kg"]))
      }
      let m = try? await store.select(
        RowQuery(
          table: "body_measurements", columns: "date, waist_cm", filters: [me],
          order: RowQuery.Order(column: "date", ascending: true)))
      waists = (m ?? []).compactMap { r in
        guard let d = r["date"]?.stringValue, JS.present(r["waist_cm"]) else { return nil }
        return ProgressPhotos.Reading(date: d, value: JS.number(r["waist_cm"]))
      }
    }
    return ProgressPhotos.compare(
      beforeDate: before.date?.description ?? "", afterDate: after.date?.description ?? "", weights: weights,
      waists: waists)
  }

  static func failure(_ error: any Error) -> ProgressPhotosFailure {
    if let f = error as? ProgressPhotosFailure { return f }
    return NetworkFailure.isOffline(error) ? .offline : .server
  }
}

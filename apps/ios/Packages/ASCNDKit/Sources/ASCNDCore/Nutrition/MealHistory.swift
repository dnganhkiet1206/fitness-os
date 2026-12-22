public import Foundation
public import Observation

/// Meal history: what was eaten, day by day, newest first — the "Nhật ký bữa ăn" screen
/// (Kiệt 14/12: the diary looked like the Nutrition tab; make it a real history).
///
/// Shows only meals that were actually logged (no suggested "usual" meals, no empty slots),
/// each with its time. Only the last `windowDays` (30) days are shown — nothing older is read (Kiệt
/// 14/12: keeps backend reads small). Read-only: editing a day opens the per-day diary
/// (`MealDiaryBook`).
///
/// Sổ lịch sử bữa ăn: mỗi ngày một khối, mới nhất trên cùng; mỗi bữa kèm giờ. Chỉ 30 ngày gần
/// nhất, không có "xem thêm" (Kiệt 14/12: đỡ tốn tiền backend).
public enum MealHistory {
  /// Số ngày của sổ (Kiệt 14/12: chỉ 30 ngày gần nhất).
  public static let windowDays = 30
  /// Số bữa tối đa trong một lượt đọc món (`in(...)` trên URL).
  static let itemChunk = 80

  /// One day of the history.
  public struct Day: Sendable, Hashable, Identifiable {
    public let date: LocalDate
    /// Bữa đã ghi, theo giờ ăn tăng dần.
    public let meals: [MealDiary.Meal]
    public var id: LocalDate { date }
    public var total: (kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double) {
      MealDiary.dayTotal(meals)
    }
    public var isEmpty: Bool { meals.isEmpty }

    public static func == (a: Day, b: Day) -> Bool { a.date == b.date && a.meals == b.meals }
    public func hash(into h: inout Hasher) {
      h.combine(date)
      h.combine(meals)
    }
  }

  /// Gom bữa vào từng ngày địa phương của `[from, through]`, ngày mới nhất trước; ngày không ghi
  /// gì vẫn có mặt (khối rỗng) để thấy rõ khoảng trống. Bữa không có giờ thì xếp cuối ngày ấy
  /// (không có giờ thì cũng không biết ngày — bỏ qua).
  public static func days(_ meals: [MealDiary.Meal], from: LocalDate, through: LocalDate, in tz: TimeZone) -> [Day] {
    var byDay: [LocalDate: [MealDiary.Meal]] = [:]
    for m in meals {
      guard let at = m.at else { continue }
      byDay[LocalDate(at, in: tz), default: []].append(m)
    }
    var out: [Day] = []
    var d = through
    while d >= from {
      let list = (byDay[d] ?? []).sorted { ($0.at?.millis ?? .max) < ($1.at?.millis ?? .max) }
      out.append(Day(date: d, meals: list))
      d = d.adding(days: -1)
    }
    return out
  }
}

/// Loads the last 30 days of meals (server ⊕ outbox, like `MealDiaryBook`).
///
/// Sổ lịch sử: 30 ngày kết thúc hôm nay.
@MainActor @Observable
public final class MealHistoryBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed(TodayController.RefreshFailure)
    case ready
  }

  public let userId: String
  public private(set) var phase: Phase = .loading
  /// Các ngày đã tải, mới nhất trước.
  public private(set) var days: [MealHistory.Day] = []
  public var today: LocalDate { LocalDate(clock.nowMillis(), in: timeZone) }

  @ObservationIgnored private let source: any MealDiarySource
  @ObservationIgnored private let pendingWrites: (any PendingWrites)?
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var closed = false

  public init(
    userId: String, source: any MealDiarySource, pending: (any PendingWrites)? = nil,
    clock: any WallClock = SystemWallClock(), timeZone: TimeZone = .autoupdatingCurrent
  ) {
    self.userId = userId
    self.source = source
    self.pendingWrites = pending
    self.clock = clock
    self.timeZone = timeZone
  }

  public func close() { closed = true }

  /// Đọc (lại) 30 ngày (mở màn, kéo để làm mới, quay về từ màn sửa ngày).
  public func load() async {
    guard !closed else { return }
    generation += 1
    let gen = generation
    let through = today
    let from = through.adding(days: -(MealHistory.windowDays - 1))
    do {
      let list = try await read(from: from, through: through)
      guard !closed, gen == generation else { return }
      days = list
      phase = .ready
    } catch {
      guard !closed, gen == generation else { return }
      if case .ready = phase { return }
      phase = .failed(TodayController.failure([error]) ?? .unavailable)
    }
  }

  private func read(from: LocalDate, through: LocalDate) async throws -> [MealHistory.Day] {
    let window = DailyLog.Window(
      start: DailyLog.dayRange(from, in: timeZone).start, end: DailyLog.dayRange(through, in: timeZone).end)
    let entries = try await source.entries(userId: userId, start: window.start, end: window.end)
    let ids = entries.compactMap { $0["id"]?.stringValue }
    var items: [JSONValue] = []
    var i = 0
    while i < ids.count {
      let chunk = Array(ids[i..<min(i + MealHistory.itemChunk, ids.count)])
      items += try await source.items(entryIds: chunk)
      i += MealHistory.itemChunk
    }
    let queued = (try? await pendingWrites?.pending(userId: userId)) ?? []
    let undone = MealLog.undoneIds(queued, userId: userId)
    let meals = MealDiary.merge(
      server: MealDiary.meals(entries: entries, items: items).filter { !undone.contains($0.id) },
      pending: MealLog.pendingMeals(queued, userId: userId, window: window))
    return MealHistory.days(meals, from: from, through: through, in: timeZone)
  }
}

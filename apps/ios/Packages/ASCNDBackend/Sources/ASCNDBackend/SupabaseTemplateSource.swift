public import ASCNDCore
import Foundation
import Supabase

/// Real `TemplateSource`: the weekly plan and the user's templates.
///
/// `TemplateSource` thật: đọc kế hoạch tuần và các template của người dùng —
/// đúng hai truy vấn của baseline (`useRoutineDays`, `useWorkoutTemplates`,
/// `use-library.ts:349`, `:387`), chỉ lấy những cột màn tập cần.
public struct SupabaseTemplateSource: TemplateSource {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  public func fetch(userId: String) async throws -> TemplateSnapshot {
    // Giờ tập theo thứ (`start_time`, migration 20261203120000). Server chưa có cột thì đọc lại
    // không có cột ấy — lịch tuần vẫn đọc được, app không cho đặt giờ.
    async let timedDays: [RoutineRow]? = try? client.table("routine_days")
      .select("day_of_week, is_rest, is_deload, template_id, start_time")
      .eq("user_id", value: userId)
      .order("day_of_week")
      .execute().value
    async let templates: [TemplateRow] = client.table("workout_templates")
      .select("id, name, type, exercises, created_at")
      .eq("user_id", value: userId)
      .order("name")
      .execute().value
    // Đổi lịch theo ngày (GĐ1). Đọc HẾT, không chỉ tuần này: Gains và ngày lỡ tính
    // lại từ ngày tập đầu tiên, bỏ hàng cũ là thống kê cũ đổi theo. Bảng chưa có
    // trên server (migration chưa deploy) thì coi như chưa đổi ngày nào — lịch
    // mẫu vẫn đọc được.
    var overrides: [JSONValue] = []
    var supported = false
    do {
      overrides = try await client.table("plan_day_overrides")
        .select("date, template_id, is_rest, moved_from, moved_to")
        .eq("user_id", value: userId)
        .order("date")
        .limit(Self.overrideLimit)
        .execute().value
      supported = true
    } catch {
      supported = false
    }
    let days: [RoutineRow]
    let timeSupported: Bool
    if let timed = await timedDays {
      (days, timeSupported) = (timed, true)
    } else {
      days = try await client.table("routine_days")
        .select("day_of_week, is_rest, is_deload, template_id")
        .eq("user_id", value: userId)
        .order("day_of_week")
        .execute().value
      timeSupported = false
    }
    return try await Self.snapshot(
      days: days, templates: templates, overrides: overrides.compactMap(DayOverride.init(row:)),
      overridesSupported: supported, startTimeSupported: timeSupported, at: SystemWallClock().nowMillis())
  }

  /// Trần số hàng đổi lịch — mỗi lần dời là hai hàng; đủ cho nhiều năm.
  static let overrideLimit = 2000

  struct RoutineRow: Decodable, Sendable {
    let day_of_week: Int
    let is_rest: Bool?
    let is_deload: Bool?
    let template_id: String?
    var start_time: String? = nil
  }

  struct TemplateRow: Decodable, Sendable {
    let id: String
    let name: String?
    let type: String?
    let exercises: JSONValue?
    let created_at: String?
  }

  /// Ánh xạ hàng → domain. Cột nullable lấy đúng mặc định baseline đọc:
  /// `!!is_rest`, `?? false`; `exercises` không phải mảng → không có bài.
  static func snapshot(
    days: [RoutineRow], templates: [TemplateRow], overrides: [DayOverride] = [], overridesSupported: Bool = false,
    startTimeSupported: Bool = false, at: EpochMillis
  ) -> TemplateSnapshot {
    TemplateSnapshot(
      routine: days.map {
        RoutineDay(dayOfWeek: $0.day_of_week, isRest: $0.is_rest ?? false, isDeload: $0.is_deload ?? false,
                   templateId: $0.template_id?.lowercased(), startMinute: DayTileOrder.minutes($0.start_time))
      },
      templates: templates.map {
        WorkoutTemplate(
          id: $0.id.lowercased(), name: $0.name ?? "", exercisesJSON: $0.exercises, type: $0.type,
          createdAt: $0.created_at.flatMap { EpochMillis(iso8601: $0) })
      },
      overrides: overrides,
      overridesSupported: overridesSupported,
      startTimeSupported: startTimeSupported,
      fetchedAt: at)
  }
}

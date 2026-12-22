public import ASCNDCore
import Foundation

/// Real `TrainingHistory`: session times in the window plus one day's sessions. Walks imported from Apple Health are
/// left out of both (`KoaGainsSync.kind`): a walk is praised, it is not a session, so it must not mark the day as
/// trained nor lock today's workout as "already logged" (22/12/2026).
///
/// `TrainingHistory` thật: thời điểm các buổi trong cửa sổ + buổi của một ngày
/// — qua lượt đọc chung `SharedWorkoutSessions` (R2-OPS-08), lọc trong bộ nhớ
/// theo đúng cửa sổ, thay cho hai truy vấn riêng. Màn Today chỉ cần biết ngày
/// nào đã tập + buổi trong ngày để nhận buổi ghi từ máy khác.
public struct SupabaseTrainingHistory: TrainingHistory {
  private let shared: SharedWorkoutSessions

  public init(backend: Backend) {
    self.shared = backend.sharedSessions
  }

  public func sessionTimes(userId: String, since: EpochMillis) async throws -> [EpochMillis] {
    Self.times(Self.training(try await shared.rows(userId: userId, since: since)))
  }

  /// Buổi của một ngày, mới trước — đủ cột để nhận buổi ghi từ máy khác
  /// (RN `day-plan.tsx` đọc `sessions` của ngày để tính `proven`).
  public func sessions(userId: String, from: EpochMillis, to: EpochMillis) async throws -> [JSONValue] {
    Self.training(try await shared.rows(userId: userId, from: from, to: to))
  }

  /// Training sessions only, walks dropped. Chỉ buổi tập, bỏ hàng đi bộ.
  static func training(_ rows: [JSONValue]) -> [JSONValue] { rows.filter { KoaGainsSync.kind($0).active } }

  /// Hàng không đọc được thời điểm thì bỏ — không đoán ngày.
  static func times(_ rows: [JSONValue]) -> [EpochMillis] {
    rows.compactMap { $0["date_time"]?.stringValue.flatMap { EpochMillis(iso8601: $0) } }
  }
}

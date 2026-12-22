/// Moments of sessions the user deleted from History, kept on the device so the next Apple Health sync does not bring the
/// same workout back (the import reads the last seven days again on every pass).
///
/// Giờ của các buổi người dùng đã xoá, giữ trên máy: mỗi lượt đồng bộ đọc lại 7 ngày của Apple Health nên buổi vừa xoá
/// từng quay lại sau 15 phút.
public struct HealthDismissals: Sendable, Hashable {
  /// Lượt đồng bộ đọc 7 ngày; giữ dư một tuần.
  static let keepMillis: Int64 = 14 * 86_400_000
  static let slackMillis: Int64 = 60_000

  public private(set) var moments: [Int64]

  public init(moments: [Int64] = []) { self.moments = moments }

  public mutating func add(_ at: EpochMillis, now: EpochMillis) {
    moments.removeAll { $0 < now.millis - Self.keepMillis }
    if !moments.contains(at.millis) { moments.append(at.millis) }
  }

  /// Hàng của đồng hồ mang giờ BẮT ĐẦU, buổi ghi trong app mang giờ KẾT THÚC: cả hai đều nằm trong khoảng giờ của buổi.
  public func covers(_ w: HealthData.Workout) -> Bool {
    guard let start = EpochMillis(iso8601: w.dateTime)?.millis else { return false }
    let end = start + Int64(w.minutes) * 60_000
    return moments.contains { $0 >= start - Self.slackMillis && $0 <= end + Self.slackMillis }
  }
}

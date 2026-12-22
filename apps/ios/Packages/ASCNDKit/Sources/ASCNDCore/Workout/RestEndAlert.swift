/// The alert to show when a rest ends while the app is not on screen: when, and which set comes next.
///
/// Lời báo hết giờ nghỉ khi app không ở trước mặt: lúc nào, và tới set nào. `nil` khi không có gì để báo: đang tạm dừng
/// (chưa biết bao giờ hết) hay đã hết giờ.
public struct RestEndAlert: Sendable, Hashable {
  public let at: EpochMillis
  public let target: RestTarget?

  public init?(timer: RestTimer, target: RestTarget?, now: EpochMillis) {
    guard !timer.isPaused, timer.endsAt > now else { return nil }
    at = timer.endsAt
    self.target = target
  }
}

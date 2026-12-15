public import Foundation

/// Decides whether a device shake should open the feedback form.
///
/// iOS reports a shake for fairly light movement, so one shake is not enough: the form opens only
/// on the second shake within `window` seconds of the first. Shakes are ignored entirely while a
/// workout screen is visible, because moving between sets shakes the phone (Kiệt, 15/12/2026:
/// "lắc nhẹ lúc tập thôi cũng hiện").
///
/// Cổng lắc máy: phải lắc hai lần trong `window` giây mới mở form; đang ở màn tập thì bỏ qua mọi lần lắc.
public struct ShakeGate: Sendable {
  /// Khoảng tối đa giữa hai lần lắc (giây).
  public static let window: TimeInterval = 1.5

  private var lastShake: Date?
  /// Số màn tập đang hiện (màn tập lồng nhau thì > 1).
  public private(set) var workoutScreens = 0

  public init() {}

  public var workoutVisible: Bool { workoutScreens > 0 }

  public mutating func workoutAppeared() {
    workoutScreens += 1
    lastShake = nil
  }

  public mutating func workoutDisappeared() {
    workoutScreens = max(0, workoutScreens - 1)
    lastShake = nil
  }

  /// Ghi một lần lắc lúc `now`; trả `true` khi nên mở form.
  public mutating func shake(at now: Date) -> Bool {
    guard !workoutVisible else {
      lastShake = nil
      return false
    }
    if let last = lastShake, now >= last, now.timeIntervalSince(last) <= Self.window {
      lastShake = nil
      return true
    }
    lastShake = now
    return false
  }
}

import Foundation

/// What the finish scene tells about a workout: the single biggest thing that happened, never a list.
///
/// Chuyện lớn nhất của buổi vừa xong (22/12, đề xuất Koa 3.1). Trước đây buổi thường, kỷ lục, buổi đầu
/// tiên và lên hạng cùng nhận một cảnh. Thứ tự: hiếm hơn thì đứng trước. Buổi thường có cảnh ngắn.
public enum KoaFinishStory: String, Sendable, CaseIterable {
  case rankUp, first, fullWeek, record, tierUp, comeback, usual

  /// The facts already computed for the summary screen. `nil` history leaves everything but `record` false.
  ///
  /// Các sự thật màn tổng kết đã tính; chưa đọc được lịch sử thì chỉ biết có kỷ lục hay không.
  public struct Facts: Sendable, Hashable {
    public var rankUp = false
    public var first = false
    public var fullWeek = false
    public var record = false
    public var tierUp = false
    public var comeback = false
    public init() {}
  }

  public static func pick(_ f: Facts) -> KoaFinishStory {
    if f.rankUp { return .rankUp }
    if f.first { return .first }
    if f.fullWeek { return .fullWeek }
    if f.record { return .record }
    if f.tierUp { return .tierUp }
    return f.comeback ? .comeback : .usual
  }

  /// The full celebration is for a milestone; an ordinary session gets the short scene.
  public var scene: KoaReaction.Scene { self == .usual ? .doneBrief : .done }
}

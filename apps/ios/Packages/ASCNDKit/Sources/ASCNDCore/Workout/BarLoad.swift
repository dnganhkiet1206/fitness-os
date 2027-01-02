import Foundation

/// Plates on a barbell: what sits on each side for a total weight, and the fewest plates to touch when the next lifter
/// needs a different weight.
///
/// Bánh tạ trên thanh đòn: mỗi bên lắp gì cho một mức tạ, và đổi sang mức khác thì tháo / lắp ít bánh nhất. Xếp từ
/// trong ra ngoài, bánh lớn ở trong. Chỉ tính theo đơn vị đang hiện (kg hay lb), không đổi đơn vị.
public enum BarLoad {
  /// Thanh đòn Olympic: 20 kg / 45 lb.
  public static func bar(_ unit: WeightUnit) -> Double { unit == .lbs ? 45 : 20 }

  /// Bánh thường có ở phòng gym, lớn trước. Không có bánh 25 kg vì nhiều phòng không có.
  public static func plates(_ unit: WeightUnit) -> [Double] {
    unit == .lbs ? [45, 35, 25, 10, 5, 2.5] : [20, 15, 10, 5, 2.5, 1.25]
  }

  /// Bánh mỗi bên cho tổng `total`. `nil`: nhẹ hơn thanh đòn, hay không chia được bằng bánh có sẵn.
  public static func perSide(_ total: Double, unit: WeightUnit) -> [Double]? {
    fill((total - bar(unit)) / 2, max: .infinity, unit: unit)
  }

  public struct Change: Sendable, Hashable {
    /// Bánh giữ nguyên, từ trong ra.
    public let keep: [Double]
    /// Bánh tháo ra, từ ngoài vào: đúng thứ tự tay làm.
    public let remove: [Double]
    /// Bánh lắp thêm, từ trong ra.
    public let add: [Double]
    /// Đã lắp sẵn, không phải đổi gì.
    public init(loaded: [Double]) { self.init(keep: loaded, remove: [], add: []) }
    init(keep: [Double], remove: [Double], add: [Double]) { (self.keep, self.remove, self.add) = (keep, remove, add) }
    public var after: [Double] { keep + add }
    public var isEmpty: Bool { remove.isEmpty && add.isEmpty }
  }

  /// Từ các bánh đang lắp sang tổng `total`: giữ nguyên phần trong, chọn cách phải đụng vào ít bánh nhất.
  public static func change(from now: [Double], to total: Double, unit: WeightUnit) -> Change? {
    let side = (total - bar(unit)) / 2
    var best: Change?
    for kept in 0...now.count {
      let keep = Array(now.prefix(kept))
      guard let add = fill(side - keep.reduce(0, +), max: keep.last ?? .infinity, unit: unit) else { continue }
      let option = Change(keep: keep, remove: now.dropFirst(kept).reversed(), add: add)
      if best.map({ option.remove.count + option.add.count <= $0.remove.count + $0.add.count }) ?? true { best = option }
    }
    return best
  }

  private static func fill(_ side: Double, max: Double, unit: WeightUnit) -> [Double]? {
    // 1000 kg mỗi bên là số gõ nhầm, không phải một thanh đòn.
    guard side.isFinite, side > -0.001, side < 1000 else { return nil }
    var left = side
    var out: [Double] = []
    for plate in plates(unit) where plate <= max {
      while left > plate - 0.001 {
        out.append(plate)
        left -= plate
      }
    }
    return abs(left) < 0.001 ? out : nil
  }
}

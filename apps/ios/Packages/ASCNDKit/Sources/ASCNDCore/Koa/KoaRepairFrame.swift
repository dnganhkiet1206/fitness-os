import Foundation

extension KoaRepairScene.Camera {
  /// Where the room lands on screen for one camera pose: zoom by `z` around (`fx`, `fy`), move by (`dx`, `dy`), then
  /// roll around the middle of the screen. The room picture is exactly as large as the screen, so a rolled or shaken
  /// frame needs extra zoom and a tighter focus range, otherwise an empty wedge shows at a corner.
  /// `scene` is the width of the picture in the middle of a wide screen (`StudioTall.Wide`), where wall and floor go on
  /// to both edges; by default the picture is as wide as the screen.
  ///
  /// Khung máy của đoạn diễn trên màn `width` × `height` (điểm). 21/12: trước đây chỉ phóng bù 2% mỗi độ nghiêng, trên
  /// màn dài 19,5:9 thiếu nhiều (nghiêng 7° cần ×1,26) nên hở vệt đen ở mép lúc Koa bực, mạng nhện rơi và bọt trào.
  public struct Frame: Sendable, Hashable {
    public var fx: Double, fy: Double, z: Double, dx: Double, dy: Double
    /// Góc nghiêng (radian) và nửa màn.
    var roll: Double, cx: Double, cy: Double

    /// Điểm của phòng (toạ độ màn khi máy đứng yên) sau máy quay.
    public func project(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
      let px = fx + (x - fx) * z + dx - cx, py = fy + (y - fy) * z + dy - cy
      return (cx + px * cos(roll) - py * sin(roll), cy + px * sin(roll) + py * cos(roll))
    }

    /// Ngược lại: điểm trên màn đang thấy chỗ nào của phòng.
    public func unproject(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
      let qx = x - cx, qy = y - cy
      let px = qx * cos(roll) + qy * sin(roll) + cx, py = -qx * sin(roll) + qy * cos(roll) + cy
      return (fx + (px - dx - fx) / z, fy + (py - dy - fy) / z)
    }
  }

  /// `drop`: phòng hạ xuống bao nhiêu điểm trên màn dài. `scene`: bề ngang tranh ở giữa màn rộng (mặc định cả màn).
  public func frame(width w: Double, height h: Double, drop: Double, scene: Double? = nil) -> Frame {
    let k = (scene ?? w) / StudioScene.width, left = (w - (scene ?? w)) / 2, a = roll * .pi / 180
    let sx = shake * k * KoaRepairScene.zoom, sy = 0.5 * sx
    // nửa khung phải phủ: hình chữ nhật của màn sau khi xoay, cộng độ rung
    let hw = (w * abs(cos(a)) + h * abs(sin(a))) / 2 + abs(sx)
    let hh = (h * abs(cos(a)) + w * abs(sin(a))) / 2 + abs(sy)
    let z = max(1, zoom, 2 * hw / w, 2 * hh / h)
    let c = KoaRepairScene.shown(x, y)
    let fx = min(w - hw / z, max(hw / z, left + c.x * k))
    let fy = min(h - hh / z, max(hh / z, drop + c.y * k))
    return Frame(fx: fx, fy: fy, z: z, dx: w / 2 - fx + sx, dy: h / 2 - fy + sy, roll: a, cx: w / 2, cy: h / 2)
  }
}

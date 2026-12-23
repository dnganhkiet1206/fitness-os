import AVFoundation
import UIKit
import Vision

/// What the on-device spotter concludes about the scene: whether it looks like food and whether it is
/// too dark. Where the dish is comes separately, every frame, through `onTrack`.
///
/// Kết luận về cảnh (Kiệt 11/12): có giống đồ ăn không, có tối quá không. Không đặt tên món (Kiệt 11/12
/// bỏ: nhãn chung của Vision dễ sai với món Việt). Vị trí món đi riêng, theo từng khung hình.
struct FoodSpot: Equatable, Sendable {
  var food: Bool
  var dark: Bool
}

/// On-device food spotting with Apple Vision (no network, no AI credits). About three times a second
/// it classifies the frame ("is this food") and finds salient objects ("where"), and picks ONE target
/// — the object nearest the middle, switching to a far one only after it holds still ~1 s. Between
/// those passes a `VNTrackObjectRequest` follows the target on every frame, so the box moves like the
/// iOS Camera subject box instead of jumping. It only guides the camera; nothing is sent to the AI.
///
/// Nhận diện món trên máy: dò ~3 lần/giây, bám vật theo từng khung hình (Kiệt 11/12: "mượt như camera
/// của iOS"). Chỉ để hỗ trợ ngắm / lấy nét; không gửi gì cho AI.
final class FoodSpotter: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
  /// Vision labels (`VNClassifyImageRequest` taxonomy) that mean "a dish or something to eat".
  static let foodLabels: Set<String> = [
    "food", "fruit", "vegetable", "dessert", "salad", "soup", "rice", "bread", "meat", "sushi", "pizza",
    "sandwich", "egg", "cake", "pasta", "ramen", "dumpling", "curry", "seafood", "fish", "steak", "burrito",
    "taco", "hamburger", "fries", "sausage", "bacon", "pancake", "baked_goods", "pastry", "cookie", "pie",
    "oatmeal", "cereal", "yogurt", "cheese", "ice_cream", "nut", "banana", "apple",
    // Đồ uống cũng được AI tính (11/12: lon Coca không được nhận vì thiếu các nhãn này).
    "drink", "soda", "juice", "coffee", "tea_drink", "smoothie", "milkshake", "beer", "wine", "cocktail", "liquor",
  ]
  /// Classification confidence above which the framed area counts as food. Measured on iPhone (11/12):
  /// a can of soda on a busy desk scored 0.10–0.21 for `drink` over the whole frame, so the score is
  /// taken over the viewfinder area (portrait-oriented) and the bar is 0.15.
  static let threshold: Float = 0.15
  /// Vùng giữa khung ngắm (gốc dưới trái, ảnh đã dựng thẳng) — nơi người dùng đặt món.
  private static let viewfinder = CGRect(x: 0.08, y: 0.22, width: 0.84, height: 0.56)

  let queue = DispatchQueue(label: "ascnd.food-spotter", qos: .userInitiated)
  /// Chỉ đọc / ghi trên `queue`.
  private var lastRun = Date.distantPast
  private var smoothed: Float = 0
  private var spotFood = false
  private var dark = false
  /// Bám vật giữa các lần dò. Toạ độ Vision (gốc dưới trái, hướng cảm biến `.up`).
  private var sequence = VNSequenceRequestHandler()
  private var tracker: VNTrackObjectRequest?
  private var candidate: CGRect?
  private var candidateHits = 0
  /// Chiều dựng ảnh cho phần phân loại; cầm dọc là `.right`.
  private var upright = CGImagePropertyOrientation.right
  private let onSpot: @MainActor @Sendable (FoodSpot) -> Void
  /// Khung của vật đang bám, mỗi khung hình (toạ độ thiết bị, gốc trên trái), `nil` khi không bám gì.
  private let onTrack: @MainActor @Sendable (CGRect?) -> Void

  init(
    onSpot: @escaping @MainActor @Sendable (FoodSpot) -> Void,
    onTrack: @escaping @MainActor @Sendable (CGRect?) -> Void
  ) {
    self.onSpot = onSpot
    self.onTrack = onTrack
  }

  /// How to stand a camera frame upright when the preview is turned by this many degrees clockwise.
  static func orientation(turnedBy angle: CGFloat) -> CGImagePropertyOrientation {
    switch Int(angle.rounded()) % 360 {
    case 0: .up
    case 180: .down
    case 270: .left
    default: .right
    }
  }

  /// Máy xoay: từ khung sau phân loại theo chiều mới.
  func turn(to angle: CGFloat) {
    let upright = Self.orientation(turnedBy: angle)
    queue.async { self.upright = upright }
  }

  func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
    guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    var box = track(pixels)
    let now = Date()
    if now.timeIntervalSince(lastRun) > 0.33 {
      lastRun = now
      box = detect(pixels, tracked: box)
    }
    let report = onTrack
    let flipped = box.map { CGRect(x: $0.minX, y: 1 - $0.maxY, width: $0.width, height: $0.height) }
    Task { @MainActor in report(flipped) }
  }

  /// Một bước bám vật trên khung này; mất dấu (độ tin < 0,3) thì bỏ.
  private func track(_ pixels: CVPixelBuffer) -> CGRect? {
    guard let tracker else { return nil }
    try? sequence.perform([tracker], on: pixels, orientation: .up)
    guard let seen = tracker.results?.first as? VNDetectedObjectObservation, seen.confidence > 0.3 else {
      self.tracker = nil
      return nil
    }
    tracker.inputObservation = seen
    return seen.boundingBox
  }

  /// Bắt đầu bám một vật mới (bộ bám mới, xoá bộ cũ).
  private func seed(_ box: CGRect) {
    sequence = VNSequenceRequestHandler()
    let request = VNTrackObjectRequest(detectedObjectObservation: VNDetectedObjectObservation(boundingBox: box))
    request.trackingLevel = .fast
    tracker = request
  }

  /// Lượt dò: có phải đồ ăn, tối không, và chọn / sửa vật đang bám. Trả về khung bám sau lượt dò.
  private func detect(_ pixels: CVPixelBuffer, tracked: CGRect?) -> CGRect? {
    // Phân loại trên ảnh dựng thẳng (camera sau cầm dọc = `.right`), cả khung lẫn riêng vùng khung ngắm;
    // vị trí vật (độ nổi bật) giữ hướng cảm biến `.up` để khớp toạ độ lấy nét / lớp xem trước.
    let whole = VNClassifyImageRequest()
    let framed = VNClassifyImageRequest()
    framed.regionOfInterest = Self.viewfinder
    try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: upright).perform([whole, framed])
    let salient = VNGenerateObjectnessBasedSaliencyImageRequest()
    try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up).perform([salient])
    let score = ((whole.results ?? []) + (framed.results ?? []))
      .filter { Self.foodLabels.contains($0.identifier) }.map(\.confidence).max() ?? 0
    // Làm mượt để trạng thái không nhấp nháy giữa "thấy" / "chưa thấy" theo từng khung.
    smoothed = smoothed * 0.5 + score * 0.5
    // Ngưỡng có độ trễ: vào "thấy món" ở 0,15, chỉ ra khi xuống dưới 0,08 — không nhấp nháy ở sát ngưỡng.
    let food = spotFood ? smoothed >= Self.threshold * 0.55 : smoothed >= Self.threshold
    let dark = Self.luma(pixels) < 0.16
    if food != spotFood || dark != self.dark {
      spotFood = food
      self.dark = dark
      let spot = FoodSpot(food: food, dark: dark)
      let report = onSpot
      Task { @MainActor in report(spot) }
    }
    guard food else {
      tracker = nil
      candidate = nil
      return nil
    }
    // Vật nổi bật gần giữa khung nhất (bỏ vật quá nhỏ).
    let objects: [VNRectangleObservation] = salient.results?.first?.salientObjects ?? []
    let pick: CGRect? = objects.map(\.boundingBox)
      .filter { (b: CGRect) -> Bool in b.width * b.height > 0.02 }
      .min { (a: CGRect, b: CGRect) -> Bool in hypot(a.midX - 0.5, a.midY - 0.5) < hypot(b.midX - 0.5, b.midY - 0.5) }
    guard let pick else { return tracked }
    guard let tracked else {
      seed(pick)
      return pick
    }
    if hypot(pick.midX - tracked.midX, pick.midY - tracked.midY) > 0.2 {
      // Vật khác ở xa: chỉ đổi khi nó đứng yên đủ 3 lượt dò (~1 s).
      if let c = candidate, hypot(c.midX - pick.midX, c.midY - pick.midY) < 0.1 {
        candidateHits += 1
      } else {
        candidate = pick
        candidateHits = 1
      }
      guard candidateHits >= 3 else { return tracked }
      candidate = nil
      seed(pick)
      return pick
    }
    candidate = nil
    // Cùng vật: nắn bộ bám về giữa chừng khung dò được (bộ bám hay trôi dần, vùng nổi bật thì rung).
    let fixed = CGRect(
      x: (tracked.minX + pick.minX) / 2, y: (tracked.minY + pick.minY) / 2,
      width: (tracked.width + pick.width) / 2, height: (tracked.height + pick.height) / 2)
    seed(fixed)
    return fixed
  }

  /// Độ sáng trung bình (0…1) của khung BGRA, lấy mẫu một lưới 24 × 24 điểm.
  private static func luma(_ buffer: CVPixelBuffer) -> Float {
    guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { return 1 }
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { return 1 }
    let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
    let row = CVPixelBufferGetBytesPerRow(buffer)
    var sum: Float = 0
    let n = 24
    for j in 0..<n {
      for i in 0..<n {
        let p = base + (j * h / n) * row + (i * w / n) * 4
        sum += 0.0722 * Float(p[0]) + 0.7152 * Float(p[1]) + 0.2126 * Float(p[2])
      }
    }
    return sum / Float(n * n) / 255
  }
}

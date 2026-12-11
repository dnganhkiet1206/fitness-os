import AVFoundation
import UIKit
import Vision

/// What the on-device spotter sees in one camera frame: whether it looks like food, where the main
/// objects are (boxes in capture-device coordinates — normalized, top-left origin, sensor
/// orientation, the space `AVCaptureVideoPreviewLayer.layerRectConverted(fromMetadataOutputRect:)`
/// and `focusPointOfInterest` use), and whether the scene is too dark.
///
/// Kết quả nhận diện trên máy cho một khung hình camera (Kiệt 11/12): có giống đồ ăn không, vật chính
/// nằm đâu, cảnh có tối quá không. Không đặt tên món (Kiệt 11/12 bỏ: nhãn chung của Vision dễ sai với
/// món Việt và có thể khác tên AI trả về).
struct FoodSpot: Equatable, Sendable {
  var food: Bool
  var boxes: [CGRect]
  var dark: Bool
}

/// On-device food spotting with Apple Vision (no network, no AI credits): image classification for
/// "is this food", objectness saliency for "where" — at most ~3 frames a second on its own queue,
/// reported on the main actor. It only guides the camera (framing, focus, the ready state); nothing
/// it finds is sent to the AI.
///
/// Nhận diện món ngay trên máy bằng Vision của Apple, chỉ để hỗ trợ ngắm / lấy nét; không gửi gì cho AI.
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
  /// Vùng giữa khung ngắm (gốc dưới trái, ảnh đã dựng dọc) — nơi người dùng đặt món.
  private static let viewfinder = CGRect(x: 0.08, y: 0.22, width: 0.84, height: 0.56)

  let queue = DispatchQueue(label: "ascnd.food-spotter", qos: .userInitiated)
  /// Chỉ đọc / ghi trên `queue`.
  private var lastRun = Date.distantPast
  private var smoothed: Float = 0
  private var food = false
  private let onSpot: @MainActor @Sendable (FoodSpot) -> Void

  init(onSpot: @escaping @MainActor @Sendable (FoodSpot) -> Void) {
    self.onSpot = onSpot
  }

  func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
    let now = Date()
    guard now.timeIntervalSince(lastRun) > 0.33, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    lastRun = now
    // Phân loại trên ảnh dựng dọc (camera sau cầm dọc = `.right`), cả khung lẫn riêng vùng khung ngắm;
    // vị trí vật (độ nổi bật) giữ hướng cảm biến `.up` để khớp toạ độ lấy nét / lớp xem trước.
    let whole = VNClassifyImageRequest()
    let framed = VNClassifyImageRequest()
    framed.regionOfInterest = Self.viewfinder
    try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .right).perform([whole, framed])
    let salient = VNGenerateObjectnessBasedSaliencyImageRequest()
    try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up).perform([salient])
    let score = ((whole.results ?? []) + (framed.results ?? []))
      .filter { Self.foodLabels.contains($0.identifier) }.map(\.confidence).max() ?? 0
    // Làm mượt để trạng thái không nhấp nháy giữa "thấy" / "chưa thấy" theo từng khung.
    smoothed = smoothed * 0.5 + score * 0.5
    // Ngưỡng có độ trễ: vào "thấy món" ở 0,15, chỉ ra khi xuống dưới 0,08 — không nhấp nháy ở sát ngưỡng.
    food = food ? smoothed >= Self.threshold * 0.55 : smoothed >= Self.threshold
    let food = self.food
    let objects: [VNRectangleObservation] = salient.results?.first?.salientObjects ?? []
    let boxes: [CGRect] = objects.map(\.boundingBox)
      .filter { (b: CGRect) -> Bool in b.width * b.height > 0.01 }
      .map { (b: CGRect) -> CGRect in CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height) }
    let spot = FoodSpot(food: food, boxes: food ? Array(boxes.prefix(3)) : [], dark: Self.luma(pixels) < 0.16)
    let report = onSpot
    Task { @MainActor in report(spot) }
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

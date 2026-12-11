import AVFoundation
import UIKit
import Vision

/// What the on-device spotter sees in one camera frame: whether it looks like food, each dish it can
/// place (box in capture-device coordinates — normalized, top-left origin, sensor orientation, the
/// space `AVCaptureVideoPreviewLayer.layerRectConverted(fromMetadataOutputRect:)` and
/// `focusPointOfInterest` use — with a Vision label when one fits), and whether the scene is dark.
///
/// Kết quả nhận diện trên máy cho một khung hình camera (Kiệt 11/12): có giống đồ ăn không, từng món
/// đặt được chỗ (kèm nhãn nếu có), và cảnh có tối quá không.
struct FoodSpot: Equatable, Sendable {
  struct Dish: Equatable, Sendable {
    var box: CGRect
    /// Nhãn Vision (`rice`, `meat`…), nil khi vật ấy không giống món nào trong `FoodSpotter.foodLabels`.
    var label: String?
  }

  var food: Bool
  var dishes: [Dish]
  var dark: Bool

  /// Khung của món lớn nhất (để lấy nét).
  var main: CGRect? { dishes.max { $0.box.width * $0.box.height < $1.box.width * $1.box.height }?.box }
  /// Nhãn khác nhau của các món, theo thứ tự — gửi kèm `scan-food` làm gợi ý.
  var labels: [String] {
    var out: [String] = []
    for d in dishes { if let l = d.label, !out.contains(l) { out.append(l) } }
    return out
  }
}

/// On-device food spotting with Apple Vision (no network, no AI credits): image classification for
/// "is this food", objectness saliency for "where", and a classification of each salient region for
/// "what" — at most ~3 frames a second, on its own queue, reported on the main actor. Also prepares a
/// captured photo for `scan-food`: cropped around the food, with the labels as weak hints.
///
/// Nhận diện món ngay trên máy bằng Vision của Apple: cả khung để biết "có phải đồ ăn", độ nổi bật để
/// biết "ở đâu", phân loại từng vùng để biết "món gì". Không gửi gì lên mạng.
final class FoodSpotter: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
  /// Vision labels (`VNClassifyImageRequest` taxonomy) that mean "a dish or something to eat". Each has a
  /// `sf.tag.<label>` string. Most specific first: a region tagged both `rice` and `food` shows `rice`.
  static let foodLabels: [String] = [
    "rice", "ramen", "pasta", "dumpling", "sushi", "curry", "soup", "salad", "steak", "meat", "fish", "seafood",
    "egg", "sausage", "bacon", "bread", "sandwich", "hamburger", "pizza", "taco", "burrito", "fries", "pancake",
    "cake", "cookie", "pie", "pastry", "baked_goods", "ice_cream", "yogurt", "cheese", "oatmeal", "cereal",
    "banana", "apple", "fruit", "vegetable", "nut", "dessert", "food",
  ]
  private static let labelSet = Set(foodLabels)
  /// Classification confidence above which a frame (or a region) counts as food.
  static let threshold: Float = 0.3

  let queue = DispatchQueue(label: "ascnd.food-spotter", qos: .userInitiated)
  /// Chỉ đọc / ghi trên `queue`.
  private var lastRun = Date.distantPast
  private var smoothed: Float = 0
  private let onSpot: @MainActor @Sendable (FoodSpot) -> Void

  init(onSpot: @escaping @MainActor @Sendable (FoodSpot) -> Void) {
    self.onSpot = onSpot
  }

  func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
    let now = Date()
    guard now.timeIntervalSince(lastRun) > 0.33, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    lastRun = now
    let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
    let look = Self.look(handler)
    // Làm mượt để chip không nhấp nháy giữa "thấy" / "chưa thấy" theo từng khung.
    smoothed = smoothed * 0.5 + look.score * 0.5
    let spot = FoodSpot(
      food: smoothed >= Self.threshold, dishes: smoothed >= Self.threshold ? look.dishes : [],
      dark: Self.luma(pixels) < 0.16)
    let report = onSpot
    Task { @MainActor in report(spot) }
  }

  /// One pass of Vision over an image: food score for the whole frame, and up to three salient
  /// regions (top-left origin) each with its most specific food label, if any.
  static func look(_ handler: VNImageRequestHandler) -> (score: Float, dishes: [FoodSpot.Dish]) {
    let classify = VNClassifyImageRequest()
    let salient = VNGenerateObjectnessBasedSaliencyImageRequest()
    try? handler.perform([classify, salient])
    let score = bestFood(classify.results ?? [])?.confidence ?? 0
    let objects: [VNRectangleObservation] = salient.results?.first?.salientObjects ?? []
    let boxes: [CGRect] = objects.map(\.boundingBox).filter { (b: CGRect) -> Bool in b.width * b.height > 0.01 }
    let regions: [CGRect] = Array(
      boxes.sorted { (a: CGRect, b: CGRect) -> Bool in a.width * a.height > b.width * b.height }.prefix(3))
    // Phân loại riêng từng vùng (vùng quan tâm của Vision, gốc dưới trái như `boundingBox`).
    let perRegion = regions.map { r -> VNClassifyImageRequest in
      let q = VNClassifyImageRequest()
      q.regionOfInterest = r
      return q
    }
    if !perRegion.isEmpty { try? handler.perform(perRegion) }
    let dishes = zip(regions, perRegion).map { r, q in
      FoodSpot.Dish(
        box: CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height),
        label: bestFood(q.results ?? []).map(\.label))
    }
    return (score, dishes)
  }

  /// Nhãn đồ ăn cụ thể nhất vượt ngưỡng (theo thứ tự `foodLabels`), và độ tin cao nhất của nhóm đồ ăn.
  private static func bestFood(_ results: [VNClassificationObservation]) -> (label: String, confidence: Float)? {
    let hits = results.filter { labelSet.contains($0.identifier) && $0.confidence >= threshold }
    guard let top = hits.map(\.confidence).max() else { return nil }
    let label = foodLabels.first { l in hits.contains { $0.identifier == l } } ?? "food"
    return (label, top)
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

  /// A photo ready for `scan-food`: upright, cropped around what Vision finds salient (all regions
  /// together plus a 12% margin) when it looks like food and the food leaves room to crop, and the
  /// Vision food labels to send as weak hints.
  ///
  /// Ảnh sẵn sàng gửi AI: dựng đứng, cắt quanh món (gộp mọi vùng nổi bật, chừa lề 12%) nếu thấy đồ ăn
  /// và món chiếm 12–70% ảnh; kèm nhãn Vision làm gợi ý.
  static func prepare(_ image: UIImage, crop: Bool) -> (image: UIImage, hints: [String]) {
    let format = UIGraphicsImageRendererFormat()
    format.scale = image.scale
    format.opaque = true
    let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: image.size))
    }
    guard let cg = upright.cgImage else { return (image, []) }
    let look = look(VNImageRequestHandler(cgImage: cg, orientation: .up))
    let food = look.score >= threshold
    let hints = food ? FoodSpot(food: true, dishes: look.dishes, dark: false).labels : []
    guard crop, food, var union = look.dishes.first?.box else { return (upright, hints) }
    for d in look.dishes.dropFirst() { union = union.union(d.box) }
    union = union.insetBy(dx: -union.width * 0.12, dy: -union.height * 0.12)
      .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    // Món đã chiếm phần lớn khung (hoặc vùng quá nhỏ, dễ cắt mất món phụ) thì không cắt.
    let area = union.width * union.height
    guard area < 0.7, area > 0.12 else { return (upright, hints) }
    let w = CGFloat(cg.width), h = CGFloat(cg.height)
    let rect = CGRect(x: union.minX * w, y: union.minY * h, width: union.width * w, height: union.height * h).integral
    guard let cropped = cg.cropping(to: rect) else { return (upright, hints) }
    return (UIImage(cgImage: cropped, scale: upright.scale, orientation: .up), hints)
  }
}

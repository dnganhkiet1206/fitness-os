import AVFoundation
import UIKit
import Vision

/// What the on-device spotter sees in one camera frame: whether it looks like food, and the main
/// object's box in capture-device coordinates (normalized, top-left origin, sensor orientation — the
/// space `AVCaptureVideoPreviewLayer.layerRectConverted(fromMetadataOutputRect:)` and
/// `focusPointOfInterest` use).
///
/// Kết quả nhận diện trên máy cho một khung hình camera (Kiệt 11/12: "nhận diện món ăn trong chế độ
/// chụp đồ ăn để AI nhận dạng chính xác hơn"): có giống đồ ăn không, và khung của vật chính.
struct FoodSpot: Equatable, Sendable {
  var food: Bool
  var box: CGRect?
}

/// On-device food spotting with Apple Vision (no network, no AI credits): image classification for
/// "is this food", objectness saliency for "where is it". Runs on its own queue, at most ~3 frames
/// a second, and reports on the main actor. Also crops a captured photo around the food before it
/// goes to `scan-food`, so the model sees the dish larger and less background.
///
/// Nhận diện món ngay trên máy bằng Vision của Apple: phân loại ảnh để biết "có phải đồ ăn", độ nổi
/// bật của vật để biết "món ở đâu". Không gửi gì lên mạng.
final class FoodSpotter: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
  /// Vision labels (`VNClassifyImageRequest` taxonomy) that mean "a dish or something to eat".
  static let foodLabels: Set<String> = [
    "food", "fruit", "vegetable", "dessert", "salad", "soup", "rice", "bread", "meat", "sushi", "pizza",
    "sandwich", "egg", "cake", "pasta", "ramen", "dumpling", "curry", "seafood", "fish", "steak", "burrito",
    "taco", "hamburger", "fries", "sausage", "bacon", "pancake", "baked_goods", "pastry", "cookie", "pie",
    "oatmeal", "cereal", "yogurt", "cheese", "ice_cream", "nut", "banana", "apple",
  ]
  /// Classification confidence above which a frame counts as food.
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
    let (score, box) = Self.look(handler)
    // Làm mượt để chip không nhấp nháy giữa "thấy" / "chưa thấy" theo từng khung.
    smoothed = smoothed * 0.5 + score * 0.5
    let spot = FoodSpot(food: smoothed >= Self.threshold, box: box)
    let report = onSpot
    Task { @MainActor in report(spot) }
  }

  /// Food score (0…1) and the largest salient object's box (top-left origin) for one image.
  static func look(_ handler: VNImageRequestHandler) -> (Float, CGRect?) {
    let classify = VNClassifyImageRequest()
    let salient = VNGenerateObjectnessBasedSaliencyImageRequest()
    try? handler.perform([classify, salient])
    let score = (classify.results ?? [])
      .filter { foodLabels.contains($0.identifier) }
      .map(\.confidence)
      .max() ?? 0
    let objects = (salient.results?.first?.salientObjects ?? []).map(\.boundingBox)
    let box = objects.max { $0.width * $0.height < $1.width * $1.height }
      .map { CGRect(x: $0.minX, y: 1 - $0.maxY, width: $0.width, height: $0.height) }
    return (score, box)
  }

  /// Crops a captured food photo around what Vision finds salient (all objects together, plus a
  /// margin), so the dish fills more of the image `scan-food` reads. Returns the photo unchanged
  /// when nothing looks like food, or the food already fills most of the frame.
  ///
  /// Cắt ảnh quanh món (gộp mọi vật nổi bật, chừa lề 12%) trước khi gửi AI; không thấy đồ ăn hoặc
  /// món đã chiếm gần hết ảnh thì giữ nguyên.
  static func cropToFood(_ image: UIImage) -> UIImage {
    let upright = UIGraphicsImageRenderer(size: image.size, format: rendererFormat(image)).image { _ in
      image.draw(in: CGRect(origin: .zero, size: image.size))
    }
    guard let cg = upright.cgImage else { return image }
    let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
    let classify = VNClassifyImageRequest()
    let salient = VNGenerateObjectnessBasedSaliencyImageRequest()
    try? handler.perform([classify, salient])
    let score = (classify.results ?? []).filter { foodLabels.contains($0.identifier) }.map(\.confidence).max() ?? 0
    let boxes = (salient.results?.first?.salientObjects ?? []).map(\.boundingBox)
    guard score >= threshold, var union = boxes.first else { return image }
    for b in boxes.dropFirst() { union = union.union(b) }
    // Lề 12% mỗi phía, rồi giữ trong ảnh.
    union = union.insetBy(dx: -union.width * 0.12, dy: -union.height * 0.12)
      .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    // Món đã chiếm phần lớn khung (hoặc khung quá nhỏ, dễ cắt mất món phụ) thì không cắt.
    let area = union.width * union.height
    guard area < 0.7, area > 0.12 else { return image }
    let w = CGFloat(cg.width), h = CGFloat(cg.height)
    let rect = CGRect(x: union.minX * w, y: (1 - union.maxY) * h, width: union.width * w, height: union.height * h)
      .integral
    guard let cropped = cg.cropping(to: rect) else { return image }
    return UIImage(cgImage: cropped, scale: upright.scale, orientation: .up)
  }

  private static func rendererFormat(_ image: UIImage) -> UIGraphicsImageRendererFormat {
    let f = UIGraphicsImageRendererFormat()
    f.scale = image.scale
    f.opaque = true
    return f
  }
}

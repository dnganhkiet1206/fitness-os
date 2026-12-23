import ASCNDCore
import Foundation
import Vision

/// Reads the signals of one photo with Apple Vision. No UIKit here on purpose: the same file compiles on a Mac, which is
/// how the limits in `BodyCheck.screen` were measured on sample photos (the simulator has no real models).
///
/// Đọc điểm nhận diện của một ảnh. Tệp này cố ý không dùng UIKit để biên dịch được trên Mac và đo với ảnh mẫu.
enum BodyPhotoSignals {
  private static let drawn: Set<String> = ["illustrations", "painting"]
  private static let models: Set<String> = ["statue", "doll", "figurine", "toy", "stuffed_animals"]

  static func read(_ image: CGImage, _ orientation: CGImagePropertyOrientation) -> BodyCheck.PhotoSignals? {
    let labels = VNClassifyImageRequest()
    let bodies = VNDetectHumanBodyPoseRequest()
    let faces = VNDetectFaceRectanglesRequest()
    // Mỗi câu hỏi chạy riêng: một mô hình thiếu (máy ảo không có mô hình dò khớp) không được kéo hỏng các câu còn lại.
    let handler = VNImageRequestHandler(cgImage: image, orientation: orientation)
    func answered(_ r: VNRequest) -> Bool { (try? handler.perform([r])) != nil }
    guard answered(labels), let seen = labels.results, !seen.isEmpty else { return nil }
    let found = answered(bodies) ? bodies.results : nil
    let face = answered(faces) ? faces.results?.map { Double($0.boundingBox.height) }.max() : nil
    func score(_ names: Set<String>) -> Double {
      seen.filter { names.contains($0.identifier) }.map { Double($0.confidence) }.max() ?? 0
    }
    return BodyCheck.PhotoSignals(
      figures: found?.compactMap(figure), face: face ?? 0,
      person: score(["people", "adult"]), drawn: score(drawn), model: score(models), jacket: score(["jacket"]))
  }

  private static func figure(_ body: VNHumanBodyPoseObservation) -> BodyCheck.PhotoSignals.Figure? {
    guard let points = try? body.recognizedPoints(.all) else { return nil }
    func mean(_ a: VNHumanBodyPoseObservation.JointName, _ b: VNHumanBodyPoseObservation.JointName) -> Double {
      Double((points[a]?.confidence ?? 0) + (points[b]?.confidence ?? 0)) / 2
    }
    let ys = points.values.filter { $0.confidence > 0.1 }.map(\.location.y)
    guard let low = ys.min(), let high = ys.max() else { return nil }
    return .init(shoulders: mean(.leftShoulder, .rightShoulder), hips: mean(.leftHip, .rightHip), height: high - low)
  }
}

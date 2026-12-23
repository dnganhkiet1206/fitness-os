import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Looks at a progress photo with the phone's own image recognition and says whether it is worth estimating body fat
/// from: a real person, alone, with the whole torso in view (`BodyCheck.screen`). Nothing leaves the phone here.
///
/// Xem ảnh tiến trình bằng bộ nhận diện có sẵn trên máy, trước khi gửi cho AI (Kiệt 23/12: chỉ nhận cơ thể thật). Ảnh
/// không rời máy ở bước này và không tốn lượt AI.
enum BodyPhotoScreener {
  /// `nil` = không có gì sai rõ ràng, hoặc máy không nhận diện được (khi ấy để máy chủ quyết).
  static func rejection(_ image: UIImage) async -> BodyCheck.Rejection? {
    #if targetEnvironment(simulator)
    // Máy ảo không có mô hình thật: mọi ảnh đều ra cùng một bộ điểm ("bầu trời đêm"), nên bỏ qua lớp này.
    // `-uiTestScreenReject notReal`: xem lời báo của lớp này trên máy ảo.
    return UserDefaults.standard.string(forKey: "uiTestScreenReject").flatMap(BodyCheck.Rejection.init(rawValue:))
    #else
    guard let cg = image.cgImage else { return nil }
    let up = CGImagePropertyOrientation(image.imageOrientation)
    return await Task.detached(priority: .userInitiated) { BodyPhotoSignals.read(cg, up).flatMap(BodyCheck.screen) }.value
    #endif
  }
}

extension CGImagePropertyOrientation {
  fileprivate init(_ o: UIImage.Orientation) {
    self =
      switch o {
      case .up: .up
      case .upMirrored: .upMirrored
      case .down: .down
      case .downMirrored: .downMirrored
      case .left: .left
      case .leftMirrored: .leftMirrored
      case .right: .right
      case .rightMirrored: .rightMirrored
      @unknown default: .up
      }
  }
}

/// The rules for a photo the AI may estimate, as a short list; the one a photo breaks is marked and explained.
///
/// Bốn điều kiện của ảnh ước tính được. Ảnh hỏng ở điều nào thì điều ấy được đánh dấu và nói lý do.
struct BodyPhotoRules: View {
  var broken: BodyCheck.Rejection?

  private enum Rule: CaseIterable {
    case person, torso, clothes, light

    var text: LocalizedStringKey {
      switch self {
      case .person: "photos.rule.person"
      case .torso: "photos.rule.torso"
      case .clothes: "photos.rule.clothes"
      case .light: "photos.rule.light"
      }
    }

    func breaks(_ r: BodyCheck.Rejection?) -> Bool {
      switch r {
      case .notReal, .noPerson, .manyPeople: self == .person
      case .partial: self == .torso
      case .covered: self == .clothes
      case .unclear: self == .light
      case nil: false
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      ForEach(Rule.allCases, id: \.self) { rule in
        let bad = rule.breaks(broken)
        Label {
          Text(rule.text)
            .foregroundStyle(bad ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: bad ? "xmark.circle.fill" : broken == nil ? "checkmark.circle" : "circle")
            .foregroundStyle(bad ? DS.Color.destructive.swiftUI : DS.Color.mutedForeground.swiftUI)
        }
        .font(bad ? DS.TextStyle.footnote.weight(.semibold) : DS.TextStyle.footnote)
        .accessibilityElement(children: .combine)
      }
    }
  }

  /// Một câu cho mỗi lý do.
  static func reason(_ r: BodyCheck.Rejection) -> String {
    switch r {
    case .notReal: String(localized: "photos.reject.notReal")
    case .noPerson: String(localized: "photos.reject.noPerson")
    case .manyPeople: String(localized: "photos.reject.manyPeople")
    case .partial: String(localized: "photos.reject.partial")
    case .covered: String(localized: "photos.reject.covered")
    case .unclear: String(localized: "photos.reject.unclear")
    }
  }
}

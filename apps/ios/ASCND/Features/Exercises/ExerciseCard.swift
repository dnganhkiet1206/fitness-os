import ASCNDCore
import ASCNDDesignSystem
import SwiftUI
import UIKit

/// Thẻ một bài tập (Kiệt duyệt mock A, 15/11 — `docs/design/exercise-library/card-mock-1511.jpg`):
/// ảnh poster 3D vuông bên trái (nhãn "3D" nhỏ) khi bài có bản 3D; bài chưa có
/// 3D thì KHÔNG có ảnh (Kiệt chọn), chữ chiếm hết chiều ngang. Dưới tên: nhóm cơ
/// chính (xám) + dụng cụ (màu Tập luyện). Dùng ở thư viện, chỗ chọn bài của
/// builder và hộp "Có phải bạn muốn…?".
///
/// Bài nào có 3D đi theo `ExerciseDemo3D` — hiện chỉ có ở bản Debug; bản Release
/// chưa có poster nên mọi thẻ là dạng chữ.
struct ExerciseCard<Accessory: View>: View {
  let exercise: LibraryExercise
  var lang: MuscleGroup.Language
  /// Chạm ảnh + chữ (22/12). Có thì phần ấy là NÚT riêng, `accessory` đứng ngoài nút: bọc cả thẻ trong một nút
  /// thì VoiceOver không tới được nút sao bên trong.
  var onTap: (() -> Void)?
  @ViewBuilder var accessory: () -> Accessory

  /// 10/12 (Kiệt: "gọn, dễ nhìn, dễ chọn, premium"): ô 3D 56 pt thay cho 64 pt.
  static var thumbSide: CGFloat { 56 }

  /// 10/12: một dòng phụ "tên tiếng Việt · nhóm cơ · dụng cụ" thay cho dòng tên phụ + hai viên tag —
  /// hàng thấp hơn, mắt chỉ phải đọc hai dòng.
  private var detail: String? {
    let muscle = Self.muscle(exercise, lang)
    var gear = Self.gear(exercise, lang)
    if gear == muscle { gear = nil }
    let parts = [exercise.localSubtitle, muscle, gear].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  var body: some View {
    let poster = ExercisePoster.image(for: exercise.name)
    HStack(spacing: DS.Spacing.sm) {
      if let onTap {
        Button(action: onTap) {
          main(poster)
            .frame(minHeight: poster == nil ? 44 : Self.thumbSide)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
      } else {
        main(poster)
      }
      accessory()
    }
    .frame(minHeight: poster == nil ? 44 : Self.thumbSide)
  }

  /// Ảnh + chữ là MỘT phần tử VoiceOver; nút ở `accessory` (sao, xoá) đứng riêng.
  private func main(_ poster: UIImage?) -> some View {
    HStack(spacing: 12) {
      if let poster {
        Self.thumbnail(poster)
      }
      VStack(alignment: .leading, spacing: 2) {
        // Tên tiếng Anh là tên chính; tên theo ngôn ngữ app ở dòng phụ (Kiệt 15/11).
        Text(verbatim: exercise.primaryName)
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(2)
          .multilineTextAlignment(.leading)
        if let detail {
          Text(verbatim: detail)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .combine)
    .accessibilityHint(poster != nil ? Text(String(localized: "ex.card.has3d")) : Text(verbatim: ""))
  }

  /// Nhóm cơ chính (khoá đầu tiên); không nhận ra thì chữ gốc.
  static func muscle(_ e: LibraryExercise, _ lang: MuscleGroup.Language) -> String? {
    if let first = e.muscles.first { return first.label(lang) }
    let raw = (e.muscleGroup ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return raw.isEmpty ? nil : raw
  }

  static func gear(_ e: LibraryExercise, _ lang: MuscleGroup.Language) -> String? {
    guard let raw = e.equipment, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    let label = Equipment.label(raw, lang)
    return label.isEmpty ? nil : label
  }

  static func thumbnail(_ poster: UIImage) -> some View {
    ZStack(alignment: .bottomLeading) {
      // Poster 16:9, người ở giữa: cắt vuông rồi phóng nhẹ cho người đầy ô.
      Image(uiImage: poster)
        .resizable()
        .scaledToFill()
        .scaleEffect(1.3)
        .frame(width: thumbSide, height: thumbSide)
        .clipped()
      // "▶ 3D": báo chạm là xem được (10/12, Kiệt: "các bài 3D có thể bấm vào xem được").
      HStack(spacing: 2) {
        Image(systemName: "play.fill").font(.system(size: 7, weight: .black))
        Text(verbatim: "3D").font(.system(size: 9.5, weight: .heavy))
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 5)
      .padding(.vertical, 2)
      .background(Color.black.opacity(0.72), in: Capsule())
      .padding(4)
    }
    .frame(width: thumbSide, height: thumbSide)
    .background(Color(white: 0.92))
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5))
    .accessibilityHidden(true)
  }
}

extension ExerciseCard where Accessory == EmptyView {
  init(exercise: LibraryExercise, lang: MuscleGroup.Language) {
    self.init(exercise: exercise, lang: lang) { EmptyView() }
  }
}

/// Poster 3D của bài, đọc một lần rồi giữ (danh sách cuộn ~900 hàng).
@MainActor
enum ExercisePoster {
  private static var cache: [String: UIImage] = [:]
  private static var missing: Set<String> = []

  static func image(for name: String) -> UIImage? {
    #if DEBUG
      let key = PersonalRecords.exerciseKey(name)
      if let hit = cache[key] { return hit }
      if missing.contains(key) { return nil }
      // Ô thẻ 56 pt (phóng 1,3): giữ bản thu nhỏ 400×225 thay vì ảnh 960×540 — đỡ giải mã và
      // thu nhỏ lúc cuộn (Kiệt 14/12: màn chọn bài lag).
      guard let url = ExerciseDemo3D.posterURL(for: name),
        let full = UIImage(contentsOfFile: url.path),
        let img = full.preparingThumbnail(of: CGSize(width: 400, height: 225)) ?? Optional(full)
      else {
        missing.insert(key)
        return nil
      }
      cache[key] = img
      return img
    #else
      return nil
    #endif
  }

  /// Decodes and shrinks every poster of `names` off the main thread, so a row appearing while the list scrolls finds
  /// its image ready instead of decoding a 960×540 JPEG in the middle of a frame (Kiệt 02/01: the picker still lagged).
  ///
  /// Giải mã và thu nhỏ trước mọi poster ngoài luồng chính: hàng hiện ra lúc cuộn đã có ảnh sẵn, không giải mã giữa khung hình.
  static func prewarm(_ names: [String]) async {
    #if DEBUG
      var jobs: [(key: String, url: URL)] = []
      var queued = Set<String>()
      for name in names {
        let key = PersonalRecords.exerciseKey(name)
        guard cache[key] == nil, !missing.contains(key), queued.insert(key).inserted else { continue }
        if let url = ExerciseDemo3D.posterURL(for: name) { jobs.append((key, url)) } else { missing.insert(key) }
      }
      guard !jobs.isEmpty else { return }
      let ready = await Task.detached(priority: .userInitiated) {
        jobs.compactMap { job -> (String, UIImage)? in
          guard let full = UIImage(contentsOfFile: job.url.path),
            let small = full.preparingThumbnail(of: CGSize(width: 400, height: 225))
          else { return nil }
          return (job.key, small)
        }
      }.value
      for (key, img) in ready where cache[key] == nil { cache[key] = img }
    #endif
  }
}

/// Bộ lọc riêng của người dùng trên danh sách bài (Kiệt 15/11).
enum ExerciseScope: Hashable {
  case all
  /// Bài có sao.
  case favorites
  /// Bài đã tập trong 90 ngày, nhiều buổi trước.
  case familiar
}

/// Hàng bấm được trong danh sách: lún nhẹ + mờ đi khi đang nhấn (phản hồi tức thì).
struct PressableRowStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
      .opacity(configuration.isPressed ? 0.7 : 1)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

/// Biểu tượng nhỏ trước chữ của chip, không có thì chỉ chữ.
struct ChipLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 5) {
      configuration.icon
      configuration.title
    }
  }
}

/// Ngôi sao yêu thích trên thẻ bài (Kiệt 15/11): chạm để đặt / bỏ sao.
struct FavoriteStarButton: View {
  let exercise: LibraryExercise
  let favorites: ExerciseFavorites
  @Environment(AppServices.self) private var services: AppServices?

  var body: some View {
    let on = favorites.contains(exercise.id)
    Button {
      favorites.set(exercise.id, !on)
      // Lưu trên máy ngay; gửi lên server sau (hỏng thì lần sau gửi bù).
      let userId = favorites.userId
      Task { await services?.syncExerciseFavorites(userId: userId) }
    } label: {
      // 10/12: sao nhỏ và nhạt hơn khi chưa chọn — không giành mắt với tên bài.
      Image(systemName: on ? "star.fill" : "star")
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(
          on ? DS.Color.metricOrange.swiftUI : DS.Color.mutedForeground.swiftUI.opacity(0.6))
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .dsHaptic(.toggle, trigger: on)
    .accessibilityLabel(Text(String(localized: on ? "ex.favorite.remove" : "ex.favorite.add")))
    .accessibilityAddTraits(on ? .isSelected : [])
  }
}

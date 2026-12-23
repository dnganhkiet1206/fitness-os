import ASCNDCore
import ASCNDDesignSystem
import ImageIO
import SwiftUI

/// Tải ảnh tiến trình (22/12), thay `AsyncImage`: đường dẫn hết hạn thì ký lại, ảnh đã tải thì không tải lại, ảnh trong
/// lưới giải mã nhỏ. Phiên mạng không ghi đĩa: ảnh cơ thể không nằm lại trên máy.
@MainActor
final class ProgressPhotoImages {
  static let shared = ProgressPhotoImages()

  private let session: URLSession
  init(session: URLSession = URLSession(configuration: .ephemeral)) { self.session = session }

  private let cache: NSCache<NSString, UIImage> = {
    let c = NSCache<NSString, UIImage>()
    c.totalCostLimit = 96 << 20
    return c
  }()

  private static func key(_ p: ProgressPhotos.Photo, _ pixels: Int) -> NSString { "\(p.id)|\(p.path)|\(pixels)" as NSString }

  func cached(_ p: ProgressPhotos.Photo, pixels: Int) -> UIImage? { cache.object(forKey: Self.key(p, pixels)) }

  func image(_ p: ProgressPhotos.Photo, in book: ProgressPhotosBook, pixels: Int) async -> UIImage? {
    if let hit = cached(p, pixels: pixels) { return hit }
    guard let data = await data(p, in: book), let image = await Self.decode(data, pixels: pixels) else { return nil }
    cache.setObject(image, forKey: Self.key(p, pixels), cost: Int(image.size.width * image.size.height * 4))
    return image
  }

  /// Dữ liệu JPEG gốc; `nil` = chưa tải được. Máy chủ từ chối đường dẫn thì ký lại rồi thử thêm MỘT lần.
  func data(_ p: ProgressPhotos.Photo, in book: ProgressPhotosBook) async -> Data? {
    #if DEBUG
    if book.userId == UITestMode.userId, let demo = UITestMode.photo(at: book.photos.firstIndex(of: p) ?? 0) { return demo }
    #endif
    for force in [false, true] {
      guard let url = await book.freshURL(p, force: force) else { return nil }
      do {
        let (data, response) = try await session.data(from: url)
        if (response as? HTTPURLResponse)?.statusCode == 200 { return data }
      } catch {
        return nil
      }
    }
    return nil
  }

  private nonisolated static func decode(_ data: Data, pixels: Int) async -> UIImage? {
    await Task.detached(priority: .userInitiated) {
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
      ]
      guard let source = CGImageSourceCreateWithData(data as CFData, nil),
        let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      else { return nil }
      return UIImage(cgImage: cg)
    }.value
  }
}

/// Một ảnh tiến trình: đang tải là nền xám, tải hỏng là biểu tượng thử lại. Tự thử lại khi có mạng, khi quay lại app và
/// khi kéo làm mới; ở màn chi tiết (`retry`) có nút bấm.
struct ProgressPhotoImage: View {
  let book: ProgressPhotosBook
  let photo: ProgressPhotos.Photo
  var pixels = 800
  var fit = false
  var retry = false

  @Environment(AppServices.self) private var services: AppServices?
  @Environment(\.scenePhase) private var scenePhase
  @State private var image: UIImage?
  @State private var failed = false
  @State private var attempt = 0

  private struct Trigger: Hashable {
    let id: String
    let reads: Int
    let online: Bool
    let active: Bool
    let attempt: Int
  }

  var body: some View {
    let shown = image ?? ProgressPhotoImages.shared.cached(photo, pixels: pixels)
    Group {
      if let shown {
        Image(uiImage: shown).resizable().aspectRatio(contentMode: fit ? .fit : .fill).accessibilityHidden(true)
      } else {
        DS.Color.secondary.swiftUI.overlay {
          if failed, retry {
            Button {
              failed = false
              attempt += 1
            } label: {
              Label(String(localized: "common.retry"), systemImage: "arrow.clockwise")
                .font(DS.TextStyle.footnote.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          } else {
            Image(systemName: failed ? "arrow.clockwise" : "photo")
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .accessibilityHidden(true)
          }
        }
      }
    }
    .task(id: Trigger(
      id: photo.id, reads: book.reads, online: services?.sync.online ?? true, active: scenePhase != .background,
      attempt: attempt)
    ) {
      guard image == nil else { return }
      let got = await ProgressPhotoImages.shared.image(photo, in: book, pixels: pixels)
      guard !Task.isCancelled else { return }
      image = got
      failed = got == nil
    }
  }
}

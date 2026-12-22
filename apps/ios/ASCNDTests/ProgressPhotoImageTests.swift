import ASCNDCore
import Foundation
import Testing
import UIKit

@testable import ASCND

/// Tải ảnh tiến trình: đường dẫn hết hạn thì ký lại rồi tải tiếp; trang báo lỗi của máy chủ không bao giờ là "ảnh".
@MainActor @Suite(.serialized)
struct ProgressPhotoImageTests {
  final class Server: URLProtocol {
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var asked: [String] = []
    nonisolated(unsafe) static var refusesAll = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
      let url = request.url!
      Self.asked.append(url.absoluteString)
      let ok = !Self.refusesAll && url.query != "sig=1"
      client?.urlProtocol(
        self, didReceive: HTTPURLResponse(url: url, statusCode: ok ? 200 : 400, httpVersion: nil, headerFields: nil)!,
        cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: ok ? Self.body : Data("{\"error\":\"expired\"}".utf8))
      client?.urlProtocolDidFinishLoading(self)
    }
  }

  final class Remote: ProgressPhotoRemote, @unchecked Sendable {
    var signs = 0
    func rows(userId: String, from: Int) async throws -> [JSONValue] {
      [.object(["id": .string("a"), "user_id": .string("u"), "date": .string("2026-12-01"),
                "photo_url": .string("u/a.jpg"), "pose": .string("front")])]
    }
    func sign(paths: [String], expiresIn: Int) async throws -> [String: URL] {
      signs += 1
      return Dictionary(uniqueKeysWithValues: paths.map { ($0, URL(string: "https://photos.test/\($0)?sig=\(signs)")!) })
    }
    func upload(path: String, jpeg: Data) async throws {}
    func insert(userId: String, date: LocalDate, path: String, pose: String) async throws {}
    func deleteRow(id: String, userId: String) async throws -> Int { 0 }
    func removeObject(path: String) async throws {}
  }

  private func fixture() async -> (ProgressPhotoImages, ProgressPhotosBook) {
    Server.asked = []
    Server.refusesAll = false
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    Server.body = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 1600), format: format)
      .jpegData(withCompressionQuality: 0.6) { UIColor.red.setFill(); $0.fill($0.format.bounds) }
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Server.self]
    let book = ProgressPhotosBook(userId: "u", remote: Remote())
    await book.load()
    return (ProgressPhotoImages(session: URLSession(configuration: config)), book)
  }

  @Test func anExpiredLinkIsSignedAgain() async throws {
    let (images, book) = await fixture()
    let image = try #require(await images.image(book.photos[0], in: book, pixels: 400))
    #expect(max(image.size.width, image.size.height) == 400, "giải mã nhỏ cho lưới")
    #expect(Server.asked.map { $0.suffix(5) } == ["sig=1", "sig=2"])
    _ = await images.image(book.photos[0], in: book, pixels: 400)
    #expect(Server.asked.count == 2, "đã tải thì không tải lại")
  }

  @Test func aServerErrorIsNeverAPhoto() async {
    let (images, book) = await fixture()
    Server.refusesAll = true
    #expect(await images.data(book.photos[0], in: book) == nil)
    #expect(Server.asked.count == 2, "ký lại một lần rồi thôi")
  }
}

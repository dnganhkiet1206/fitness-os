import ASCNDCore
import AVFoundation
import Foundation
import Testing

@testable import ASCND

/// KOA-T28: mọi tiếng code gọi đều có trong gói; mọi tiếng trong gói đều có chủ.
@MainActor
@Suite struct KoaSoundAssetsTests {
  @Test func everyNameTheCodeUsesShips() {
    #expect(KoaSound.auditAssets(KoaSound.expectedAssets + KoaSound.reactionAssets).isEmpty)
  }

  @Test func everyShippedSoundHasAnOwner() {
    let shipped = (Bundle.main.urls(forResourcesWithExtension: "wav", subdirectory: nil) ?? [])
      .map { $0.deletingPathExtension().lastPathComponent }
      .filter { $0.hasPrefix("koa-") }
    let owned = Set(KoaSound.expectedAssets + KoaSound.reactionAssets + KoaSound.reservedAssets)
    #expect(!shipped.isEmpty)
    #expect(shipped.filter { !owned.contains($0) }.sorted() == [])
  }

  /// 21/12/2026: tiếng một lần bắt đầu và kết thúc ở 0, không lệch DC — không thì loa điện thoại kêu "tách",
  /// "bụp" (luật của `tools/koa-sound/master.py`; tạo lại tiếng xong phải chạy nó).
  @Test func everySoundIsClean() throws {
    let loops: Set<String> = ["koa-amb-day", "koa-amb-night", "koa-snore"]
    let urls = (Bundle.main.urls(forResourcesWithExtension: "wav", subdirectory: nil) ?? [])
      .filter { $0.lastPathComponent.hasPrefix("koa-") }
    #expect(!urls.isEmpty)
    var dirty: [String] = []
    for url in urls {
      let name = url.deletingPathExtension().lastPathComponent
      let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
      let frames = AVAudioFrameCount(file.length)
      let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
      try file.read(into: buffer)
      let a = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
      let dc = a.reduce(0, +) / Float(a.count)
      if abs(dc) > 0.0025 { dirty.append("\(name) DC") }
      if !loops.contains(name), abs(a.first ?? 0) > 0.005 || abs(a.last ?? 0) > 0.005 { dirty.append("\(name) edge") }
    }
    #expect(dirty.sorted() == [])
  }

  /// Giọng nói: mỗi câu tối đa sáu tiếng, chỉ ở khẩu hình mở, cách một âm mở.
  @Test func spokenBeatsSkipClosedMouths() {
    let mouth: [KoaFlags.Expression] = [.say1, .content, .say2, .say3, .content, .say1, .say2, .say3, .say1, .say2, .say3, .say1, .say2, .say3, .say1]
    #expect(KoaSound.spokenBeats(mouth) == [0, 3, 6, 8, 10, 12])
    #expect(KoaSound.spokenBeats([.content, .content]).isEmpty)
  }
}

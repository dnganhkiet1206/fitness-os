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

  /// Tiếng ngắn là `.wav`, tiếng dài nén `.m4a`.
  private var files: [URL] {
    ["wav", "m4a"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
      .filter { $0.lastPathComponent.hasPrefix("koa-") }
  }

  @Test func everyShippedSoundHasAnOwner() {
    let shipped = files
      .map { $0.deletingPathExtension().lastPathComponent }
    let owned = Set(KoaSound.expectedAssets + KoaSound.reactionAssets + KoaSound.reservedAssets)
    #expect(!shipped.isEmpty)
    #expect(shipped.filter { !owned.contains($0) }.sorted() == [])
  }

  /// 21/12/2026: tiếng một lần bắt đầu và kết thúc ở 0, không lệch DC — không thì loa điện thoại kêu "tách",
  /// "bụp" (luật của `tools/koa-sound/master.py`; tạo lại tiếng xong phải chạy nó).
  @Test func everySoundIsClean() throws {
    let loops: Set<String> = ["koa-amb-day", "koa-amb-night", "koa-snore"]
    let urls = files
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

  /// Nén mà giải ra dài hơn bản gốc thì chỗ nối vòng lặp có khoảng lặng.
  @Test func compressedLoopsKeepTheirLength() throws {
    for (name, seconds) in [("koa-amb-day", 30.0), ("koa-amb-night", 30.0), ("koa-snore", 4.0)] {
      let file = try AVAudioFile(forReading: #require(KoaSound.url(name)))
      #expect(abs(Double(file.length) / file.processingFormat.sampleRate - seconds) < 0.0001, "\(name)")
    }
  }

  /// Giọng nói: mỗi câu tối đa sáu tiếng, chỉ ở khẩu hình mở, cách một âm mở.
  @Test func spokenBeatsSkipClosedMouths() {
    let mouth: [KoaFlags.Expression] = [.say1, .content, .say2, .say3, .content, .say1, .say2, .say3, .say1, .say2, .say3, .say1, .say2, .say3, .say1]
    #expect(KoaSound.spokenBeats(mouth) == [0, 3, 6, 8, 10, 12])
    #expect(KoaSound.spokenBeats([.content, .content]).isEmpty)
  }
}

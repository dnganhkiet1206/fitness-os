import ASCNDCore
import ASCNDDesignSystem
import CoreTransferable
import SwiftUI

/// Buổi tập thành một tấm ảnh để gửi đi đâu cũng được (Tin nhắn, Instagram, lưu vào Ảnh…), không cần máy chủ.
/// Dùng lại mặt thẻ kim loại của thẻ vận động viên cũ (02/01/2027).
struct SessionShareCard: View {
  struct Line: Hashable {
    let name: String
    let best: String
  }

  let title: String
  let date: Date
  let stats: [Stat]
  let lines: [Line]
  /// Số bài không kịp kể trên thẻ.
  let more: Int
  let record: Bool

  struct Stat: Hashable {
    let value: String
    let label: String
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(verbatim: date.formatted(Date.FormatStyle().weekday(.wide).day().month(.wide).locale(.app)))
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(.white.opacity(0.65))
        Spacer(minLength: 0)
        Image("BrandMark").resizable().interpolation(.high).frame(width: 20, height: 20)
          .environment(\.colorScheme, .dark)
      }
      Text(verbatim: title)
        .font(.system(size: 28, weight: .bold)).tracking(-0.4)
        .foregroundStyle(.white)
        .lineLimit(2).minimumScaleFactor(0.8)
        .padding(.top, 18)
      if record {
        Label("summary.pr", systemImage: "trophy.fill")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(DS.Color.readinessYellow.bright)
          .padding(.top, 8)
      }
      HStack(alignment: .top, spacing: 12) {
        ForEach(stats, id: \.self) { s in
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: s.value)
              .font(.system(size: 26, weight: .heavy).monospacedDigit()).fontWidth(.condensed)
              .foregroundStyle(.white)
            Text(verbatim: s.label)
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(.white.opacity(0.6))
          }
          .lineLimit(1).minimumScaleFactor(0.6)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .padding(.vertical, 16)
      .overlay(alignment: .top) { rule }
      .overlay(alignment: .bottom) { rule }
      .padding(.top, 18)
      VStack(spacing: 10) {
        ForEach(lines, id: \.self) { l in
          HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: l.name).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            Spacer(minLength: 0)
            Text(verbatim: l.best).fontWeight(.semibold).monospacedDigit().foregroundStyle(.white).fixedSize()
          }
        }
        if more > 0 {
          Text("share.more \(more)").foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .font(.system(size: 15))
      .padding(.top, 16)
    }
    .padding(22)
    .frame(width: 360)
    .background { CardMetal() }
    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    .overlay {
      // viền ánh bạc: sáng ở góc trên trái, tắt dần
      RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(
        LinearGradient(
          colors: [.white.opacity(0.45), .white.opacity(0.06), .white.opacity(0.18)], startPoint: .topLeading,
          endPoint: .bottomTrailing),
        lineWidth: 0.8)
    }
    .dynamicTypeSize(.large)
  }

  private var rule: some View { Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5) }
}

/// Ảnh PNG của thẻ; chỉ vẽ khi người dùng thật sự chọn nơi gửi.
struct SessionShareImage: Transferable {
  let card: @MainActor @Sendable () -> SessionShareCard

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .png) { item in try await item.png() }
  }

  @MainActor func png() throws -> Data {
    let renderer = ImageRenderer(
      content: card().padding(24).background(Color.black).environment(\.locale, Locale.app))
    renderer.scale = 3
    guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
    return data
  }
}

/// Chất liệu thẻ: kim loại đen đơn sắc — chuyển than → đen, vân
/// xước chéo rất mảnh, một vệt sáng chéo.
private struct CardMetal: View {
  var body: some View {
    ZStack {
      LinearGradient(
        colors: [Color(white: 0.17), Color(white: 0.07), Color(white: 0.11)], startPoint: .topLeading,
        endPoint: .bottomTrailing)
      Canvas { ctx, size in
        var x: CGFloat = -size.height
        while x < size.width {
          var path = Path()
          path.move(to: CGPoint(x: x, y: size.height))
          path.addLine(to: CGPoint(x: x + size.height, y: 0))
          ctx.stroke(path, with: .color(.white.opacity(0.035)), lineWidth: 0.5)
          x += 3
        }
      }
      .allowsHitTesting(false)
      LinearGradient(
        stops: [
          .init(color: .clear, location: 0.25), .init(color: .white.opacity(0.10), location: 0.42),
          .init(color: .clear, location: 0.6),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
  }
}

import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// A small scene for one place: Koa standing whole on the ground, next to the thing the page is about, saying one line.
/// The prop pictures come from `tools/koa-spots/props.py`.
///
/// Cảnh nhỏ của một nơi (Kiệt 23/12: Koa phải tự nhiên, hợp lý, sinh động, tạo động lực): Koa đứng đủ người trên sàn,
/// cạnh đồ vật đúng việc của trang, và nói một câu mời bắt đầu.
struct KoaSpotScene: View {
  let spot: KoaSpot
  var layout: KoaSpot.Layout?
  var line: String?
  var build: Int?
  /// Đứng yên (trang có ảnh chuẩn).
  var still = false

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.colorScheme) private var scheme
  @State private var shown = false

  private static let koaWidth: CGFloat = 140
  private static let floor: CGFloat = 20

  var body: some View {
    let side = layout ?? spot.layoutToday
    let moves = !still && !reduceMotion
    let up = shown || !moves
    let words = line ?? spot.line
    Group {
      if typeSize.isAccessibilitySize {
        // Chữ rất lớn: câu nói cần cả bề ngang nên nằm trên, đuôi chỉ xuống Koa.
        VStack(spacing: DS.Spacing.sm) {
          bubble(words, tail: .down(side), up: up)
          HStack(alignment: .bottom, spacing: 0) {
            if side == .left { koa(moves) }
            prop(up)
            if side == .right { koa(moves) }
          }
        }
      } else {
        HStack(alignment: .bottom, spacing: 0) {
          if side == .left { koa(moves) }
          VStack(spacing: DS.Spacing.sm) {
            bubble(words, tail: side == .left ? .left : .right, up: up)
            Spacer(minLength: 0)
            prop(up)
          }
          .frame(maxWidth: .infinity)
          if side == .right { koa(moves) }
        }
      }
    }
    .padding(.horizontal, 12)
    .padding(.top, DS.Spacing.md)
    .padding(.bottom, Self.floor)
    .frame(maxWidth: .infinity, minHeight: 232, alignment: .bottom)
    .background { backdrop(side) }
    .clipped()
    .onAppear {
      guard moves, !shown else { return }
      withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.35).delay(0.15)) { shown = true }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: words ?? ""))
    .accessibilityHidden(words == nil)
  }

  private func koa(_ moves: Bool) -> some View {
    KoaSpotFigure(spot: spot, size: spot.look.gesture == .rack ? 122 : Self.koaWidth, animated: moves, build: build, interactive: moves, greet: moves)
      .layoutPriority(1)
  }

  /// Đồ vật mọc lên từ sàn.
  private func prop(_ up: Bool) -> some View {
    Image("spot_\(spot.prop)")
      .resizable()
      .scaledToFit()
      .frame(maxWidth: 176, maxHeight: 124, alignment: .bottom)
      .scaleEffect(up ? 1 : 0.6, anchor: .bottom)
      .opacity(up ? 1 : 0)
      .frame(maxWidth: .infinity, alignment: .bottom)
  }

  @ViewBuilder private func bubble(_ words: String?, tail: KoaSpeech.Tail, up: Bool) -> some View {
    if let words {
      Text(verbatim: words)
        .font(DS.TextStyle.body.weight(.semibold))
        .foregroundStyle(Color.black.opacity(0.85))
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background { KoaSpeech(tail: tail).fill(scheme == .dark ? Color(red: 0.98, green: 0.96, blue: 0.92) : .white) }
        .scaleEffect(up ? 1 : 0.7, anchor: tail.anchor)
        .opacity(up ? 1 : 0)
    }
  }

  /// Nền phẳng một màu của trang, một vòng sáng sau Koa, một dải sàn.
  private func backdrop(_ side: KoaSpot.Layout) -> some View {
    // Pha với tím đen (tối) hay trắng (sáng), không pha với mặt thẻ xám: màu giữ được độ trong.
    let ground = scheme == .dark ? Color(hex: "#15102a") : Color.white
    let tone = { (k: Double) in spot.tint.mix(with: ground, by: k) }
    let dark = scheme == .dark
    return GeometryReader { g in
      ZStack {
        tone(dark ? 0.7 : 0.76)
        Circle()
          .fill(tone(dark ? 0.58 : 0.62))
          .frame(width: 232, height: 232)
          .position(x: side == .left ? 12 + Self.koaWidth / 2 : g.size.width - 12 - Self.koaWidth / 2, y: g.size.height - 104)
        Ellipse()
          .fill(tone(dark ? 0.44 : 0.44))
          .frame(width: g.size.width * 1.5, height: 92)
          .position(x: g.size.width / 2, y: g.size.height + 10)
      }
    }
  }
}

/// The speech bubble's shape: a rounded box with a short tail towards Koa.
///
/// Bóng thoại: hộp bo tròn, đuôi ngắn chỉ về phía Koa.
struct KoaSpeech: Shape {
  enum Tail: Equatable {
    case left, right
    case down(KoaSpot.Layout)

    var anchor: UnitPoint {
      switch self {
      case .left: .leading
      case .right: .trailing
      case .down(let s): s == .left ? .bottomLeading : .bottomTrailing
      }
    }
  }

  let tail: Tail

  func path(in r: CGRect) -> Path {
    let box = Path(roundedRect: r, cornerRadius: 18, style: .continuous)
    let l: CGFloat = 10, h: CGFloat = 8
    var t = Path()
    switch tail {
    case .left, .right:
      let y = r.midY + min(6, r.height * 0.1)
      // gốc đuôi nằm sâu trong hộp để không hở
      let d: CGFloat = tail == .left ? -1 : 1, x = tail == .left ? r.minX : r.maxX
      t.move(to: CGPoint(x: x - d * 6, y: y - h))
      t.addQuadCurve(to: CGPoint(x: x + d * l, y: y + h), control: CGPoint(x: x + d * 1, y: y - h * 0.2))
      t.addQuadCurve(to: CGPoint(x: x - d * 6, y: y + h), control: CGPoint(x: x + d * 2, y: y + h * 1.1))
    case .down(let s):
      let x = s == .left ? r.minX + 62 : r.maxX - 62
      t.move(to: CGPoint(x: x - h, y: r.maxY - 6))
      t.addLine(to: CGPoint(x: x, y: r.maxY + l))
      t.addLine(to: CGPoint(x: x + h, y: r.maxY - 6))
    }
    t.closeSubpath()
    return box.union(t)
  }
}

extension KoaSpot {
  /// Hình đồ vật của nơi này (`Assets.xcassets/KoaSpots`).
  var prop: String {
    switch self {
    case .weekSome, .weekFresh: "week"
    default: rawValue
    }
  }

  /// Màu nền của cảnh, theo nhóm của trang.
  var tint: Color {
    switch self {
    case .sleep, .supplements: Color(hex: "#8b6cff")
    case .measurements, .biometrics: Color(hex: "#35c4c0")
    case .photos: Color(hex: "#6fa0ff")
    case .nutrition, .mealPlans: Color(hex: "#ff9f43")
    case .grocery, .journey, .weekSome, .weekFresh: Color(hex: "#4fc37a")
    case .weekDone: Color(hex: "#ffc24b")
    default: Color(hex: "#ff6b7f")
    }
  }

  /// Câu Koa nói ở trang này: mời làm việc đầu tiên, không trách trang còn trống.
  var line: String? {
    switch self {
    case .sleep: String(localized: "koa.spot.sleep")
    case .measurements: String(localized: "koa.spot.measurements")
    case .photos: String(localized: "koa.spot.photos")
    case .biometrics: String(localized: "koa.spot.biometrics")
    case .nutrition: String(localized: "koa.spot.nutrition")
    case .supplements: String(localized: "koa.spot.supplements")
    case .mealPlans: String(localized: "koa.spot.mealPlans")
    case .grocery: String(localized: "koa.spot.grocery")
    case .templates: String(localized: "koa.spot.templates")
    case .history: String(localized: "koa.spot.history")
    case .weekDone: String(localized: "koa.spot.weekDone")
    case .weekSome: String(localized: "koa.spot.weekSome")
    case .weekFresh: String(localized: "koa.spot.weekFresh")
    case .journey: String(localized: "koa.spot.journey")
    default: nil
    }
  }
}

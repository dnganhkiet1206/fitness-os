import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Hình chính của Tiến bộ: chữ A của logo ASCND (`BrandMark`, không Koa).
///
/// 11/12 (Kiệt duyệt mock): chữ A là MỘT khối liền, chia 6 mảng bằng đường phân cách mảnh —
/// hai đường ngang (y 85, 132) và một đường dọc giữa đỉnh. Mỗi mảng là một nhóm, nền nhạt màu
/// nhóm và "đổ đầy" từ dưới lên theo tỉ lệ đạt mục tiêu 7 ngày (`ProgressStyle.ringFraction`);
/// chưa đủ dữ liệu = xám. Thứ tự đường leo: chân trái dưới → trên → đỉnh → chân phải trên → dưới.
/// Chạm một mảng → chi tiết nhóm. (Bản cánh hoa tách khe 22/10 thay bằng bản này.)
struct ProgressHero: View {
  let results: [ProgressStatus.Result]
  var onTap: (ProgressStatus.Group) -> Void = { _ in }
  /// Nguồn zoom sang chi tiết nhóm (`todayZoom("ps.<nhóm>")`); `nil` = không zoom.
  var zoom: Namespace.ID?

  /// Khung vẽ trong toạ độ 222 × 222 của ảnh logo (cắt sát chữ A).
  nonisolated static let frame = CGRect(x: 2, y: 30, width: 218, height: 166)

  /// Lúc mở màn: mảng hiện theo đường leo rồi nước dâng tới mức của nhóm; chạm lún nhẹ.
  /// Reduce Motion: hiện ngay ở mức cuối.
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var shown = false

  var body: some View {
    GeometryReader { geo in
      let k = geo.size.width / Self.frame.width
      ZStack(alignment: .topLeading) {
        ForEach(Self.climb, id: \.self) { g in
          let r = results.first { $0.group == g }
          let level = r?.level ?? .insufficient
          let step = Self.climb.firstIndex(of: g) ?? 0
          Button {
            tapCount += 1
            onTap(g)
          } label: {
            ProgressSegment(
              group: g, level: level, fraction: r.map(ProgressStyle.ringFraction) ?? 0, filled: shown || reduceMotion,
              scale: k, delay: Double(step) * 0.09, reduceMotion: reduceMotion)
          }
          .buttonStyle(DSPressStyle(
            scale: 0.96, pressedOpacity: 1.0,
            animation: reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.3),
            gateScaleOnReduceMotion: true, anchor: Self.anchor(g)
          ))
          .modifier(ZoomSource(id: "ps.\(g.rawValue)", space: zoom))
          .opacity(shown || reduceMotion ? 1 : 0)
          .animation(Self.entrance(step, reduceMotion: reduceMotion), value: shown)
          .accessibilityLabel(Text(verbatim: "\(ProgressStyle.name(g)): \(ProgressStyle.word(level))"))
          .accessibilityIdentifier("progress.segment.\(g.rawValue)")
          .accessibilitySortPriority(Double(Self.climb.count - step))
        }
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
    }
    .aspectRatio(Self.frame.width / Self.frame.height, contentMode: .fit)
    .dsHaptic(.button, trigger: tapCount)
    .accessibilityElement(children: .contain)
    .onAppear { shown = true }
    .onDisappear { shown = false }
  }

  /// Rung nhẹ mỗi lần chạm một mảng (đếm trong `DSPressStyle` không được — đếm ở đây).
  @State private var tapCount = 0

  /// Thứ tự đường leo: chân trái dưới → trên → đỉnh → chân phải trên → dưới.
  static let climb: [ProgressStatus.Group] = [.training, .steps, .nutrition, .sleep, .recovery, .body]

  static func entrance(_ step: Int, reduceMotion: Bool) -> Animation? {
    DSMotion.animation(DSMotion.entrance.delay(Double(step) * 0.09), reduceMotion: reduceMotion)
  }

  /// Tâm diện tích của mảng, theo tỉ lệ khung — gốc co / nảy của mảng.
  static func anchor(_ g: ProgressStatus.Group) -> UnitPoint {
    let c = iconCenter(g)
    return UnitPoint(x: (c.x - frame.minX) / frame.width, y: (c.y - frame.minY) / frame.height)
  }

  /// "Tập luyện: cần chú ý. Vận động: tốt. …"
  static func spoken(_ results: [ProgressStatus.Result]) -> String {
    results.map { "\(ProgressStyle.name($0.group)): \(ProgressStyle.word($0))" }.joined(separator: ". ")
  }

  // MARK: - Hình

  /// Đường bao chữ A (dò từ ảnh `BrandMark` 222 × 222, bỏ đầu Koa; hai bàn chân cong — Kiệt 22/10).
  static let logo: Path = {
    var p = Path()
    p.move(to: CGPoint(x: 110.5, y: 35.4))
    p.addCurve(to: CGPoint(x: 91.3, y: 44), control1: CGPoint(x: 101, y: 35.6), control2: CGPoint(x: 95, y: 38))
    p.addLine(to: CGPoint(x: 14.2, y: 179))
    p.addQuadCurve(to: CGPoint(x: 17.5, y: 185), control: CGPoint(x: 10.8, y: 185))
    p.addCurve(to: CGPoint(x: 57.7, y: 167), control1: CGPoint(x: 36, y: 184.5), control2: CGPoint(x: 50.5, y: 178))
    p.addLine(to: CGPoint(x: 104.1, y: 88))
    p.addQuadCurve(to: CGPoint(x: 117, y: 88), control: CGPoint(x: 110.5, y: 77))
    p.addLine(to: CGPoint(x: 162, y: 165))
    p.addCurve(to: CGPoint(x: 203.5, y: 185), control1: CGPoint(x: 169.5, y: 177), control2: CGPoint(x: 185, y: 184.5))
    p.addQuadCurve(to: CGPoint(x: 206.8, y: 179), control: CGPoint(x: 210.2, y: 185))
    p.addLine(to: CGPoint(x: 129.1, y: 43))
    p.addCurve(to: CGPoint(x: 110.5, y: 35.4), control1: CGPoint(x: 126, y: 38), control2: CGPoint(x: 120, y: 35.6))
    p.closeSubpath()
    return p
  }()

  /// Hai đường cắt ngang và đường dọc giữa đỉnh.
  static let cutY: (CGFloat, CGFloat) = (85, 132)
  static let midX: CGFloat = 110.5
  /// Bề rộng đường phân cách (đơn vị khung 222).
  static let gap: CGFloat = 2.6

  /// Ô chữ nhật của mảng trước khi cắt theo chữ A.
  static func region(_ g: ProgressStatus.Group) -> CGRect {
    let (a, b) = cutY
    let left = CGFloat(0), right = CGFloat(222)
    switch g {
    case .nutrition: return CGRect(x: left, y: 0, width: midX - left, height: a)
    case .sleep: return CGRect(x: midX, y: 0, width: right - midX, height: a)
    case .steps: return CGRect(x: left, y: a, width: midX - left, height: b - a)
    case .recovery: return CGRect(x: midX, y: a, width: right - midX, height: b - a)
    case .training: return CGRect(x: left, y: b, width: midX - left, height: 222 - b)
    case .body: return CGRect(x: midX, y: b, width: right - midX, height: 222 - b)
    }
  }

  private static let separators: Path = {
    var lines = Path()
    lines.move(to: CGPoint(x: 0, y: cutY.0)); lines.addLine(to: CGPoint(x: 222, y: cutY.0))
    lines.move(to: CGPoint(x: 0, y: cutY.1)); lines.addLine(to: CGPoint(x: 222, y: cutY.1))
    lines.move(to: CGPoint(x: midX, y: 0)); lines.addLine(to: CGPoint(x: midX, y: cutY.0))
    return lines.strokedPath(StrokeStyle(lineWidth: gap, lineCap: .butt))
  }()

  /// Hình của mảng = chữ A ∩ ô của mảng, trừ đường phân cách. Tính một lần.
  static func shape(_ g: ProgressStatus.Group) -> Path { shapes[g] ?? Path() }

  private static let shapes: [ProgressStatus.Group: Path] = Dictionary(
    uniqueKeysWithValues: ProgressStatus.Group.allCases.map { g in
      (g, logo.intersection(Path(region(g))).subtracting(separators))
    })

  /// Tâm icon = trọng tâm (tâm diện tích) của mảng. Tính một lần.
  static func iconCenter(_ g: ProgressStatus.Group) -> CGPoint { centers[g] ?? .zero }

  private static let centers: [ProgressStatus.Group: CGPoint] = Dictionary(
    uniqueKeysWithValues: ProgressStatus.Group.allCases.map { g in
      let p = shape(g), b = p.boundingRect
      var sx: CGFloat = 0, sy: CGFloat = 0, n: CGFloat = 0
      var y = b.minY
      while y <= b.maxY {
        var x = b.minX
        while x <= b.maxX {
          if p.contains(CGPoint(x: x, y: y)) { sx += x; sy += y; n += 1 }
          x += 0.5
        }
        y += 0.5
      }
      return (g, n > 0 ? CGPoint(x: sx / n, y: sy / n) : CGPoint(x: b.midX, y: b.midY))
    })
}

/// Một mảng của chữ A, vẽ trong toàn khung chữ A (các mảng nằm cạnh nhau trong `ZStack`)
/// — vùng chạm là đúng hình mảng. Nền nhạt màu nhóm, phần đã đạt tô đặc từ dưới lên.
struct ProgressSegment: View {
  let group: ProgressStatus.Group
  let level: ProgressStatus.Level
  /// 0…1 — mức nước.
  let fraction: Double
  /// `false` lúc chưa mở màn: nước ở đáy.
  let filled: Bool
  /// Điểm / đơn vị khung 222.
  let scale: CGFloat
  let delay: Double
  let reduceMotion: Bool
  @Environment(\.colorScheme) private var scheme

  /// Mảng "Chưa đủ dữ liệu".
  private var empty: Color { scheme == .dark ? Color(white: 0.17) : Color(white: 0.86) }

  var body: some View {
    let tint = ProgressStyle.color(group)
    let path = ProgressHero.shape(group)
    let outline = SegmentShape(path: path)
    let c = ProgressHero.iconCenter(group)
    let box = path.boundingRect
    let level01 = level == .insufficient ? 0 : max(0, min(1, fraction))
    ZStack(alignment: .topLeading) {
      outline.fill(level == .insufficient ? empty : tint.opacity(scheme == .dark ? 0.24 : 0.2))
      // Nước: ô từ đáy mảng lên `fraction` chiều cao, cắt theo hình mảng.
      WaterShape(top: box.maxY - box.height * (filled ? level01 : 0))
        .fill(tint)
        .clipShape(outline)
        .animation(
          DSMotion.animation(.easeOut(duration: 0.7).delay(0.25 + delay), reduceMotion: reduceMotion), value: filled)
      Image(systemName: ProgressStyle.symbol(group))
        .font(.system(size: 11 * scale, weight: .semibold))
        .foregroundStyle(icon(tint, level01))
        .position(x: (c.x - ProgressHero.frame.minX) * scale, y: (c.y - ProgressHero.frame.minY) * scale)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .contentShape(outline)
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: fraction)
  }

  private func icon(_ tint: Color, _ f: Double) -> Color {
    if level == .insufficient { return scheme == .dark ? .white.opacity(0.75) : .black.opacity(0.45) }
    // Icon nằm giữa mảng: nước đã quá nửa thì icon trắng trên màu, chưa thì màu nhóm trên nền nhạt.
    return f >= 0.5 ? .white : tint
  }
}

/// Phần "nước" của mảng: ô từ `top` (toạ độ khung 222) xuống đáy; cắt theo hình mảng bằng
/// `clipShape` (phép giao `Path.intersection` trả về nguyên ô — lỗi thấy trên simulator 11/12).
/// `top` animatable để nước dâng.
private struct WaterShape: Shape {
  var top: CGFloat
  var animatableData: CGFloat {
    get { top }
    set { top = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let k = rect.width / ProgressHero.frame.width
    let y = (top - ProgressHero.frame.minY) * k
    return Path(CGRect(x: 0, y: y, width: rect.width, height: max(0, rect.height - y)))
  }
}

/// Hình trong toạ độ khung 222, co giãn theo khung vẽ.
private struct SegmentShape: Shape {
  let path: Path
  func path(in rect: CGRect) -> Path {
    let k = rect.width / ProgressHero.frame.width
    return path.applying(
      CGAffineTransform(scaleX: k, y: k).translatedBy(x: -ProgressHero.frame.minX, y: -ProgressHero.frame.minY))
  }
}

/// Chữ trạng thái: icon + chữ, cùng màu theo ý nghĩa (`ProgressStyle.tint`).
struct ProgressStatusWord: View {
  let level: ProgressStatus.Level
  let font: Font
  /// Tập luyện đầu tuần (Kiệt 14/12): "Tuần mới", màu trung tính, thay cho "Tốt".
  var newWeek = false

  var body: some View {
    Label {
      Text(verbatim: newWeek ? String(localized: "ps.l.newWeek") : ProgressStyle.word(level))
    } icon: {
      Image(systemName: newWeek ? "calendar" : ProgressStyle.statusSymbol(level)).accessibilityHidden(true)
    }
    .labelStyle(StatusWordLabelStyle())
    .font(font)
    .foregroundStyle(newWeek ? DS.Color.mutedForeground.swiftUI : ProgressStyle.tint(level))
  }
}

private struct StatusWordLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) {
      configuration.icon
      configuration.title
    }
  }
}

/// Chú thích dưới hình (11/12): mức tô = % mục tiêu 7 ngày, xám = chưa đủ dữ liệu.
struct ProgressLegend: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: DS.Spacing.md) { items }
      VStack(alignment: .leading, spacing: 4) { items }
    }
    .font(DS.TextStyle.caption)
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    .frame(maxWidth: .infinity)
    .accessibilityHidden(true)
  }

  @ViewBuilder private var items: some View {
    HStack(spacing: 5) {
      ZStack(alignment: .bottom) {
        RoundedRectangle(cornerRadius: 3).fill(DS.Color.foreground.swiftUI.opacity(0.2))
        RoundedRectangle(cornerRadius: 3).fill(DS.Color.foreground.swiftUI.opacity(0.8)).frame(height: 6)
      }
      .frame(width: 10, height: 10)
      Text("ps.legend.fill").fixedSize()
    }
    HStack(spacing: 5) {
      RoundedRectangle(cornerRadius: 3).fill(scheme == .dark ? Color(white: 0.17) : Color(white: 0.86))
        .frame(width: 10, height: 10)
      Text(verbatim: ProgressStyle.word(.insufficient)).fixedSize()
    }
  }
}

/// Tên, màu, icon, chữ trạng thái của từng nhóm — một chỗ cho hình, thẻ và chi tiết.
enum ProgressStyle {
  /// Màu của chính nhóm trong app (Hôm nay / Vận động / Sẵn sàng / Cơ thể).
  static func color(_ g: ProgressStatus.Group) -> Color {
    switch g {
    case .training: DS.Color.metricRose.swiftUI
    case .steps: DS.Color.readinessGreen.swiftUI
    case .nutrition: DS.Color.metricOrangeGraphic.swiftUI
    case .sleep: DS.Color.metricPurple.swiftUI
    // Đỏ sáng (Kiệt 22/10) — đỏ tươi nhất của bảng màu app.
    case .recovery: DS.Color.destructive.swiftUI
    case .body: DS.Color.metricSteel.swiftUI
    }
  }

  /// SF Symbols như Apple Health (Kiệt 22/10: "nhìn cách Apple vẽ icon mà học theo"):
  /// người cử tạ qua đầu, người chạy, cà rốt, giường (Ngủ của Health), tim, người dang tay
  /// (Số đo cơ thể của Health).
  static func symbol(_ g: ProgressStatus.Group) -> String {
    switch g {
    case .training: "figure.strengthtraining.traditional"
    case .steps: "figure.run"
    case .nutrition: "carrot.fill"
    case .sleep: "bed.double.fill"
    case .recovery: "heart.fill"
    case .body: "figure.arms.open"
    }
  }

  static func name(_ g: ProgressStatus.Group) -> String {
    switch g {
    case .training: String(localized: "ps.g.training")
    case .steps: String(localized: "ps.g.steps")
    case .nutrition: String(localized: "ps.g.nutrition")
    case .sleep: String(localized: "ps.g.sleep")
    case .recovery: String(localized: "ps.g.recovery")
    case .body: String(localized: "ps.g.body")
    }
  }

  /// Màu của chữ trạng thái (Kiệt duyệt phương án A, 26/10): theo ý nghĩa, dịu,
  /// không đỏ / cam (giống Vitals của Apple: không báo động). "Tốt" là bạc hà
  /// (Kiệt chọn), khác mọi màu nhóm (Vận động đã xanh lá).
  static func tint(_ l: ProgressStatus.Level) -> Color {
    switch l {
    case .good: DS.Color.statusGood.swiftUI
    // Gần đạt (Kiệt 11/12): cùng họ bạc hà với Tốt, nhạt hơn — khích lệ, không nhắc nặng.
    case .near: DS.Color.statusGood.swiftUI.opacity(0.8)
    case .attention: DS.Color.statusAttention.swiftUI
    case .insufficient: DS.Color.mutedForeground.swiftUI
    }
  }

  /// Icon đi kèm chữ — trạng thái không chỉ nói bằng màu. "Cần chú ý" là mũi tên
  /// lên: còn chỗ để tiến, không phải cảnh báo.
  static func statusSymbol(_ l: ProgressStatus.Level) -> String {
    switch l {
    case .good: "checkmark.circle.fill"
    case .near: "circle.lefthalf.filled"
    case .attention: "arrow.up.right.circle"
    case .insufficient: "circle.dashed"
    }
  }

  /// Chữ trạng thái của một kết quả: "Tuần mới" cho Tập luyện đầu tuần, còn lại theo mức.
  static func word(_ r: ProgressStatus.Result) -> String {
    r.isNewWeek ? String(localized: "ps.l.newWeek") : word(r.level)
  }

  static func word(_ l: ProgressStatus.Level) -> String {
    switch l {
    case .good: String(localized: "ps.l.good")
    case .near: String(localized: "ps.l.near")
    case .attention: String(localized: "ps.l.attention")
    case .insufficient: String(localized: "ps.l.insufficient")
    }
  }
}

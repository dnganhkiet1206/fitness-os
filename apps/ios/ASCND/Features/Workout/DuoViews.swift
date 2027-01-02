import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Who is up: two halves of one capsule, the lit half slides to the person whose turn it is. The partner's half opens the
/// few things worth changing (name, redo, stop).
///
/// Thanh "ai đang tập" của buổi hai người (02/01/2027). Nửa sáng trượt sang người tới lượt.
struct DuoBar: View {
  enum Up { case me, partner, both }
  /// Rỗng = chưa đặt tên.
  let partner: String
  let up: Up
  let rest: RestTimer?
  let canUndo: Bool
  /// Bài đang tập: hai người cùng lúc hay luân phiên.
  let together: Bool
  let allTogether: Bool
  var onTogether: (Bool) -> Void
  var onAllTogether: (Bool) -> Void
  var onRename: () -> Void
  var onUndo: () -> Void
  var onHandoff: (() -> Void)?
  var onStop: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 0) {
      half(name: String(localized: "duo.you"), up: up != .partner, symbol: nil) { restStatus }
        .accessibilityElement(children: .combine)
      Menu {
        Picker(
          String(localized: "duo.mode"), selection: Binding(get: { together }, set: { onTogether($0) })
        ) {
          Label(String(localized: "duo.mode.together"), systemImage: "person.2").tag(true)
          Label(String(localized: "duo.mode.turns"), systemImage: "arrow.left.arrow.right").tag(false)
        }
        // Không dùng `Toggle`: kiểu công tắc chung của app vẽ sai trong menu.
        Button { onAllTogether(!allTogether) } label: {
          Label(String(localized: "duo.mode.all"), systemImage: allTogether ? "checkmark" : "person.2.wave.2")
        }
        .accessibilityAddTraits(allTogether ? .isSelected : [])
        Button(action: onRename) { Label(String(localized: "duo.rename"), systemImage: "pencil") }
        if canUndo {
          Button(action: onUndo) { Label(String(localized: "duo.undo"), systemImage: "arrow.uturn.backward") }
        }
        if let onHandoff {
          Button(action: onHandoff) { Label(String(localized: "duo.handoff.menu"), systemImage: "qrcode") }
        }
        Button(role: .destructive, action: onStop) { Label(String(localized: "duo.stop"), systemImage: "xmark") }
      } label: {
        half(name: partner.isEmpty ? String(localized: "duo.partner") : partner, isNamed: !partner.isEmpty, up: up != .me, symbol: "ellipsis") {
          if up == .both { restStatus } else { Text(String(localized: up == .partner ? "duo.lifting" : "duo.resting")) }
        }
      }
      .buttonStyle(.plain)
      .accessibilityHint(Text("ws.more"))
      .accessibilityIdentifier("duo.partner")
    }
    .background(alignment: .leading) {
      GeometryReader { geo in
        Capsule()
          .fill(WorkoutsHomeView.accent.opacity(0.16))
          .overlay { Capsule().strokeBorder(WorkoutsHomeView.accent.opacity(0.5), lineWidth: 1) }
          .frame(width: up == .both ? geo.size.width : geo.size.width / 2)
          .offset(x: up == .partner ? geo.size.width / 2 : 0)
      }
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: up)
    }
    .background(DS.Color.foreground.swiftUI.opacity(0.06), in: Capsule())
  }

  /// Chủ máy đang nghỉ bao lâu; hết giờ thì sẵn sàng.
  @ViewBuilder private var restStatus: some View {
    if let rest {
      TimelineView(.periodic(from: .now, by: 0.5)) { context in
        Text(String(localized: "duo.rest.left \(RestTimer.label(seconds: rest.remaining(at: EpochMillis(context.date))))"))
          .contentTransition(.numericText(countsDown: true))
      }
    } else {
      Text(String(localized: up == .partner ? "duo.ready" : "duo.lifting"))
    }
  }

  private func half<S: View>(name: String, isNamed: Bool = true, up: Bool, symbol: String?, @ViewBuilder status: () -> S) -> some View {
    HStack(spacing: 10) {
      Group {
        if isNamed { Text(verbatim: String(name.prefix(1)).uppercased()) } else { Image(systemName: "person.fill") }
      }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(up ? DS.Color.primaryForeground.swiftUI : DS.Color.foreground.swiftUI)
        .frame(width: 34, height: 34)
        .background(up ? DS.Color.primary.swiftUI : DS.Color.foreground.swiftUI.opacity(0.1), in: Circle())
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: name)
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
        status()
          .font(DS.TextStyle.caption.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      Spacer(minLength: 0)
      if let symbol {
        Image(systemName: symbol)
          .font(.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .padding(.leading, 9)
    .padding(.trailing, 14)
    .frame(maxWidth: .infinity, minHeight: 52)
    .contentShape(Capsule())
  }
}

/// What the two of them did, side by side, once every set is done.
///
/// Kết quả của hai người khi xong hết set (mock 2, màn 4). Phần của bạn tập không được lưu vào lịch sử.
struct DuoSummary: View {
  let partner: String
  let mine: Int
  let theirs: Int

  var body: some View {
    HStack(spacing: 0) {
      side(String(localized: "duo.you"), mine)
      Divider()
      side(partner, theirs)
    }
    .fixedSize(horizontal: false, vertical: true)
    .background(DS.Color.foreground.swiftUI.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
  }

  private func side(_ name: String, _ sets: Int) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: name)
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Text(String(localized: "duo.sets \(sets)"))
        .font(DS.TextStyle.title2.monospacedDigit())
        .foregroundStyle(DS.Color.foreground.swiftUI)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Spacing.md)
    .accessibilityElement(children: .combine)
  }
}

/// One end of the barbell. It opens with the plates the last lifter used, then the plates to take off slide out and the ones
/// to put on slide in with an orange rim, so the picture says what the hands do.
///
/// Một đầu thanh đòn, vẽ bằng SwiftUI theo bánh tạ 3D của app. Mở ra là tạ của người vừa tập, rồi bánh cần tháo trượt ra,
/// bánh cần lắp trượt vào với viền cam.
struct BarbellEnd: View {
  let from: [Double]
  let change: BarLoad.Change
  var height: CGFloat = 158

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Bánh đang vẽ; `nil` = chưa đổi, còn tạ của người trước.
  @State private var shown: BarLoad.Change?

  private static let rim = Color(red: 0.93, green: 0.49, blue: 0.2)
  private struct Plate: Identifiable {
    let id: String
    let size: CGSize
    let x: CGFloat
    let isNew: Bool
    let isLast: Bool
  }

  /// Bánh nặng thì to và dày hơn; theo tỉ lệ với bánh lớn nhất nên kg và lb cùng một hình.
  private func plates(_ width: CGFloat) -> [Plate] {
    let all = shown?.after ?? from
    let kept = shown?.keep.count ?? from.count
    let top = max(all.max() ?? 20, 20)
    let thick = all.map { 11 + 17 * CGFloat(min(1, $0 / top)) }
    // Nhiều bánh quá thì mỏng lại cho vừa thẻ.
    let fit = min(1, width * 0.5 / max(1, thick.reduce(0, +)))
    var x = width * 0.2 + 8
    return all.indices.map { i in
      let tall = height * (0.42 + 0.58 * CGFloat(min(1, all[i] / top)).squareRoot())
      defer { x += thick[i] * fit + 2 }
      return Plate(
        id: "\(i)-\(all[i])", size: CGSize(width: thick[i] * fit, height: tall), x: x - tall * PlateShape.tilt / 2,
        isNew: i >= kept, isLast: i == all.count - 1)
    }
  }

  var body: some View {
    GeometryReader { geo in
      let collar = geo.size.width * 0.2
      let end = geo.size.width * 0.86
      ZStack(alignment: .leading) {
        rod(height: 9).frame(width: end)
          // thân đòn mờ dần vào thẻ, không đứt thẳng
          .mask { LinearGradient(colors: [.clear, .black, .black, .black, .black], startPoint: .leading, endPoint: .trailing) }
        rod(height: 15).frame(width: end - collar).offset(x: collar)
        rod(height: 30).frame(width: 12).offset(x: collar - 6)
        ForEach(plates(geo.size.width)) { plate in
          PlateShape(size: plate.size, rim: plate.isNew ? Self.rim : nil, logo: plate.isLast)
            .offset(x: plate.x)
            .transition(reduceMotion ? .opacity : .offset(x: geo.size.width * 0.4).combined(with: .opacity))
        }
      }
      .frame(width: geo.size.width, height: height, alignment: .leading)
    }
    .frame(height: height)
    .task(id: change) {
      if shown == nil, !reduceMotion { try? await Task.sleep(for: .milliseconds(450)) }
      withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.82)) { shown = change }
    }
    .accessibilityHidden(true)
  }

  private func rod(height: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: 2)
      .fill(LinearGradient(
        colors: [Color(white: 0.5), Color(white: 0.93), Color(white: 0.62), Color(white: 0.3)], startPoint: .top, endPoint: .bottom))
      .frame(height: height)
  }
}

/// A plate seen slightly from the outside: a thick edge and a narrow oval face with a hub and a cast rim.
private struct PlateShape: View {
  /// Mặt bánh nhìn nghiêng: bề ngang bằng chừng này bề cao.
  static let tilt: CGFloat = 0.3
  let size: CGSize
  let rim: Color?
  let logo: Bool

  var body: some View {
    let face = size.height * Self.tilt
    ZStack(alignment: .leading) {
      // thành bánh
      HStack(spacing: -face / 2) {
        Ellipse().frame(width: face)
        Rectangle().frame(width: size.width)
      }
      .foregroundStyle(LinearGradient(
        stops: [
          .init(color: Color(white: 0.42), location: 0), .init(color: Color(white: 0.2), location: 0.2),
          .init(color: Color(white: 0.1), location: 0.65), .init(color: Color(white: 0.03), location: 1),
        ], startPoint: .top, endPoint: .bottom))
      .mask(alignment: .leading) {
        HStack(spacing: -face / 2) {
          Ellipse().frame(width: face)
          Rectangle().frame(width: size.width)
        }
      }
      ZStack {
        Ellipse().fill(LinearGradient(
          colors: [Color(white: 0.27), Color(white: 0.12), Color(white: 0.07)], startPoint: .topLeading, endPoint: .bottomTrailing))
        Ellipse().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
        Ellipse()
          .strokeBorder(rim ?? Color(white: 0.34), lineWidth: rim == nil ? 1.2 : 2.6)
          .padding(.horizontal, face * 0.09).padding(.vertical, size.height * 0.07)
        if logo, size.height > 90 {
          Image("BrandMark").renderingMode(.template).resizable().scaledToFit()
            .foregroundStyle(Color(white: 0.72))
            .frame(width: size.height * 0.17, height: size.height * 0.17)
            .scaleEffect(x: Self.tilt * 1.15)
            .offset(y: -size.height * 0.27)
        }
        Ellipse()
          .fill(LinearGradient(colors: [Color(white: 0.9), Color(white: 0.4)], startPoint: .top, endPoint: .bottom))
          .frame(width: 24 * Self.tilt * 1.4, height: 24)
      }
      .frame(width: face, height: size.height)
      .offset(x: size.width)
    }
    .frame(height: size.height)
    .shadow(color: .black.opacity(0.35), radius: 5, x: 3, y: 4)
  }
}

extension BarLoad.Change {
  private static func list(_ plates: [Double]) -> String {
    plates.map { $0.formatted(.number.precision(.fractionLength(0...2)).locale(.app)) }.joined(separator: " + ")
  }

  /// Đủ bánh một bên khi đã đổi xong: "Mỗi bên 20 + 10 kg". `nil` = chỉ thanh đòn.
  func side(_ unit: WeightUnit) -> String? {
    after.isEmpty ? nil : String(localized: "duo.plates.side \(Self.list(after)) \(unit.label)")
  }

  /// "Lắp thêm 10 kg mỗi bên", "Tháo 10, lắp 5 kg mỗi bên", "Giữ nguyên tạ".
  func text(_ unit: WeightUnit) -> String {
    let list = Self.list
    switch (remove.isEmpty, add.isEmpty) {
    case (true, true): return String(localized: "duo.plates.same")
    case (true, false): return String(localized: "duo.plates.add \(list(add)) \(unit.label)")
    case (false, true): return String(localized: "duo.plates.remove \(list(remove)) \(unit.label)")
    case (false, false): return String(localized: "duo.plates.swap \(list(remove)) \(list(add)) \(unit.label)")
    }
  }
}

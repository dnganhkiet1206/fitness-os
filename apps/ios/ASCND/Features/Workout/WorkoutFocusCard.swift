import ASCNDCore
import ASCNDDesignSystem
import SwiftUI
import UIKit

/// Large 3D athlete on the active set card, bleeding off the right edge. An exercise with its own picture shows that
/// movement; any other shows the athlete standing in a pose with the trained muscles lit (`WorkoutArt.poseImage`).
///
/// Hình ở màn đang tập (Kiệt 27/12): bố cục lệch, người tập lớn và tràn ra khỏi mép phải của thẻ.
struct FocusArtView: View {
  let image: String
  let height: CGFloat
  /// Phần set của bài đã xong, 0…1: ánh sáng ấm dần theo buổi.
  var progress: Double = 0

  private enum Kind { case square, landscape, bust, standing }
  private var kind: Kind {
    if WorkoutArt.poseIsFullBody(image) { return .standing }
    if image.hasPrefix("workout-pose") { return .bust }
    return image.contains("bench") ? .landscape : .square
  }

  /// Cỡ hình và phần tràn ra mép phải, theo bề cao của khối đầu thẻ.
  private var scale: (height: CGFloat, shift: CGFloat) {
    switch kind {
    case .square: (1.08, 0.27)
    case .landscape: (0.86, 0.2)
    case .bust: (1.08, 0.12)
    case .standing: (1.08, 0.24)
    }
  }

  var body: some View {
    let h = height * scale.height
    Image(image)
      .resizable()
      .scaledToFit()
      .frame(height: h)
      .mask {
        // dáng nửa người: tan dần ở đùi, không đứt thẳng
        LinearGradient(
          stops: [.init(color: .black, location: 0), .init(color: .black, location: kind == .bust ? 0.8 : 1), .init(color: kind == .bust ? .clear : .black, location: 1)],
          startPoint: .top, endPoint: .bottom)
      }
      .offset(x: h * scale.shift)
      .frame(height: height, alignment: .bottom)
      .frame(maxWidth: .infinity, alignment: .trailing)
      .accessibilityHidden(true)
      .allowsHitTesting(false)
  }
}

/// Soft ambient light coming down from the top right corner of the card and fading out across it. No beam, no edge and no
/// pool on the floor, so it never reads as a stage. It breathes slowly and gets a little warmer as sets are finished; still
/// when Reduce Motion is on.
///
/// Ánh sáng nền toả từ góc trên phải xuống (Kiệt 27/12: "ambient rọi từ một góc xuống", "đừng làm như sân khấu"). Chỉ dùng
/// dải màu, không làm nhoè: chạy cả buổi tập mà không tốn pin.
struct AmbientLight: View {
  /// Bề cao khối đầu thẻ: ánh sáng tắt hẳn ở khoảng hai lần bề cao này.
  let reach: CGFloat
  var warmth: Double = 0

  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    // kích thước lấy ở NGOÀI nhịp sáng: để bên trong thì lúc mở màn, bề rộng cũng bị kéo theo 5 giây
    GeometryReader { geo in
      if reduceMotion {
        light.frame(width: geo.size.width, height: geo.size.height)
      } else {
        PhaseAnimator([1, 0.8]) { light.frame(width: geo.size.width, height: geo.size.height).opacity($0) } animation: { _ in
          .easeInOut(duration: 5)
        }
        .id(geo.size.width)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private var light: some View {
    let dark = scheme == .dark
    let k = (dark ? 0.34 : 0.3) * (0.85 + 0.3 * min(1, max(0, warmth)))
    let near = dark ? Color(red: 1, green: 0.72, blue: 0.47) : Color(red: 1, green: 0.7, blue: 0.42)
    let far = dark ? Color(red: 0.85, green: 0.45, blue: 0.25) : Color(red: 1, green: 0.78, blue: 0.6)
    // tâm sáng nằm ngoài góc thẻ: trong thẻ chỉ thấy phần loang, không thấy nguồn
    return RadialGradient(
      stops: [
        .init(color: near.opacity(k), location: 0), .init(color: near.opacity(k * 0.72), location: 0.22),
        .init(color: far.opacity(k * 0.38), location: 0.5), .init(color: far.opacity(k * 0.12), location: 0.76),
        .init(color: far.opacity(0), location: 1),
      ], center: .init(x: 1.06, y: -0.05), startRadius: 0, endRadius: reach * 2.1)
  }
}

/// The sets of the current exercise in one strip: done sets show what was lifted, the current one carries the accent
/// mark, later ones show the plan. A done set opens the editor.
///
/// Dải set của bài đang tập: set xong ghi số đã nâng (chạm để sửa), set đang tập có vạch màu nhấn.
struct SetStrip: View {
  struct Item: Identifiable, Equatable {
    let id: String
    /// "60 × 5"
    let value: String
    /// "Set 1" / "Khởi động"
    let title: String
    let done: Bool
    let current: Bool
  }

  let items: [Item]
  let onEdit: (() -> Void)?

  // Các set bám lề trái, mỗi set một cột; nhiều quá thì vuốt ngang.
  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: DS.Spacing.md) {
          ForEach(items) { cell($0).frame(minWidth: 64, alignment: .leading).id($0.id) }
        }
      }
      .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      .onAppear { center(proxy) }
      .onChange(of: items) { center(proxy) }
    }
  }

  private func center(_ proxy: ScrollViewProxy) {
    if let id = items.first(where: \.current)?.id { proxy.scrollTo(id, anchor: .center) }
  }

  @ViewBuilder private func cell(_ item: Item) -> some View {
    let label = VStack(alignment: .leading, spacing: 2) {
      Capsule()
        .fill(item.current ? WorkoutsHomeView.accent : .clear)
        .frame(width: 28, height: 3)
        .padding(.bottom, 4)
      Text(verbatim: item.current ? item.title : item.value)
        .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
        .foregroundStyle(item.done || item.current ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
      HStack(spacing: 3) {
        if item.done { Image(systemName: "checkmark").imageScale(.small) }
        Text(verbatim: item.current ? String(localized: "ws.strip.now") : item.title)
      }
      .font(DS.TextStyle.caption)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .lineLimit(1)
    .fixedSize()
    .frame(minHeight: 44)
    .contentShape(Rectangle())
    if item.done, let onEdit {
      Button(action: onEdit) { label }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(item.title), \(item.value)"))
        .accessibilityHint(Text(String(localized: "ws.edit.hint")))
    } else {
      label
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: item.current
          ? "\(item.title), \(String(localized: "ws.strip.now"))" : "\(item.title), \(item.value)"))
    }
  }
}

/// One large number the user can type into, with minus and plus below it. The whole number area opens the keyboard and
/// the old value is selected, so typing replaces it.
///
/// Số lớn của màn đang tập: chạm vào số (hay chỗ trống quanh nó) là gõ tay, − / + ở dưới để chỉnh nhanh.
struct FocusNumber: View {
  @Binding var text: String
  let unitLabel: String
  let name: String
  let editable: Bool
  var keyboard: UIKeyboardType = .decimalPad
  var placeholder = "0"
  let focus: FocusState<WorkoutView.FieldFocus?>.Binding
  let field: WorkoutView.FieldFocus
  /// Số chính của thẻ (tạ): lớn hơn hẳn số reps.
  var lead = false
  let step: (String, Int) -> String

  private var focused: Bool { focus.wrappedValue == field }
  /// "102,5" vẫn vừa nửa thẻ trên iPhone nhỏ.
  private var size: CGFloat {
    switch max(text.count, text.isEmpty ? placeholder.count : 0) {
    case ...3: lead ? 68 : 46
    case 4: lead ? 56 : 38
    default: lead ? 46 : 30
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      VStack(spacing: 0) {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          TextField(placeholder, text: $text)
            .keyboardType(keyboard)
            .multilineTextAlignment(.center)
            .font(.system(size: size, weight: .bold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            // Vạch đúng bề ngang con số: dấu hiệu gõ được; đang gõ thì đậm lên.
            .overlay(alignment: .bottom) {
              Capsule()
                .fill(DS.Color.foreground.swiftUI.opacity(focused ? 0.9 : editable ? 0.18 : 0))
                .frame(height: 2)
                .offset(y: lead ? 1 : 6)
            }
            .focused(focus, equals: field)
            .disabled(!editable)
            .accessibilityLabel(Text(verbatim: name))
            .accessibilityHint(Text(String(localized: "ws.input.hint")))
          Text(verbatim: unitLabel)
            .font(DS.TextStyle.body.weight(.medium))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.bottom, lead ? 0 : 5)  // chân số reps thẳng với chân số tạ
        .frame(height: 76, alignment: .bottom)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .onTapGesture { if editable { focus.wrappedValue = field } }
      HStack(spacing: DS.Spacing.sm) {
        button("minus", String(localized: "ws.step.dec \(name)"), -1)
        button("plus", String(localized: "ws.step.inc \(name)"), 1)
      }
    }
    .dsHaptic(.selection, trigger: text)
  }

  private func button(_ symbol: String, _ label: String, _ by: Int) -> some View {
    Button { text = step(text, by) } label: {
      Image(systemName: symbol)
        .font(.system(size: 19, weight: .semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(maxWidth: lead ? .infinity : 56)
        .frame(height: 48)
        .background(DS.Color.foreground.swiftUI.opacity(0.07), in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(TodayPressStyle())
    .buttonRepeatBehavior(.enabled)
    .disabled(!editable)
    .opacity(editable ? 1 : 0.4)
    .accessibilityLabel(Text(verbatim: label))
  }
}

extension View {
  /// Cuộn xuống thì thẻ mờ dần dưới thanh tiêu đề, không bị cắt ngang.
  @ViewBuilder func softTopEdge() -> some View {
    if #available(iOS 26, *) { scrollEdgeEffectStyle(.soft, for: .top) } else { self }
  }

  /// Khối đầu thẻ đang tập: chữ bên trái, hình lớn tràn ra mép phải. Chữ rất lớn hay bài gõ tay thì hình xuống dưới chữ.
  @ViewBuilder func focusHero(_ figure: FocusArtView, stacked: Bool) -> some View {
    if stacked {
      VStack(alignment: .leading, spacing: 0) {
        self
        figure.padding(.trailing, -DS.Spacing.card)
      }
    } else {
      containerRelativeFrame(.horizontal, alignment: .leading) { w, _ in w * 0.42 }
        .frame(height: figure.height, alignment: .top)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .trailing) { figure.padding(.trailing, -DS.Spacing.card) }
    }
  }
}

import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Cụm nút góc trên phòng Koa: loa, chiều sâu, ô xu, nút thu gọn. Mỗi nút có chuyển động nói đúng việc của nó (Kiệt 31/12: "thêm
/// animation cho phần 3 nút bấm ở xu"): loa phát sóng ra rồi tắt sóng, ba trục xoay một vòng trong không gian, nút thu gọn đứng
/// yên một chỗ còn các nút khác lần lượt trượt vào sau nó. Giảm chuyển động: đổi ngay, không bay không xoay.
struct KoaRoomControls<Coins: View>: View {
  @Binding var soundOff: Bool
  @Binding var spatialOff: Bool
  @Binding var folded: Bool
  /// Số xu; tăng thì ô xu nảy một nhịp.
  let balance: Int
  @ViewBuilder let coins: Coins

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var spin = 0.0
  @State private var coinPop = 0
  @State private var waves = 0
  /// Bản đang vẽ của `folded`: `@AppStorage` đổi giá trị ngoài `withAnimation`, nên nền co ngay còn biểu tượng thì vẫn bay.
  @State private var closed: Bool?

  private var isFolded: Bool { closed ?? folded }

  private func slide(_ order: Int) -> AnyTransition {
    guard !reduceMotion else { return .opacity }
    let move = AnyTransition.offset(x: 26).combined(with: .scale(scale: 0.5, anchor: .trailing)).combined(with: .opacity)
    let step = 0.045
    // mở: nút gần nút thu gọn ra trước; gập: nút xa vào trước
    return .asymmetric(
      insertion: move.animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.32).delay(step * Double(2 - order))),
      removal: move.animation(reduceMotion ? nil : .easeIn(duration: 0.16).delay(step * Double(order) * 0.6)))
  }

  var body: some View {
    if !isFolded {
      sound.transition(slide(0))
      spatial.transition(slide(1))
      coins
        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(balance)))
        .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: balance)
        .keyframeAnimator(initialValue: 1.0, trigger: coinPop) { view, scale in
          view.scaleEffect(scale)
        } keyframes: { _ in
          KeyframeTrack {
            CubicKeyframe(1.18, duration: 0.12)
            SpringKeyframe(1, duration: 0.45, spring: .bouncy)
          }
        }
        .onChange(of: balance) { old, new in if new > old, !reduceMotion { coinPop += 1 } }
        .transition(slide(2))
    }
    fold
  }

  private var sound: some View {
    Button {
      soundOff.toggle()
      if !soundOff, !reduceMotion { waves += 1 }
    } label: {
      // một hình loa duy nhất: đổi qua `speaker.slash` thì hai hình chồng nhau vài khung hình
      Image(systemName: "speaker.wave.2", variableValue: soundOff ? 0 : 1)
        .font(.system(size: 16, weight: .semibold))
        .symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeat(2).speed(1.4), value: waves)
        .opacity(soundOff ? 0.4 : 1)
        .overlay { slash(soundOff) }
        .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: soundOff)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(KoaRoomControlStyle())
    .dsHaptic(.selection, trigger: soundOff)
    .accessibilityLabel(Text(soundOff ? "mr.sound.on.a11y" : "mr.sound.off.a11y"))
  }

  /// Gạch chéo "đang tắt", vẽ dần từ góc trái trên.
  private func slash(_ off: Bool) -> some View {
    Capsule()
      .frame(width: 24, height: 2)
      .scaleEffect(x: off ? 1 : 0, anchor: .leading)
      .rotationEffect(.degrees(45))
      .opacity(off ? 1 : 0)
  }

  private var spatial: some View {
    Button {
      spatialOff.toggle()
      guard !reduceMotion else { return }
      // luôn trọn vòng để dừng lại đúng hướng: bật xoay tới, tắt xoay lui
      withAnimation(.spring(duration: 0.75, bounce: 0.28)) { spin += spatialOff ? -360 : 360 }
    } label: {
      Image(systemName: "move.3d")
        .font(.system(size: 16, weight: .semibold))
        .rotation3DEffect(.degrees(spin), axis: (x: 0.25, y: 1, z: 0), perspective: 0.6)
        .opacity(spatialOff ? 0.35 : 1)
        .overlay { slash(spatialOff) }
        .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: spatialOff)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(KoaRoomControlStyle())
    .dsHaptic(.selection, trigger: spatialOff)
    .accessibilityLabel(Text("mr.spatial.a11y"))
    .accessibilityValue(Text(spatialOff ? "mr.spatial.off" : "mr.spatial.on"))
    .accessibilityIdentifier("koa.room.spatial")
  }

  private var fold: some View {
    Button {
      withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.18)) { closed = !isFolded }
      folded = isFolded
    } label: {
      Image(systemName: isFolded ? "ellipsis" : "chevron.right")
        .font(.system(size: isFolded ? 16 : 13, weight: .bold))
        .foregroundStyle(DS.Color.foreground.swiftUI.opacity(isFolded ? 1 : 0.6))
        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        .frame(width: isFolded ? 44 : 36, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(KoaRoomControlStyle())
    .dsHaptic(.selection, trigger: isFolded)
    .accessibilityLabel(Text(isFolded ? "mr.top.unfold.a11y" : "mr.top.fold.a11y"))
    .accessibilityIdentifier(isFolded ? "koa.room.topUnfold" : "koa.room.topFold")
  }
}

/// Nút nhỏ trong cụm: lún xuống rồi nảy lại, rõ hơn `TodayPressStyle` vì chỉ có một biểu tượng.
private struct KoaRoomControlStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .contentShape(Rectangle())
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.8 : 1)
      .opacity(configuration.isPressed ? 0.7 : 1)
      .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.5), value: configuration.isPressed)
  }
}

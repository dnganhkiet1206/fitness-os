import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Căn phòng của Koa vẽ đứng yên: đúng tranh của phòng thật (`StudioTall` + `StudioScene`), nhìn qua khung `rect`
/// (toạ độ phòng, 390 ngang). Phòng thay đồ, ô đồ phòng và ảnh chia sẻ dùng chung, nên món thấy ở đây là món sẽ treo
/// trong phòng.
struct RoomPicture: View, Equatable {
  let options: StudioScene.Options
  let rect: CGRect

  static func options(equipped: [String], light: Bool, lang: String, rank: Int) -> StudioScene.Options {
    var o = StudioScene.Options()
    let on = Set(equipped)
    o.look = true
    o.stage = KoaPlatform.active(equipped: on)
    o.decor = MascotShop.decorChoice(equipped: on)
    o.energy = 0.8
    o.light = light
    o.lamp = !light
    o.lang = lang
    o.board = RoomBoard.rankOnly(rank, lang: lang)
    o.label = "Koa"
    return o
  }

  var body: some View {
    var props = options
    props.omit = StudioTall.omit(options)
    let behind = StudioTall.layers.map { ($0.id == "cone", StudioPlans.tall(options, $0.id)) }
    let front = StudioPlans.room(props)
    return Canvas { ctx, size in
      let k = max(size.width / rect.width, size.height / rect.height)
      var c = ctx
      c.translateBy(x: (size.width - rect.width * k) / 2 - rect.minX * k, y: (size.height - rect.height * k) / 2 - rect.minY * k)
      c.scaleBy(x: k, y: k)
      for (soft, plan) in behind {
        if soft {
          c.drawLayer { l in
            l.addFilter(.blur(radius: StudioTall.coneBlur * k))
            KoaCanvas.draw(plan, in: &l)
          }
        } else {
          KoaCanvas.draw(plan, in: &c)
        }
      }
      KoaCanvas.draw(front, in: &c)
    }
    .accessibilityHidden(true)
  }
}

/// Sân khấu của phòng thay đồ (23/12): chính căn phòng của Koa, một máy quay. Tab Trang phục nhìn cả người Koa trên
/// bục; tab Đồ phòng máy quay tới đúng chỗ đang chọn và Koa bước ra ngoài, trừ sân khấu. Thay cho phòng thử đồ
/// vẽ riêng (khác màu, khác nét với phòng thật).
struct ShopStage: View {
  /// Đồ đang mặc + đang thử, kể cả đồ phòng và sân khấu.
  let equipped: [String]
  /// `nil` = Koa; còn lại là một chỗ của `StudioScene.decorSpots`.
  var spot: String?
  /// Tủ đồ đã đọc xong. Trước đó đồ hiện sẵn trên người, không diễn cảnh mặc.
  var ready = true
  /// Tăng mỗi lần mua xong: Koa nhún mừng.
  var cheers = 0
  var rank = 0
  var daytime = false
  /// Phần trên bị thanh điều hướng che, phần dưới bị bảng chọn đè.
  var top: CGFloat = 0
  var bottom: CGFloat = 0
  /// Chạm vào đồ vật trong phòng để chọn chỗ của nó; `nil` = không nhận chạm.
  var pick: ((String) -> Void)?
  /// Chạm vào một chỗ trên người Koa để mở đúng ô đồ ấy; `nil` = không nhận chạm.
  var pickSlot: ((KoaFlags.Slot) -> Void)?

  /// Lượt thay đồ đang diễn; giữ lại sau khi xong để lượt sau nối tiếp.
  @State private var act: KoaDressing?
  @State private var playing = false
  @State private var turn = 0
  @State private var landed = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.locale) private var locale

  /// Phần phòng vẽ sẵn cho máy quay.
  private static let world = CGRect(x: 0, y: -210, width: 390, height: 760)
  private static let koaWidth = 152.0
  /// Cả người Koa và mép bục, có chừa lề.
  static let koaRect = CGRect(x: 98, y: 215, width: 194, height: 250)

  /// Khung ôm món đồ của từng chỗ: máy quay nhắm vào đây, chạm vào đây thì chọn chỗ ấy.
  static let spots: [String: CGRect] = [
    "shelf": CGRect(x: 0, y: 226, width: 146, height: 182),
    "board": CGRect(x: RoomPanel.rect.x - 6, y: RoomPanel.rect.y - 8, width: RoomPanel.rect.w + 12, height: 78),
    "window": CGRect(x: 206, y: -151, width: 162, height: 311),
    "plants": CGRect(x: 270, y: 308, width: 120, height: 134),
    "lamp": CGRect(x: 130, y: -150, width: 130, height: 140),
    "podium": CGRect(x: 50, y: 376, width: 290, height: 78),
    RoomScene.spot: CGRect(x: 0, y: -60, width: 390, height: 510),
    "rug": CGRect(x: 0, y: 454, width: 390, height: 52),
    "floor": CGRect(x: 0, y: 506, width: 390, height: 44),
  ]

  var body: some View {
    GeometryReader { g in
      let k = g.size.width / StudioScene.width
      let shot = Self.camera(spot, size: g.size, top: top, bottom: bottom)
      let out = Self.away(spot)
      ZStack(alignment: .topLeading) {
        RoomPicture(options: options, rect: Self.world)
          .equatable()
          .frame(width: Self.world.width * k, height: Self.world.height * k)
          .id(options)
          .transition(.opacity)
        MascotFigureView(
          emotion: .idle, equipped: equipped, size: (Self.koaWidth * k * 1.3).rounded(), dressing: playing ? act : nil)
          .environment(\.koaAmbience, .room(options, weather: .clear))
          .id(reduceMotion ? outfit : [:])
          .transition(.opacity)
          .scaleEffect(1 / 1.3, anchor: .bottom)
          .offset(y: 6 * k)
          .position(
            x: 195 * k,
            y: (412 - Self.world.minY) * k - Self.koaWidth * k * 1.3 * KoaMath.aspect / 2)
          .opacity(out ? 0 : 1)
          .accessibilityHidden(true)
        if let pick {
          ForEach(["window", "shelf", "board", "plants", "floor", "rug", "podium", "lamp"], id: \.self) { s in
            if let r = Self.spots[s] { hit(s, r, k: k, pick) }
          }
        }
        if let pickSlot {
          ForEach(Self.parts, id: \.slot) { part in
            Button {
              pickSlot(part.slot)
            } label: {
              Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: part.rect.width * k, height: part.rect.height * k)
            .offset(x: part.rect.minX * k, y: (part.rect.minY - Self.world.minY) * k)
          }
          // hàng ô dưới bảng đã đọc đủ các chỗ này
          .accessibilityHidden(true)
        }
      }
      .frame(width: Self.world.width * k, height: Self.world.height * k, alignment: .topLeading)
      .scaleEffect(shot.zoom, anchor: .topLeading)
      .offset(x: shot.offset.width, y: shot.offset.height)
      .animation(reduceMotion ? nil : .smooth(duration: 0.55), value: spot)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: options)
      .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
    }
    .clipped()
    // Cắt hình không cắt vùng chạm: không có dòng này thì chạm ngoài khung vẫn đổi chỗ đang chọn.
    .contentShape(Rectangle())
    .onChange(of: outfit, initial: true) { old, new in change(from: old, to: new) }
    .onChange(of: cheers) { _, _ in
      guard !reduceMotion, var a = act else { return }
      a.cheer(at: Self.now)
      play(a)
    }
    .task(id: turn) { await follow() }  // load-task: chỉ hẹn giờ cho tiếng và rung, không đọc dữ liệu
    .dsHaptic(.button, trigger: landed)
  }

  private var outfit: KoaFlags.Worn { KoaEmotion.worn(equipped, emotion: .idle) }

  private static var now: Double { Date.now.timeIntervalSinceReferenceDate * 1000 }

  /// Đồ trên người đổi: diễn cảnh mặc / tháo. Lúc mới mở trang hay khi tắt chuyển động thì chỉ thay hình.
  private func change(from old: KoaFlags.Worn, to new: KoaFlags.Worn) {
    guard ready, old != new, !reduceMotion else {
      if act == nil || old != new { act = KoaDressing(worn: new, at: Self.now) }
      playing = false
      return
    }
    var a = act ?? KoaDressing(worn: old, at: Self.now)
    a.change(to: new, at: Self.now)
    play(a)
  }

  private func play(_ a: KoaDressing) {
    act = a
    playing = true
    turn += 1
  }

  /// Tiếng và rung đúng lúc món đồ chuyển động và yên chỗ.
  private func follow() async {
    guard playing, let act else { return }
    let from = Self.now
    for cue in act.cues where cue.at >= from - 30 {
      if cue.at > Self.now { try? await Task.sleep(for: .milliseconds(cue.at - Self.now)) }
      guard !Task.isCancelled else { return }
      switch cue.kind {
      case .cloth: KoaSound.play(.rustle, gain: 0.8)
      case .land:
        KoaSound.play(.click, gain: 0.7)
        landed += 1
      case .hop: KoaSound.play(.hop, gain: 0.5)
      }
    }
    if act.end > Self.now { try? await Task.sleep(for: .milliseconds(act.end - Self.now)) }
    if !Task.isCancelled { playing = false }
  }

  /// Từng chỗ trên người Koa trong toạ độ phòng.
  private static let parts: [(slot: KoaFlags.Slot, rect: CGRect)] = [
    (.head, CGRect(x: 138, y: 215, width: 114, height: 116)),
    (.hand, CGRect(x: 134, y: 336, width: 122, height: 36)),
    (.top, CGRect(x: 162, y: 331, width: 66, height: 37)),
    (.bottom, CGRect(x: 158, y: 368, width: 74, height: 22)),
    (.shoes, CGRect(x: 152, y: 390, width: 86, height: 28)),
  ].filter { MascotShop.liveSlots.contains($0.slot) }

  private var options: StudioScene.Options {
    var o = RoomPicture.options(equipped: equipped, light: daytime, lang: String(locale.identifier.prefix(2)), rank: rank)
    // ban ngày đèn tắt; đang xem đèn thì bật để thấy món sẽ mua
    if spot == "lamp" { o.lamp = true }
    // Koa bước ra ngoài thì bóng trên bục cũng đi theo (23/12: bục trống mà bóng còn nguyên)
    o.cast = !Self.away(spot)
    return o
  }

  /// Koa nhường chỗ cho món đồ, trừ khi xem sân khấu.
  private static func away(_ spot: String?) -> Bool { spot.map { !underfoot.contains($0) } ?? false }
  /// Thứ nằm dưới chân Koa: xem cùng Koa, một góc máy, để thấy sân khấu, thảm và sàn hợp nhau thế nào.
  private static let underfoot: Set<String> = ["podium", "rug", "floor", RoomScene.spot]

  /// Khung hình của một chỗ: vừa phần còn thấy, không lộ ra ngoài phần phòng đã vẽ. `zoom` so với phòng vừa bề ngang.
  static func camera(_ spot: String?, size: CGSize, top: CGFloat, bottom: CGFloat) -> (zoom: CGFloat, offset: CGSize) {
    let k = size.width / StudioScene.width
    let room = max(80, size.height - top - bottom)
    let koa = !away(spot)
    let r = koa && spot != RoomScene.spot ? koaRect : spots[spot ?? ""] ?? koaRect
    let pad = koa ? 0.0 : 26.0
    let fit = min(size.width / (r.width + 2 * pad), room / (r.height + 2 * pad)) / k
    // hai mép tranh có viền tối: luôn nhìn vào trong một chút, như phòng thật
    let zoom = min(max(1.05, fit), spot != nil && koa ? 1.08 : koa ? 1.4 : 1.7)
    let s = k * zoom
    var x = size.width / 2 - r.midX * s
    var y = top + room / 2 - (r.midY - world.minY) * s
    // Koa đứng trên mép bảng chọn: chỗ thừa dồn lên trên đầu, dưới thanh điều hướng
    if spot == nil { y = max(y, size.height - bottom - (452 - world.minY) * s) }
    // cửa sổ cao hơn khung: nhìn nửa dưới, nơi có cảnh
    if r.height * s > room { y = size.height - bottom - (r.maxY - world.minY) * s - 10 }
    x = min(-9 * s, max(size.width - (world.width - 9) * s, x))
    y = min(0, max(size.height - world.height * s, y))
    return (zoom, CGSize(width: x, height: y))
  }

  private func hit(_ s: String, _ r: CGRect, k: CGFloat, _ pick: @escaping (String) -> Void) -> some View {
    Button {
      pick(s)
    } label: {
      Color.clear.contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .frame(width: r.width * k, height: r.height * k)
    .offset(x: r.minX * k, y: (r.minY - Self.world.minY) * k)
    .accessibilityLabel(Text(verbatim: ShopView.spotName(s)))
    .accessibilityAddTraits(spot == s ? .isSelected : [])
  }
}

/// Một món của tủ đồ trong ô vuông: đồ mặc là chính món ấy trên phông sáng (món đen vẫn rõ), đồ phòng là góc phòng có
/// món ấy.
struct ShopThumb: View {
  let item: MascotShop.Item?
  /// Chỗ của món gốc (`item == nil`).
  var spot: String?
  /// Bối cảnh mà món được xem trong đó.
  var scene: RoomScene?
  @Environment(\.colorScheme) private var scheme
  @Environment(\.locale) private var locale

  static let frames: [String: CGRect] = [
    "shelf": CGRect(x: -6, y: 222, width: 180, height: 190),
    "board": CGRect(x: RoomPanel.rect.x - 6, y: RoomPanel.rect.y - 46, width: RoomPanel.rect.w + 12, height: RoomPanel.rect.w + 12),
    "window": CGRect(x: 186, y: -52, width: 204, height: 204),
    "plants": CGRect(x: 248, y: 300, width: 142, height: 146),
    "lamp": CGRect(x: 110, y: -160, width: 170, height: 170),
    "podium": CGRect(x: 28, y: 261, width: 334, height: 334),
    RoomScene.spot: CGRect(x: 0, y: -165, width: 390, height: 390),
    "rug": CGRect(x: -6, y: 352, width: 186, height: 186),
    "floor": CGRect(x: 100, y: 366, width: 186, height: 186),
  ]

  var body: some View {
    if let item, item.kind == .outfit {
      WardrobeThumb(item: item).background { ShopBackdrop() }
    } else {
      let place = item.map { MascotShop.isStage($0) ? "podium" : $0.slot ?? "podium" } ?? spot ?? "podium"
      RoomPicture(options: room(place), rect: Self.frames[place] ?? .zero).equatable()
    }
  }

  private func room(_ place: String) -> StudioScene.Options {
    var o = RoomPicture.options(
      equipped: [item?.key, scene?.itemKey].compactMap(\.self), light: scheme == .light, lang: String(locale.identifier.prefix(2)), rank: 2)
    if place == "lamp" { o.lamp = true }
    // ô sàn / thảm: cất bục đi để thấy trọn chất liệu
    if place == "floor" || place == "rug" { o.bareStage = true }
    if place == "floor" { o.decor["rug"] = RoomGround.Rug.none.rawValue }
    o.cast = false
    return o
  }
}

/// Phông của ô đồ mặc: sáng dần từ trên xuống như có đèn rọi, đủ sáng để nón và giày đen không chìm.
struct ShopBackdrop: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let dark = scheme == .dark
    RadialGradient(
      colors: dark ? [Color(hex: "#8A7B6E"), Color(hex: "#4A403A")] : [Color(hex: "#FFFDF9"), Color(hex: "#E9DECF")],
      center: UnitPoint(x: 0.5, y: 0.3), startRadius: 4, endRadius: 110)
  }
}

/// Ảnh Koa trong phòng để gửi đi: Koa mặc đồ đang mặc, logo app ở góc. Vẽ lúc bấm chia sẻ.
struct KoaRoomPhoto: Transferable {
  let equipped: [String]
  let rank: Int
  let daytime: Bool
  let lang: String

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .png) { item in try await item.png() }
  }

  @MainActor func png() throws -> Data {
    let renderer = ImageRenderer(content: KoaRoomPhotoCard(photo: self).environment(\.locale, Locale.app))
    renderer.scale = 3
    guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
    return data
  }
}

/// 1080 × 1350 ở scale 3, cùng khuôn với các ảnh chia sẻ khác. Khung bắt đầu ngay dưới biển logo treo tường (23/12:
/// khung cũ cắt ngang tấm biển và Koa chỉ chiếm hơn một phần ba bề ngang), nên logo đặt ở góc ảnh.
struct KoaRoomPhotoCard: View {
  let photo: KoaRoomPhoto

  var body: some View {
    let rect = CGRect(x: 44, y: 64, width: 330, height: 412.5)
    let k = 360 / rect.width
    ZStack(alignment: .topLeading) {
      RoomPicture(
        options: RoomPicture.options(equipped: photo.equipped, light: photo.daytime, lang: photo.lang, rank: photo.rank),
        rect: rect)
      KoaFigureView(
        expression: .happy, worn: KoaEmotion.worn(photo.equipped), size: 152 * k, animated: false, paper: photo.daytime,
        build: photo.rank)
        .environment(\.koaAmbience, .room(RoomPicture.options(equipped: photo.equipped, light: photo.daytime, lang: photo.lang, rank: photo.rank), weather: .clear))
        .position(x: (195 - rect.minX) * k, y: (418 - rect.minY) * k - 152 * k * KoaMath.aspect / 2)
      Image("BrandMark").resizable().renderingMode(.template).scaledToFit().frame(height: 30)
        .foregroundStyle(photo.daytime ? Color.black.opacity(0.7) : .white.opacity(0.9))
        .padding(18)
    }
    .frame(width: 360, height: 450)
    .clipped()
  }
}

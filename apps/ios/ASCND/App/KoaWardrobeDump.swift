#if DEBUG
  import ASCNDCore
  import SwiftUI

  /// Soát độ vừa của tủ đồ (29/10): vẽ Koa mặc TỪNG món ở vài hạng vóc dáng và tư thế,
  /// ghi PNG vào Documents/wardrobe để ghép bảng bằng `magick montage`.
  /// `SIMCTL_CHILD_ASCND_DEBUG_WARDROBE=1 xcrun simctl launch <máy> com.ascnd.fitnessos.dev`
  struct KoaWardrobeDump: View {
    static var enabled: Bool { ProcessInfo.processInfo.environment["ASCND_DEBUG_WARDROBE"] == "1" }

    @State private var done = 0

    var body: some View {
      Text(verbatim: "wardrobe dump \(done)")
        .task { await dump() }
    }

    private struct Cell {
      let label: String
      let view: AnyView
      init(label: String, view: some View) {
        self.label = label
        self.view = AnyView(view)
      }
    }

    @MainActor private func write(_ name: String, _ cells: [Cell], columns: Int, scale: CGFloat = 1, to dir: URL) {
      let rows = stride(from: 0, to: cells.count, by: columns).map { Array(cells[$0..<min($0 + columns, cells.count)]) }
      let grid = Grid(horizontalSpacing: 6, verticalSpacing: 6) {
        ForEach(rows.indices, id: \.self) { r in
          GridRow {
            ForEach(rows[r].indices, id: \.self) { c in
              VStack(spacing: 2) {
                rows[r][c].view.frame(width: 230, height: 280)
                Text(verbatim: rows[r][c].label).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
              }
              .padding(4).background(Color(red: 0.17, green: 0.15, blue: 0.3))
            }
          }
        }
      }
      let renderer = ImageRenderer(content: grid.padding(6).background(Color.black))
      renderer.scale = scale
      try? renderer.uiImage?.pngData()?.write(to: dir.appending(path: "sheet_\(name).png"))
    }

    @MainActor private func sheet(_ name: String, _ cells: [(String, AnyView)], _ columns: Int, _ scheme: ColorScheme, _ dir: URL) {
      let grid = LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 10) {
        ForEach(cells.indices, id: \.self) { i in
          VStack(spacing: 2) {
            cells[i].1
            Text(verbatim: cells[i].0).font(.system(size: 12, weight: .semibold))
          }
        }
      }
      let renderer = ImageRenderer(
        content: grid.padding(12).frame(width: 1640)
          .background(scheme == .dark ? Color(red: 0.055, green: 0.055, blue: 0.067) : .white).environment(\.colorScheme, scheme))
      renderer.scale = 1
      try? renderer.uiImage?.pngData()?.write(to: dir.appending(path: "\(name).png"))
    }

    @MainActor private func sheets(_ dir: URL) async {
      for slot in KoaFlags.Slot.allCases {
        let sold = MascotShop.onSale.filter { $0.slot == slot.rawValue }
        var cells: [Cell] = []
        for it in sold {
          let worn: KoaFlags.Worn = [slot: it.koaId ?? ""]
          for build in [0, 5] {
            cells.append(Cell(
              label: "\(it.name.vi) · b\(build)",
              view: KoaFigureView(worn: worn, size: 210, animated: false, build: build)))
          }
          cells.append(Cell(
            label: "\(it.koaId ?? "") · ta-da",
            view: KoaFigureView(gesture: .taDa, worn: worn, size: 210, animated: false, build: 2)))
        }
        write("items_\(slot.rawValue)", cells, columns: 6, to: dir)
        await Task.yield()
      }
      for (name, build) in [("b0", 0), ("b5", 5)] {
        write(
          "gestures_\(name)",
          KoaGesture.allCases.map {
            Cell(label: $0.rawValue, view: KoaFigureView(gesture: $0, size: 210, animated: false, build: build))
          }
            + KoaFlags.Pose.allCases.map {
              Cell(label: "pose \($0.rawValue)", view: KoaFigureView(pose: $0, size: 210, animated: false, build: build))
            }, columns: 6, to: dir)
      }
      // Phối thật: đồ + dáng ngồi / cầm tạ / đi ngủ, và mặt của lúc đợi tập
      func fig(_ label: String, _ e: KoaFlags.Expression, _ p: KoaFlags.Pose, _ worn: KoaFlags.Worn, _ g: KoaGesture? = nil, _ b: Int = 2) -> Cell {
        Cell(label: label, view: KoaFigureView(expression: e, pose: p, gesture: g, worn: worn, size: 210, animated: false, build: b))
      }
      let sets: [(String, KoaFlags.Worn)] = MascotShop.liveCollections.map { ($0.id, KoaEmotion.worn($0.itemKeys)) }
      write(
        "sets_poses",
        sets.flatMap { id, worn in
          [
            fig("\(id) đứng", .content, .idle, worn),
            fig("\(id) tạ", .grit, .lifting, worn), fig("\(id) ngồi", .gymPant, .relaxing, worn),
          ]
        }, columns: 4, to: dir)
      await Task.yield()
      write(
        "sets_gestures",
        sets.flatMap { id, worn in
          [
            fig("\(id) nhảy", .grin, .idle, worn, .cheer), fig("\(id) ta-da", .grin, .idle, worn, .taDa),
            fig("\(id) b0", .content, .idle, worn, nil, 0), fig("\(id) b3", .content, .idle, worn, nil, 3),
            fig("\(id) b5", .content, .idle, worn, nil, 5),
          ]
        }, columns: 6, to: dir)
      await Task.yield()
      write(
        "sets_ranks",
        sets.flatMap { id, worn in
          [
            fig("\(id) tạ b5", .grit, .lifting, worn, nil, 5), fig("\(id) ngồi b5", .gymPant, .relaxing, worn, nil, 5),
            fig("\(id) nhảy b5", .grin, .idle, worn, .cheer, 5),
          ]
        }, columns: 4, to: dir)
      await Task.yield()
      write(
        "faces",
        KoaFlags.Expression.allCases.map {
          Cell(label: $0.rawValue, view: KoaFigureView(expression: $0, size: 210, animated: false, build: 2))
        }, columns: 8, to: dir)
      write(
        "emotions",
        KoaEmotion.Emotion.allCases.map {
          let s = KoaEmotion.state($0)
          return Cell(
            label: $0.rawValue,
            view: KoaFigureView(expression: s.expression, pose: s.pose, worn: s.outfit, size: 210, animated: false, build: 2))
        }, columns: 6, to: dir)
    }

    /// Mỗi món một dải phim: 15 khung từ lúc chạm tới lúc Koa đứng yên.
    @MainActor private func dressing(_ dir: URL) async {
      typealias W = KoaFlags.Worn
      let full: W = [.head: "beanie", .top: "hoodie", .bottom: "jogger", .shoes: "runner"]
      var acts: [(String, W, W, Int)] = []
      for (slot, id) in [
        (KoaFlags.Slot.head, "cap"), (.top, "tee"), (.top, "tank"), (.bottom, "short"), (.shoes, "sneaker"), (.back, "hydro"), (.hand, "wrap"),
      ] {
        acts.append(("on_\(slot.rawValue)_\(id)", [:], [slot: id], 0))
        acts.append(("off_\(slot.rawValue)_\(id)", [slot: id], [:], 0))
      }
      acts.append(("swap_head", [.head: "cap"], [.head: "beanie"], 0))
      acts.append(("set_on", [:], full, 0))
      acts.append(("set_b5", [:], full, 5))
      acts.append(("set_off", full, [:], 0))
      for (name, from, to, build) in acts {
        var act = KoaDressing(worn: from, at: 0)
        act.change(to: to, at: 0)
        let count = 16, end = act.end
        let strip = HStack(spacing: 2) {
          ForEach(0..<count, id: \.self) { i in
            let ms = end * Double(i) / Double(count - 1)
            VStack(spacing: 0) {
              KoaFigureView(dressing: act, worn: to, size: 150, still: ms, build: build).frame(width: 168, height: 200)
              Text(verbatim: "\(Int(ms))").font(.system(size: 13)).foregroundStyle(.black)
            }
            .background(Color(red: 0.93, green: 0.88, blue: 0.8))
          }
        }
        let r = ImageRenderer(content: strip.environment(\.colorScheme, .light))
        r.scale = 1
        try? r.uiImage?.pngData()?.write(to: dir.appending(path: "\(name).png"))
        await Task.yield()
      }
    }

    @MainActor private func dump() async {
      let dir = URL.documentsDirectory.appending(path: "wardrobe")
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      // Bảng soi bằng mắt (21/12): mọi món đang bán, mọi nét mặt, dáng, cảm xúc — mỗi bảng một ảnh có nhãn.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_WARDROBE_SHEETS"] == "1" {
        await sheets(dir)
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      // Mọi dáng tay × trần / từng bộ đồ (24/12): `ASCND_DEBUG_GESTURES=1`. Tay phủ áo hỏng là lỗi dễ sót nhất.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_GESTURES"] == "1" {
        let sets: [(String, KoaFlags.Worn, Int)] = [("trần b0", [:], 0), ("trần b5", [:], 5)]
          + MascotShop.liveCollections.map { ($0.id, KoaEmotion.worn($0.itemKeys), 2) }
        write(
          "gestures",
          sets.flatMap { name, worn, build in
            // cột đầu là bản vẽ gốc, để so ngôn ngữ thiết kế
            [Cell(label: "gốc \(name)", view: KoaFigureView(expression: .happy, worn: worn, size: 210, animated: false, build: build))] + KoaGesture.allCases.map { g in
              Cell(label: "\(g.rawValue) \(name)", view: KoaFigureView(gesture: g, worn: worn, size: 210, animated: false, build: build))
            }
          }, columns: KoaGesture.allCases.count + 1, scale: 2, to: dir)
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      // Đồ theo trang ở cỡ lớn, vóc nhỏ nhất và to nhất (24/12): `ASCND_DEBUG_SPOTS=1`. Soi cổ, tay áo, khuỷu.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_SPOTS"] == "1" {
        for build in [1, 5] {
          write("spots_b\(build)", KoaSpot.allCases.map { s in Cell(label: s.rawValue, view: KoaFigureView(expression: s.look.expression, pose: s.look.pose, gesture: s.look.gesture, gestureFace: false, worn: s.costume.pieces, size: 215, animated: false, paper: true, build: build)) }, columns: 6, scale: 2, to: dir)
        }
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      // Vai và cổ ở cả sáu cấp vóc dáng × mọi dáng tay (24/12): `ASCND_DEBUG_NECK=1`.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_NECK"] == "1" {
        let looks: [(String, KoaFlags.Worn)] = [("trần", [:]), ("ba lỗ", [.top: "tank"]), ("tee", [.top: "tee"])]
        for (name, worn) in looks {
          write(
            "neck_\(name.count)",
            (0...5).flatMap { b in
              [Cell(label: "\(name) c\(b)", view: KoaFigureView(expression: .happy, worn: worn, size: 215, animated: false, paper: true, build: b))]
                + KoaGesture.allCases.map { g in
                  Cell(label: "\(g.rawValue) c\(b)", view: KoaFigureView(expression: .happy, gesture: g, gestureFace: false, worn: worn, size: 215, animated: false, paper: true, build: b))
                }
            }, columns: KoaGesture.allCases.count + 1, scale: 1.5, to: dir)
        }
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      // Storyboard các cảnh diễn trong phòng (`KoaPlay`): `ASCND_DEBUG_PLAY=1`, từng cảnh một tấm.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_PLAY"] == "1" {
        let looks: [(String, KoaFlags.Worn, Int)] = [
          ("tran", [:], 0), ("bo", KoaEmotion.worn(["head_band", "top_tee", "bottom_jogger", "shoes_lifter", "hand_wrap"]), 2),
          ("hoodie", KoaEmotion.worn(["head_cap", "top_hoodie", "bottom_jogger"]), 5),
        ]
        for scene in KoaPlay.Scene.allCases {
          for (n, look) in looks.enumerated() {
            let step = Double(ProcessInfo.processInfo.environment["ASCND_DEBUG_PLAY_STEP"] ?? "") ?? 0.3
            write(
              "play_\(scene.rawValue)_\(look.0)",
              stride(from: 0.0, to: scene.length, by: step).map { t in
                Cell(label: String(format: "%.2f", t), view: KoaPlayCell(scene: scene, t: t, worn: look.1, build: look.2, guest: KoaPlay.Visitor.allCases[n]))
              }, columns: 10, scale: 1.2, to: dir)
          }
        }
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      // Từng khung của bốn bài tập trong phòng (24/12): `ASCND_DEBUG_LIFTS=1`.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_LIFTS"] == "1" {
        let looks: [(KoaFlags.Worn, Int)] = [([:], 0), (KoaEmotion.worn(["top_tank", "bottom_squat", "shoes_lifter", "hand_wrap"]), 3), (KoaEmotion.worn(["top_hoodie", "bottom_jogger"]), 5)]
        write(
          "lifts",
          KoaLift.Move.allCases.enumerated().flatMap { n, m in
            looks.flatMap { worn, build in
              [0.3, 1.2, 2.2, 3.78, 8.0, 9.3, 10.25, 14.9, 17.6].map { s in
                let f = KoaLift.frame(at: Double(n) * KoaLift.turn + s)
                return Cell(
                  label: "\(m.rawValue) \(s)",
                  view: KoaFigureView(
                    expression: f.expression, gesture: f.gesture, gestureFace: false, worn: worn, size: 130, build: build, walk: KoaWalk.Pose(),
                    bleeds: true, gestureAmount: f.amount, date: .now, lift: f))
              }
            }
          }, columns: 9, scale: 1.5, to: dir)
        write(
          "faces",
          KoaFlags.Expression.allCases.map { e in
            Cell(label: e.rawValue, view: KoaFigureView(expression: e, size: 200, animated: false, build: 2))
          }, columns: 8, scale: 1.5, to: dir)
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      // Từng khung của động tác mặc / tháo (23/12): `ASCND_DEBUG_DRESSING=1`.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_DRESSING"] == "1" {
        await dressing(dir)
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      // Huy chương và Koa của từng nơi (22/12): `ASCND_DEBUG_MEDALS=1`.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_MEDALS"] == "1" {
        for scheme in [ColorScheme.dark, .light] {
          let name = scheme == .dark ? "dark" : "light"
          sheet("medals_\(name)", Awards.catalogue.map { d in (d.key, AnyView(KoaMedal(award: d, earned: true).frame(width: 190, height: 190))) }, 8, scheme, dir)
          sheet("locked_\(name)", Awards.catalogue.map { d in (d.key, AnyView(KoaMedal(award: d, earned: false).frame(width: 190, height: 190))) }, 8, scheme, dir)
          sheet("small_\(name)", Awards.catalogue.map { d in (d.key, AnyView(KoaMedal(award: d, earned: true).frame(width: 52, height: 52))) }, 10, scheme, dir)
          sheet("pins_\(name)", [0, 60, 100, 200, 400, 700, 1200, 3000].map { n in ("\(n)", AnyView(KoaRankPin(tier: KoaGains.tier(n)).frame(width: 120, height: 120))) }, 8, scheme, dir)
          sheet("spots_\(name)", KoaSpot.allCases.map { s in (s.rawValue, AnyView(KoaSpotFigure(spot: s, size: 160, build: 1))) }, 9, scheme, dir)
        }
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      let builds = [0, 3, 5]
      let poses: [KoaFlags.Pose] = [.idle, .lifting]
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_WARDROBE_RANKS"] == "1" {
        for id in ["tee", "hoodie", "halfzip", "jersey"] {
          for build in 0...5 {
            let view = KoaFigureView(pose: .idle, worn: [.top: id], size: 440, animated: false, build: build)
              .frame(width: 480, height: 600).background(Color(white: 0.12))
            let r = ImageRenderer(content: view)
            r.scale = 1
            try? r.uiImage?.pngData()?.write(to: dir.appending(path: "rank_\(id)_b\(build).png"))
          }
        }
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      for slot in KoaFlags.Slot.allCases {
        for id in MascotShop.onSale.filter({ $0.slot == slot.rawValue }).compactMap(\.koaId) {
          for pose in poses {
            for build in builds {
              let view = KoaFigureView(pose: pose, worn: [slot: id], size: 220, animated: false, build: build)
                .frame(width: 240, height: 300)
                .background(Color(white: 0.12))
              let r = ImageRenderer(content: view)
              r.scale = 1
              if let png = r.uiImage?.pngData() {
                try? png.write(to: dir.appending(path: "\(slot.rawValue)_\(id)_\(pose.rawValue)_b\(build).png"))
              }
              done += 1
              await Task.yield()
            }
          }
        }
      }
      for pose in poses {
        for build in builds {
          let view = KoaFigureView(pose: pose, worn: [:], size: 220, animated: false, build: build)
            .frame(width: 240, height: 300).background(Color(white: 0.12))
          let r = ImageRenderer(content: view)
          r.scale = 1
          try? r.uiImage?.pngData()?.write(to: dir.appending(path: "_bare_\(pose.rawValue)_b\(build).png"))
        }
      }
      // Bộ phối cho mock (nền trong suốt, lớn).
      let outfits: [(String, KoaFlags.Worn, Int)] = [
        ("street", [.head: "cap", .top: "tee", .bottom: "short", .shoes: "sneaker"], 2),
        ("winter", [.head: "beanie", .top: "hoodie", .bottom: "jogger", .shoes: "runner", .back: "hydro"], 2),
        ("beast", [.head: "band", .top: "tank", .bottom: "squat", .shoes: "lifter", .hand: "wrap"], 5),
        ("plain", [:], 2),
      ]
      for (name, worn, build) in outfits {
        for pose in [KoaFlags.Pose.idle, .lifting] {
          let view = KoaFigureView(pose: pose, worn: worn, size: 440, animated: false, build: build)
            .frame(width: 480, height: 600)
          let r = ImageRenderer(content: view)
          r.scale = 1
          r.isOpaque = false
          try? r.uiImage?.pngData()?.write(to: dir.appending(path: "_outfit_\(name)_\(pose.rawValue).png"))
        }
      }
      try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
    }
  }

  /// Một ô storyboard: Koa của cảnh ở giây `t`, có mặt sàn và bóng.
  private struct KoaPlayCell: View {
    let scene: KoaPlay.Scene
    let t: Double
    let worn: KoaFlags.Worn
    let build: Int
    let guest: KoaPlay.Visitor

    var body: some View {
      let size = 112.0, unit = size / 240, foot = CGPoint(x: 115, y: 252)
      let f = KoaPlay.frame(scene, at: t, ball: KoaPlay.Ball(x: 200, y: 58, r: 42), guest: guest)
      let room = StudioScene.Options()
      ZStack(alignment: .topLeading) {
        Rectangle().fill(Color(red: 0.24, green: 0.21, blue: 0.38)).frame(height: 40).offset(y: 240)
        Ellipse().fill(.black.opacity(0.35 / (1 + f.air / 60))).frame(width: 90 / (1 + f.air / 160), height: 12)
          .position(x: foot.x + f.x * unit, y: foot.y)
        KoaPlayProps(frame: f, front: false, foot: foot, unit: unit, light: false, room: room)
        KoaFigureView(
          expression: f.expression, worn: worn, size: size, paper: false, build: build, walk: f.pose, bleeds: true,
          headLook: f.look, eyes: f.look, blink: 0, groundShadow: false, date: .now, limbs: f.limbs)
          .modifier(KoaPlayMotion(frame: f, unit: unit))
          .offset(x: foot.x - size / 2, y: foot.y - size * KoaMath.aspect + 3 * unit)
        KoaPlayProps(frame: f, front: true, foot: foot, unit: unit, light: false, room: room)
      }
      .frame(width: 230, height: 280, alignment: .topLeading)
      .clipped()
    }
  }
#endif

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
      let view: KoaFigureView
    }

    @MainActor private func write(_ name: String, _ cells: [Cell], columns: Int, to dir: URL) {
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
      renderer.scale = 1
      try? renderer.uiImage?.pngData()?.write(to: dir.appending(path: "sheet_\(name).png"))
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
              view: KoaFigureView(dress: slot == .hand, worn: worn, size: 210, animated: false, build: build)))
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
      write(
        "combos",
        ["short", "jogger"].flatMap { b in
          [
            fig("tee+\(b)", .content, .idle, [.top: "tee", .bottom: b]),
            fig("tank+\(b)", .content, .idle, [.top: "tank", .bottom: b, .shoes: "runner"], nil, 5),
            fig("\(b) ngồi", .meditate, .relaxing, [.top: "tee", .bottom: b, .shoes: "sneaker"]),
          ]
        }
          + ["cap", "band", "phones"].map { fig("\($0) ngồi", .sleepy, .relaxing, [.head: $0]) }
          + ["tee", "hoodie", "tank"].map { fig("\($0) tạ", .focus, .lifting, [.top: $0]) }
          + ["tee", "hoodie", "tank"].map { fig("\($0) nhảy", .grin, .idle, [.top: $0], .cheer) }
          + ["tee", "hoodie", "tank"].map { fig("\($0) ta-da", .grin, .idle, [.top: $0], .taDa, 5) }
          + [.focus, .content, .happy, .grin, .gymFocus, .puff].map { fig("tạ \($0)", $0, .lifting, [:]) }
          + [
            fig("bình · thở", .gymPant, .relaxing, [.hand: "bottle"]), fig("sleepy", .sleepy, .idle, [:]),
            fig("content", .content, .idle, [:]), fig("túi nước ngồi", .sleepy, .relaxing, [.back: "hydro"]),
          ], columns: 6, to: dir)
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

    @MainActor private func dump() async {
      let dir = URL.documentsDirectory.appending(path: "wardrobe")
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      // Bảng soi bằng mắt (21/12): mọi món đang bán, mọi nét mặt, dáng, cảm xúc — mỗi bảng một ảnh có nhãn.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_WARDROBE_SHEETS"] == "1" {
        await sheets(dir)
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      let builds = [0, 3, 5]
      let poses: [KoaFlags.Pose] = [.idle, .lifting]
      // Khoảnh khắc dùng đồ (21/12): món cầm tay chỉ hiện khi Koa dùng tới — soát từng cặp cảm xúc × món.
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_WARDROBE_MOMENTS"] == "1" {
        let moments: [(String, KoaEmotion.Emotion, KoaGesture?, String)] = [
          ("breather", .breather, nil, "bottle"), ("ready", .ready, nil, "bottle"), ("tired", .tired, nil, "bottle"),
        ]
        for (name, emo, gesture, item) in moments {
          for build in [0, 5] {
            let st = KoaEmotion.state(emo)
            let view = KoaFigureView(
              expression: gesture?.expression ?? st.expression, pose: st.pose, gesture: gesture, worn: [.hand: item],
              size: 220, animated: false, build: build
            )
            .frame(width: 240, height: 300).background(Color(white: 0.12))
            let r = ImageRenderer(content: view)
            r.scale = 1
            try? r.uiImage?.pngData()?.write(to: dir.appending(path: "moment_\(name)_\(item)_b\(build).png"))
          }
        }
        try? "ok".write(to: dir.appending(path: "DONE"), atomically: true, encoding: .utf8)
        return
      }
      if ProcessInfo.processInfo.environment["ASCND_DEBUG_WARDROBE_RANKS"] == "1" {
        for id in ["tee", "hoodie", "windbreak", "jersey"] {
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
        for id in KoaFlags.items[slot] ?? [] {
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
      // Tư thế thử đồ (dang tay) — áo / đồ cầm tay ở cả ba hạng (Kiệt 29/10: tay áo trái).
      for slot in [KoaFlags.Slot.top, .hand, .back] {
        for id in KoaFlags.items[slot] ?? [] {
          for build in builds {
            let view = KoaFigureView(dress: true, worn: [slot: id], size: 220, animated: false, build: build)
              .frame(width: 240, height: 300).background(Color(white: 0.12))
            let r = ImageRenderer(content: view)
            r.scale = 1
            try? r.uiImage?.pngData()?.write(to: dir.appending(path: "\(slot.rawValue)_\(id)_dress_b\(build).png"))
            await Task.yield()
          }
        }
      }
      // Bộ phối cho mock (nền trong suốt, lớn).
      let outfits: [(String, KoaFlags.Worn, Int)] = [
        ("street", [.head: "cap", .top: "tee", .bottom: "short", .shoes: "sneaker"], 2),
        ("winter", [.head: "beanie", .top: "hoodie", .bottom: "jogger", .shoes: "runner", .back: "backpack"], 2),
        ("beast", [.face: "shades", .top: "tank", .bottom: "legging", .shoes: "boot", .hand: "bottle"], 5),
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
#endif

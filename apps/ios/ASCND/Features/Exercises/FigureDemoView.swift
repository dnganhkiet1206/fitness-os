#if DEBUG
  import ASCNDDesignSystem
  import RealityKit
  import SwiftUI

  /// Opens the 3D technique screen of an exercise: the new figure when the exercise has been rebuilt on it,
  /// otherwise the earlier viewer.
  ///
  /// Bài nào đã dựng lại trên nhân vật mới thì mở màn mới, chưa thì vẫn mở trình xem cũ.
  struct ExerciseDemoScreen: View {
    let name: String
    var onFullGuide: (() -> Void)?

    var body: some View {
      if let id = ExerciseDemo3D.demo(for: name)?.id, FigurePack.exists(id) {
        FigureDemoView(id: id, name: name, onFullGuide: onFullGuide)
      } else {
        ExerciseDemo3DView(name: name, onFullGuide: onFullGuide)
      }
    }
  }

  /// 3D technique screen (approved by Kiệt on 27/12/2026): a plain still room, a figure that turns under the
  /// finger, a rep you can scrub, and guidance that says one thing per step and draws it on the body.
  ///
  /// Màn kỹ thuật 3D: phòng trơn đứng yên, kéo để xoay người, kéo thanh để tua, mỗi bước chỉ nói một điều và
  /// vẽ điều đó ngay trên người. Lời hướng dẫn chưa có người có chuyên môn duyệt nên chỉ ở bản Debug.
  struct FigureDemoView: View {
    let id: String
    let name: String
    var onFullGuide: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var player = FigurePlayer()
    @State private var pack: FigurePack?
    @State private var stage: FigureStage?
    @State private var failed = false
    @State private var step = 0
    @State private var facing: FigureGuide.View? = .angle
    @State private var running = true
    @State private var slow = true
    @State private var showSecondary = false
    @State private var dragged: CGSize = .zero
    @State private var pinched: CGFloat = 1
    @State private var ticks: EventSubscription?

    /// Màu nhấn của mọi màn tập luyện. Cam chỉ dành cho cơ đang làm việc.
    private static let accent = WorkoutsHomeView.accent

    /// Màu cơ phụ trên nhân vật (`FigureSkin.metal`, `second`).
    private static let secondaryTint = Color(red: 0.93, green: 0.70, blue: 0.36)

    private var current: FigureGuide.Step? { pack.flatMap { $0.guide.steps.indices.contains(step) ? $0.guide.steps[step] : nil } }

    var body: some View {
      if failed {
        ExerciseDemo3DView(name: name, onFullGuide: onFullGuide)
      } else {
        ZStack(alignment: .bottom) {
          room
          if pack != nil, stage != nil { guideLines }
          sheet
        }
        .overlay(alignment: .top) { header }
        .background { backdrop }
        .coordinateSpace(.named("figure"))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .loadTask { await load() }
        // Một phòng tối cho cả hai chế độ (Kiệt 28/12): nền sáng làm người than chì tương phản quá mạnh.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
      }
    }

    /// `LocalizedStringKey("a.\(b)")` là khoá có tham số: ghép chuỗi trước.
    private static func key(_ stem: String, _ leaf: String) -> LocalizedStringKey { LocalizedStringKey(stem + leaf) }

    // MARK: phòng

    private var backdrop: some View {
      let c = [Color(white: 0.44), Color(white: 0.305), Color(white: 0.215)]
      return LinearGradient(colors: c, startPoint: .topTrailing, endPoint: .bottomLeading).ignoresSafeArea()
    }

    @ViewBuilder private var room: some View {
      ZStack {
        if let stage {
          RealityView { content in
            content.camera = .virtual
            content.add(stage.root)
            stage.update(player)
            ticks = content.subscribe(to: SceneEvents.Update.self) { e in
              MainActor.assumeIsolated {
                guard let pack else { return }
                player.tick(e.deltaTime, duration: pack.duration)
                stage.update(player)
              }
            }
          }
          .id(ObjectIdentifier(stage))
          .transition(.opacity)
        } else {
          ProgressView().controlSize(.large)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
      .onGeometryChange(for: CGSize.self) { $0.size } action: { player.size = $0 }
      .ignoresSafeArea()
      .gesture(turn.simultaneously(with: zoom))
      .simultaneousGesture(TapGesture(count: 2).onEnded { if let current { face(current.view, height: current.height, focus: current.focus) } })
      .accessibilityElement()
      .accessibilityLabel(Text(verbatim: "\(name), \(String(localized: "eg.demo3d.alt"))"))
      .accessibilityAdjustableAction { d in
        let all = FigureGuide.View.allCases, i = facing.flatMap { all.firstIndex(of: $0) } ?? 0
        face(all[(i + (d == .increment ? 1 : all.count - 1)) % all.count])
      }
    }

    private var turn: some Gesture {
      DragGesture(minimumDistance: 4)
        .onChanged { v in
          player.goal.yaw += Float(v.translation.width - dragged.width) * 0.0095
          player.now.yaw = player.goal.yaw
          player.goal.pitch = min(max(player.goal.pitch + Float(v.translation.height - dragged.height) * 0.003, 0), 0.45)
          dragged = v.translation
          if facing != nil { facing = nil }
        }
        .onEnded { v in
          dragged = .zero
          facing = player.release(velocity: Float(v.predictedEndTranslation.width - v.translation.width) * 0.004)
        }
    }

    private var zoom: some Gesture {
      MagnifyGesture()
        .onChanged { v in
          player.zoom(by: Float(v.magnification / pinched), at: v.startLocation)
          pinched = v.magnification
        }
        .onEnded { _ in pinched = 1; player.endZoom() }
    }

    /// Đường hướng dẫn vẽ trên người, đi theo khớp; ẩn khi người dùng xoay sang góc khác.
    private var guideLines: some View {
      // reduce-motion: chỉ vẽ theo đồng hồ của động tác; bật Giảm chuyển động thì đồng hồ dừng sẵn, người dùng tự bấm chạy
      TimelineView(.animation(paused: current?.lines.isEmpty != false || facing != current?.view)) { _ in
        // Nét vẽ (Path), không dùng Canvas: Canvas phủ cả màn phải vẽ lại mọi điểm ảnh mỗi khung, trên iPhone 16 Pro Max
        // kéo giao diện từ 120 xuống 60–80 khung/giây (đo 29/12/2026).
        let marks = marks()
        let solid = Self.path(marks.filter { !$0.dotted }), dotted = Self.path(marks.filter(\.dotted))
        let dots = Path { p in
          for d in marks.flatMap(\.dots) { p.addEllipse(in: CGRect(x: d.x - 3, y: d.y - 3, width: 6, height: 6)) }
        }
        ZStack {
          dotted.stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 5]))
          solid.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
          dots.fill(.white)
        }
      }
      .ignoresSafeArea()
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }

    private struct Mark { let a: CGPoint; let b: CGPoint; let dotted: Bool; let dots: [CGPoint] }

    private static func path(_ marks: [Mark]) -> Path {
      Path { p in for m in marks { p.move(to: m.a); p.addLine(to: m.b) } }
    }

    private func marks() -> [Mark] {
      guard let pack, let current, facing == current.view else { return [] }
      func place(_ p: FigureGuide.Point, _ side: Float) -> CGPoint? {
        var q: SIMD3<Float> = .zero
        if let j = p.joint, let v = pack.joint(j, at: player.time) { q = v } else if let a = p.at, a.count == 3 { q = [a[0], a[1], a[2]] }
        for (k, v) in p.axis ?? [:] { q[k == "x" ? 0 : k == "y" ? 1 : 2] = v }
        q.x *= side
        return player.project(q)
      }
      return current.lines.flatMap { line in
        (line.mirror == true ? [Float(1), -1] : [1]).compactMap { side in
          guard let a = place(line.from, side), let b = place(line.to, side) else { return nil }
          return Mark(a: a, b: b, dotted: line.style == .dotted, dots: zip(line.dots ?? [], [a, b]).filter(\.0).map(\.1))
        }
      }
    }

    // MARK: thanh trên

    private var header: some View {
      HStack(spacing: DS.Spacing.sm) {
        round("xmark", label: "common.close") { dismiss() }
        // Cùng kiểu đầu trang với màn đang tập: tên và dòng phụ ở giữa, nút tròn hai bên.
        VStack(spacing: 1) {
          Text(verbatim: name)
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.85)
            .accessibilityAddTraits(.isHeader)
          if !muscles.isEmpty {
            muscleLine(muscles, role: "eg.demo3d.legend.primary", strong: true)
          }
          // Luôn chừa sẵn chỗ: bấm nút thì tên hiện ra, nhân vật không bị xê dịch.
          if !secondaryMuscles.isEmpty {
            muscleLine(secondaryMuscles, role: "eg.demo3d.legend.secondary", strong: false)
              .opacity(showSecondary ? 1 : 0)
              .accessibilityHidden(!showSecondary)
          }
        }
        .frame(maxWidth: .infinity)
        if let onFullGuide { round("book", label: "eg.demo3d.fullGuide", action: onFullGuide) }
        if pack?.guide.secondary.isEmpty == false {
          round("square.3.layers.3d", label: showSecondary ? "eg.demo3d.hideSecondary" : "eg.demo3d.showSecondary", tint: showSecondary ? DS.Color.metricOrange.swiftUI : nil) {
            showSecondary.toggle()
            player.secondaryGoal = showSecondary ? 1 : 0
          }
        }
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.top, DS.Spacing.xs)
      .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { player.headY = $0 }
    }

    /// "Vai trước · Vai giữa": cơ chính của bài.
    private var muscles: String {
      (ExerciseDemo3D.demo(for: name)?.legend ?? [])
        .filter { $0.roleKey == "eg.demo3d.legend.primary" }
        .map { String(localized: String.LocalizationValue($0.nameKey)) }
        .joined(separator: " · ")
    }

    /// Tên cơ phụ lấy từ đúng các vùng sáng lên khi bấm nút, không lấy từ chú giải của bài (chú giải có thể kể cơ không vẽ trên người).
    private var secondaryMuscles: String {
      guard let guide = pack?.guide else { return "" }
      return guide.secondary.compactMap { Self.muscleKey($0, pull: guide.primary.contains { $0 == "lats" || $0 == "delt_rear" }) }
        .map { String(localized: String.LocalizationValue("eg.demo3d.legend." + $0)) }
        .joined(separator: " · ")
    }

    /// Vùng trên nhân vật → khoá tên cơ. Vùng cầu vai trải xuống giữa lưng: bài kéo gọi là lưng giữa, bài đẩy và nâng gọi là cầu vai.
    private static func muscleKey(_ region: String, pull: Bool) -> String? {
      switch region {
      case "abs": "rectusAbdominis"
      case "adductors": "adductors"
      case "biceps": "bicepsBrachii"
      case "brachialis": "brachialis"
      case "calves": "calves"
      case "chest": "pectoralisMajor"
      case "chest_lower": "pectoralisMajorSternocostal"
      case "chest_upper": "pectoralisMajorClavicular"
      case "delt_front": "deltoidAnterior"
      case "delt_rear": "deltoidPosterior"
      case "delt_side": "deltoidLateral"
      case "forearms": "forearms"
      case "glutes": "gluteusMaximus"
      case "hams": "hamstrings"
      case "lats": "latissimusDorsi"
      case "lower_back": "erectorSpinae"
      case "quads": "quadriceps"
      case "rear_cuff": "rotatorCuffPosterior"
      case "traps": pull ? "trapezius" : "trapeziusUpper"
      case "triceps": "tricepsBrachii"
      default: nil
      }
    }

    /// Một dòng tên cơ. Khi đang hiện cơ phụ, cả hai dòng có chấm màu và chữ Chính / Phụ để biết màu nào là cơ nào.
    private func muscleLine(_ names: String, role: String, strong: Bool) -> some View {
      HStack(spacing: 5) {
        if showSecondary || !strong {
          Circle().fill(strong ? DS.Color.metricOrange.swiftUI : Self.secondaryTint).frame(width: 6, height: 6)
          Text(verbatim: String(localized: String.LocalizationValue(role)) + ": " + names)
        } else {
          Text(verbatim: names)
        }
      }
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .accessibilityElement(children: .combine)
    }

    private func round(_ symbol: String, label: LocalizedStringKey, tint: Color? = nil, action: @escaping () -> Void) -> some View {
      Button(action: action) {
        Image(systemName: symbol)
          .font(.body.weight(.semibold))
          .foregroundStyle(tint ?? DS.Color.foreground.swiftUI)
          .frame(width: 44, height: 44)
          .background(Circle().fill(DS.Color.foreground.swiftUI.opacity(0.09)))
          .contentShape(Circle())
      }
      .buttonStyle(DSPressStyle())
      .accessibilityLabel(Text(label))
    }

    // MARK: bảng dưới

    private var sheet: some View {
      VStack(spacing: 0) {
        HStack(spacing: 2) {
          ForEach(FigureGuide.View.allCases, id: \.self) { v in
            Button { face(v) } label: {
              Text(Self.key("eg.figure.view.", v.rawValue))
                .font(DS.TextStyle.footnote.weight(.semibold))
                .foregroundStyle(facing == v ? DS.Color.foreground.swiftUI : DS.Color.glassMuted.swiftUI)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(DS.Color.foreground.swiftUI.opacity(facing == v ? 0.12 : 0), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(facing == v ? .isSelected : [])
          }
        }
        .padding(.bottom, DS.Spacing.xs)
        VStack(spacing: 0) {
          rep
          Divider().overlay(DS.Color.border.swiftUI).padding(.vertical, 12)
          words
          steps.padding(.top, 10)
        }
        .phoneColumn()
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, DS.Spacing.sm)
        .frame(maxWidth: .infinity)
        .background {
          UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
            .fill(DS.Color.card.swiftUI)
            .ignoresSafeArea()
        }
      }
      .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { player.floorY = $0 - 30 }
    }

    /// Chạy / dừng, thanh tua chia theo pha, tốc độ, và câu nhịp thở.
    private var rep: some View {
      // reduce-motion: chỉ đọc vị trí đồng hồ; bật Giảm chuyển động thì đồng hồ dừng sẵn, người dùng tự bấm chạy
      TimelineView(.animation(paused: pack == nil)) { _ in
        let phases = pack?.motion.phases ?? []
        let at: (index: Int, progress: Double) = pack?.phase(at: player.time) ?? (0, 0)
        VStack(spacing: 0) {
          HStack(spacing: DS.Spacing.sm) {
            Button { play(!running) } label: {
              Image(systemName: running ? "pause.fill" : "play.fill")
                .font(.body.weight(.bold))
                .foregroundStyle(DS.Color.primaryForeground.swiftUI)
                .frame(width: 44, height: 44)
                .background(Circle().fill(DS.Color.primary.swiftUI))
                .contentShape(Circle())
            }
            .buttonStyle(DSPressStyle())
            .accessibilityLabel(Text(running ? "eg.figure.pause" : "eg.figure.play"))
            scrubber(phases, at)
            Button {
              slow.toggle()
              player.speed = slow ? 0.5 : 1
            } label: {
              Text(LocalizedStringKey(slow ? "eg.demo3d.tempo.slow" : "eg.demo3d.tempo.normal"))
                .font(DS.TextStyle.mono(.footnote).weight(.semibold))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("eg.demo3d.tempo.hint"))
          }
          if phases.indices.contains(at.index) {
            let kind = phases[at.index].kind
            HStack {
              Text(Self.key("eg.figure.phase.", kind.rawValue)).fontWeight(.semibold).foregroundStyle(DS.Color.foreground.swiftUI)
              Spacer()
              Text(LocalizedStringKey(Self.breath(kind))).foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
            .font(DS.TextStyle.footnote)
            .padding(.horizontal, 56)
            .accessibilityHidden(true)
          }
        }
      }
    }

    private static func breath(_ k: FigurePack.Phase.Kind) -> String {
      switch k {
      case .top, .ready: "eg.figure.brace"
      case .down, .close: "eg.demo3d.tempo.inhale"
      case .bottom: "eg.demo3d.tempo.holdBreath"
      case .up, .open, .pull, .push, .squeeze, .together: "eg.demo3d.tempo.exhale"
      }
    }

    private func scrubber(_ phases: [FigurePack.Phase], _ at: (index: Int, progress: Double)) -> some View {
      GeometryReader { geo in
        let total = max(phases.reduce(0) { $0 + $1.seconds }, 0.001), gap: CGFloat = 3
        let width = geo.size.width - gap * CGFloat(max(phases.count - 1, 0))
        let done = phases.prefix(at.index).reduce(0) { $0 + $1.seconds } + (phases.indices.contains(at.index) ? phases[at.index].seconds * at.progress : 0)
        ZStack(alignment: .leading) {
          HStack(spacing: gap) {
            ForEach(Array(phases.enumerated()), id: \.offset) { i, p in
              let w = width * p.seconds / total
              Capsule().fill(DS.Color.foreground.swiftUI.opacity(0.13))
                .overlay(alignment: .leading) {
                  Capsule().fill(Self.accent).frame(width: w * (i < at.index ? 1 : i == at.index ? at.progress : 0))
                }
                .frame(width: w, height: 5)
            }
          }
          Circle().fill(DS.Color.foreground.swiftUI)
            .frame(width: 18, height: 18)
            .offset(x: width * done / total + gap * CGFloat(at.index) - 9)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0).onChanged { v in
            if running { play(false) }
            player.time = min(max(v.location.x / max(geo.size.width, 1), 0), 0.9999) * total
          })
      }
      .frame(height: 44)
      .accessibilityElement()
      .accessibilityLabel(Text("eg.figure.scrub"))
      .accessibilityValue(phases.indices.contains(at.index) ? Text(Self.key("eg.figure.phase.", phases[at.index].kind.rawValue)) : Text(verbatim: ""))
      .accessibilityAdjustableAction { d in
        guard let pack else { return }
        play(false)
        let t = player.time + (d == .increment ? 0.2 : -0.2)
        player.time = t - floor(t / pack.duration) * pack.duration
      }
    }

    private var words: some View {
      let t = current.flatMap { $0.text[locale.language.languageCode?.identifier ?? "en"] ?? $0.text["en"] }
      // Giữ chỗ bằng câu dài nhất: bảng không nhảy cao thấp khi đổi bước.
      return ZStack(alignment: .topLeading) {
        ForEach(Array((pack?.guide.steps ?? []).enumerated()), id: \.offset) { _, s in
          let w = s.text[locale.language.languageCode?.identifier ?? "en"] ?? s.text["en"]
          copy(w).hidden().accessibilityHidden(true)
        }
        copy(t).id(step).transition(.opacity).accessibilityElement(children: .combine)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func copy(_ w: FigureGuide.Words?) -> some View {
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: w?.title ?? "").font(DS.TextStyle.title).foregroundStyle(DS.Color.foreground.swiftUI)
        Text(verbatim: w?.body ?? "").font(DS.TextStyle.body).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var steps: some View {
      let n = pack?.guide.steps.count ?? 1
      return HStack(spacing: 0) {
        Button { go(step - 1) } label: {
          Text("eg.figure.back").font(DS.TextStyle.body.weight(.semibold)).foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(minWidth: 52, minHeight: 48, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(step == 0 ? 0 : 1)
        .disabled(step == 0)
        Spacer(minLength: 0)
        HStack(spacing: 7) {
          ForEach(0..<n, id: \.self) { i in
            Capsule().fill(i == step ? Self.accent : DS.Color.mutedForeground.swiftUI.opacity(0.45)).frame(width: i == step ? 18 : 7, height: 7)
          }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "\(step + 1) / \(n)"))
        Spacer(minLength: 0)
        Button { go(step + 1 < n ? step + 1 : 0) } label: {
          Text(LocalizedStringKey(step == 0 ? "eg.figure.start" : step + 1 < n ? "eg.figure.next" : "eg.figure.again"))
            .font(DS.TextStyle.headline).foregroundStyle(DS.Color.primaryForeground.swiftUI).lineLimit(1)
            .padding(.horizontal, 22).frame(minWidth: 132, minHeight: 50)
            .background(Capsule().fill(Self.accent))
        }
        .buttonStyle(DSPressStyle())
        .accessibilityIdentifier("figure.next")
      }
    }

    // MARK: việc

    private func load() async {
      guard pack == nil else { return }
      let id = id
      guard let p = await Task.detached(priority: .userInitiated, operation: { FigurePack.load(id) }).value else { failed = true; return }
      pack = p
      player.still = reduceMotion
      player.center = [0, 0, p.guide.center ?? 0]
      player.rise = p.guide.rise ?? 0
      if let yaw = p.guide.yaw {
        player.angle = yaw * .pi / 180
        player.now = player.view(.angle)
        player.goal = player.now
      }
      if let h = p.guide.steps.first?.height { player.now.height = h; player.goal.height = h }
      if reduceMotion { play(false); player.time = p.guide.steps.compactMap(\.pause).first ?? 0 }
      await rebuild()
    }

    private func rebuild() async {
      guard let pack else { return }
      if let s = await FigureStage(pack: pack) { stage = s } else { failed = true }
    }

    private func play(_ on: Bool) { running = on; player.running = on }

    private func face(_ v: FigureGuide.View, height: Float? = nil, focus: Float? = nil) {
      facing = v
      player.panGoal = .zero
      player.focus = focus ?? player.focus
      player.focusGoal = focus == nil ? 0 : 1
      player.turn(to: v, height: height ?? pack?.guide.heights?[v.rawValue])
    }

    private func go(_ i: Int) {
      guard let pack, pack.guide.steps.indices.contains(i) else { return }
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { step = i }
      let s = pack.guide.steps[i]
      face(s.view, height: s.height, focus: s.focus)
      player.equipmentGoal = s.fade_equipment == true ? 0.13 : 1
      if reduceMotion { player.time = s.pause ?? player.time } else {
        player.restart(pause: s.pause)
        play(true)
      }
    }
  }
#endif

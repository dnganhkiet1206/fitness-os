import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Phòng linh vật (#527 Phase 7) — `app/mascot-room.tsx` @ fac9ac2, trên
/// `MascotRoomController`. Kinh tế do server quyết; màn chỉ đọc sổ.
///
/// Từ trên xuống: sân khấu của Koa (bảng trên tường là hạng Gains); thẻ Hôm nay —
/// năng lượng và nhiệm vụ gộp một (29/10, Kiệt), mỗi nhiệm vụ một đoạn vòng, CHỈ hiện
/// đã nhận hay chưa (tự nhận ở nơi khác); hạng; Tuần của Koa; tủ đồ / huy hiệu.
/// Chuỗi ngày, thưởng chuỗi và băng chuỗi bỏ khỏi phòng (29/10, Kiệt; V1: Gains là
/// thang duy nhất) — sổ chuỗi ở `MascotRoomController` giữ nguyên.
///
/// Chưa có (ghi ở #527, không giả vờ):
/// - phần studio của `MascotScene` (cây, côn trùng, cái liếc) và cảm xúc do
///   engine chọn — `MascotStage` vẽ Koa thật (K4) đứng `idle`, mặc đồ trong tủ;
/// - câu nói / tâm trạng của Koa (`useMascot`), dòng "Koa để ý" (mô hình cá
///   nhân trên máy) — không có nguồn native;
/// - tự nhận nhiệm vụ (`use-quest-autoclaim`, gắn toàn app ở RN);
/// - đổi linh vật. Hàng thử thách / huy hiệu dẫn tới `ChallengesView` /
///   `AwardsView` khi được truyền sổ; hàng "Cửa hàng" dẫn tới `ShopView` (sổ dựng
///   tại đây từ `AppServices`, đọc lại ví khi mua / nhận thưởng);
/// - nút "+300 xu" của bản dev (server từ chối khoá `dev:`) — không port.
struct MascotRoomView: View {
  let room: MascotRoomController
  /// Sổ huy chương cho hàng "Huy hiệu" (`nav.push('/awards')`) — B truyền khi nối.
  var awards: AwardsBook? = nil
  /// Tủ đồ dùng chung với Hôm nay (thay đồ ở đây, Koa ngoài kia đổi theo).
  var sharedShop: MascotShopBook? = nil
  /// Mở buổi tập hôm nay (cùng đường với nút ở Hôm nay); `nil` thì thẻ đồ hỏng không có nút tập.
  var onStartWorkout: (() -> Void)? = nil
  /// Đổi hôm nay thành ngày nghỉ, như lựa chọn ở Hôm nay. `false` = chưa lưu được.
  var onRestToday: (() async -> Bool)? = nil
  @Environment(ProfileBook.self) private var profile: ProfileBook?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.locale) private var locale
  @Environment(AppServices.self) private var services
  /// Lịch tuần + buổi đã ghi cho "Tuần của Koa" (GĐ2); `nil` ở preview.
  @Environment(WorkoutFlow.self) private var flow: WorkoutFlow?
  @State private var shop: MascotShopBook?
  @State private var notice: String?
  @AppStorage(KoaSound.offKey) private var soundOff = false
  @AppStorage(KoaTiltSensor.offKey) private var spatialOff = false
  /// Hàng nút trên gập lại còn một nút nhỏ (Kiệt 31/12: "thanh phía trên có thể thu gọn lại được"). Nhớ qua các lần mở.
  @AppStorage("koa.room.topFolded") private var topFolded = false
  @Environment(\.scenePhase) private var roomPhase
  /// Giờ hiện tại, đổi mỗi phút: tới giờ ngủ khi đang mở phòng thì Koa đi ngủ ngay.
  @State private var clock = Date.now
  /// Bảng nhiệm vụ đang mở.
  @State private var panel = false
  /// Thanh dưới đang hiện đủ; `false` là đã thu thành một nút nhỏ để thấy cả căn phòng.
  @State private var dockOpen = true
  /// Lần cuối thanh được mở; đổi là đếm lại từ đầu.
  @State private var dockShownAt = Date.now
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
  @State private var lens = KoaLens()
  /// Số trên bảng tường (29/10, Kiệt: người dùng chọn) — lưu trên máy.
  @AppStorage("koa.roomBoard") private var boardStat = RoomBoard.Stat.today.rawValue
  /// Người dùng tắt bảng bằng nút nguồn.
  @AppStorage("koa.roomBoard.off") private var boardOff = false
  /// Trang chi tiết mở từ bảng, và màn mở dạng tờ (ghi buổi tập, lịch sử).
  @State private var boardPage: RoomBoard.Stat?
  @State private var boardSheet: FixSheet?
  @Environment(\.weightUnit) private var unit
  /// Thanh DEV: ép mức bụi (hình và thẻ dọn) để soát phần 5, chỉ bản Debug. Nút "Dọn
  /// ngay" vẫn gọi `clean_koa_room` thật.
  @State private var devDust: Int?
  /// Đoạn diễn Koa sửa đồ đang chạy (`KoaRepairScene`).
  @State private var repair: RepairRun?
  /// Màn đen còn lại sau vòng tròn khép của cảnh dọn bụi, 1 → 0.
  @State private var curtain = 0.0
  struct RepairRun {
    /// Món đang sửa (cảnh A); `nil` = đoạn dọn bụi (cảnh B).
    let item: KoaBreakage.Item?
    let start: Date
    let shots: [KoaRepairScene.Shot]
    let cues: [KoaRepairScene.Cue]

    /// Cùng đoạn diễn, tính lại từ lúc này (đoạn chờ thẻ đóng mới chạy).
    func restarted() -> RepairRun { RepairRun(item: item, start: .now, shots: shots, cues: cues) }
  }
  /// Đoạn diễn chờ bảng nhiệm vụ đóng: cảnh sửa / dọn chiếm cả phòng nên bảng hạ xuống trước rồi mới diễn.
  @State private var queuedRepair: RepairRun?
  @State private var wardrobe: Wardrobe?
  /// Phòng thay đồ chờ bảng nhiệm vụ đóng rồi mới mở (chạm "Đang để dành" trong bảng).
  @State private var queuedWardrobe: Wardrobe?
  @State private var closet: KoaClosetStore?
  /// Đang tính khung của cảnh sửa / dọn ở nền: phòng vẫn vẽ món còn hỏng, bụi còn nguyên cho tới khi cảnh bắt đầu.
  @State private var preparing: Preparing?
  enum Preparing: Hashable { case repair(KoaBreakage.Item), dust(level: Int) }
  /// Bao nhiêu chiều cao màn mà bảng nhiệm vụ che khi vừa mở; phòng dời lên để Koa đứng đủ người trên phần còn lại.
  private static let panelShare = 0.56
  /// Khoá nội dung bảng đang cao cỡ nào (kéo hết màn thì phòng thôi cho chạm).
  @State private var panelDetent = PresentationDetent.fraction(MascotRoomView.panelShare)
  #if DEBUG
    /// Thanh DEV: ép một món hỏng (cảnh A) để soát hình, chỉ bản Debug; mở app với `KOA_BROKEN=neon` cũng được.
    @State private var devBroken = ProcessInfo.processInfo.environment["KOA_BROKEN"].flatMap(KoaBreakage.Item.init)
  #endif
  /// Thanh DEV: ép một cảm xúc để soát hình (`setDevEmotion`), chỉ bản Debug.
  @State private var devEmotion: KoaEmotion.Emotion? = Self.launchEmotion
  /// `-koaForceSleep`: ngủ ngay từ khung đầu, như mở phòng thật giữa giờ ngủ (không đợi `.task`).
  private static var launchEmotion: KoaEmotion.Emotion? {
    #if DEBUG
      ProcessInfo.processInfo.arguments.contains("-koaForceSleep") ? .sleep : nil
    #else
      nil
    #endif
  }
  #if DEBUG
    @AppStorage("koa.debug.map") private var debugMap = false
    /// Đo hiệu năng (`-koaBench`): Koa luôn đứng, để số đo không phụ thuộc giờ trong ngày.
    private var benchEmotion: KoaEmotion.Emotion? { [nil, .live].contains(KoaDirectorDriver.bench) ? nil : .idle }
  #else
    private var benchEmotion: KoaEmotion.Emotion? { nil }
  #endif

  var body: some View {
    content
      // mở từ trang Hôm nay: không mang theo kéo-làm-mới của trang ấy
      .noPullRefresh()
      // Phòng chiếm cả màn (01/11, Kiệt), thanh tab nhường chỗ.
      .navigationTitle(Text(verbatim: ""))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar(.hidden, for: .tabBar)
      .pushes($wardrobe) { wardrobePage($0) }
      .pushes($boardPage) { boardDetail($0) }
      .sheet(item: $boardSheet) { DeepLinkScreen(screen: $0.screen) }
      // quay lại từ phòng thay đồ: món để dành có thể vừa đổi
      .onChange(of: wardrobe == nil, initial: true) { _, back in if back { closet = KoaClosetStore(userId: room.userId) } }
      // Giờ và pin trắng trên phòng tối, đen trên phòng sáng, bất kể máy để chế độ nào (22/12).
      .toolbarColorScheme(room.phase == .ready ? (daytime ? .light : .dark) : nil, for: .navigationBar)
      // Nút của phòng tự vẽ: cùng chất liệu với thanh dưới, và không mất theo thanh hệ thống (Kiệt 23/12: có lúc trên
      // iPhone iOS 27 phòng mở ra không có nút quay lại).
      .toolbar(.hidden, for: .navigationBar)
      .background { RootSwipeGuard() }
      .safeAreaInset(edge: .top, spacing: 0) {
        KoaRoomTopBar {
          if topFolded {
            Button {
              withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { topFolded = false }
            } label: {
              Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(TodayPressStyle())
            .accessibilityLabel(Text("mr.top.unfold.a11y"))
            .accessibilityIdentifier("koa.room.topUnfold")
          } else {
          Button {
            soundOff.toggle()
          } label: {
            Image(systemName: soundOff ? "speaker.slash" : "speaker.wave.2")
              .font(.system(size: 16, weight: .semibold))
              .frame(width: 44, height: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(TodayPressStyle())
          .accessibilityLabel(Text(soundOff ? "mr.sound.on.a11y" : "mr.sound.off.a11y"))
          Button {
            spatialOff.toggle()
          } label: {
            Image(systemName: "move.3d")
              .font(.system(size: 16, weight: .semibold))
              .opacity(spatialOff ? 0.35 : 1)
              .overlay { if spatialOff { Capsule().frame(width: 24, height: 2).rotationEffect(.degrees(45)) } }
              .frame(width: 44, height: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(TodayPressStyle())
          .dsHaptic(.selection, trigger: spatialOff)
          .accessibilityLabel(Text("mr.spatial.a11y"))
          .accessibilityValue(Text(spatialOff ? "mr.spatial.off" : "mr.spatial.on"))
          .accessibilityIdentifier("koa.room.spatial")
          coinPill
          Button {
            withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { topFolded = true }
          } label: {
            Image(systemName: "chevron.right")
              .font(.system(size: 13, weight: .bold))
              .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.6))
              .frame(width: 36, height: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(TodayPressStyle())
          .accessibilityLabel(Text("mr.top.fold.a11y"))
          .accessibilityIdentifier("koa.room.topFold")
          }
        }
      }
      // load-task: rời phòng thì thôi các lượt đọc SAU (KOA-T48); lượt đang đọc bọc trong `finishing`.
      .task {
        if shop == nil { shop = sharedShop ?? services.makeMascotShop(userId: room.userId) }
        if room.gains != .zero { shop?.gains = room.gains }
        // Lượt đang đọc thì đọc nốt: phòng và Hôm nay chung một sổ, huỷ giữa chừng là ví xu thành "có thể chưa mới".
        await finishing { await room.load() }
        // KOA-T48: rời phòng giữa chừng thì dừng các lượt đọc sau (Hôm nay vẫn nhận tuần qua cùng cổng).
        guard !Task.isCancelled else { return }
        await services.koaWeek(userId: room.userId)?.claimIfComplete(koaWeekState)
        // tủ đồ cho đồ Koa đang mặc trên sân khấu (`equippedOutfits` của RN)
        guard !Task.isCancelled else { return }
        if let shop, case .loading = shop.phase { await finishing { await shop.load() } }
        guard !Task.isCancelled else { return }
        await settleRoom()
      }
      .task(id: dayDone) { if dayDone { KoaDoneMark.note(userId: room.userId, today: room.today) } }
      #if DEBUG
        // soát phòng ngủ: ép giờ ngủ mà không chờ tới đêm
        .task {
          if ProcessInfo.processInfo.arguments.contains("-koaForceSleep") { devEmotion = .sleep }
          // `-koaLateSleep`: giờ ngủ tới 1,2 giây sau khi mở phòng, như dữ liệu (giờ ngủ trong hồ sơ) về chậm
          if ProcessInfo.processInfo.arguments.contains("-koaLateSleep") {
            try? await Task.sleep(for: .seconds(1.2))
            devEmotion = .sleep
          }
          // `-koaEmotion coat`: ép một cảm xúc để chụp, như thanh thử DEBUG — giữ dáng và bộ đồ của cảm xúc
          // (vd. áo ấm KOA-T29); nét mặt vẫn do đạo diễn đổi khi Koa đứng yên / nói (Devin #1008), nên
          // không dùng cờ này để chụp đúng một nét mặt.
          let args = ProcessInfo.processInfo.arguments
          if let i = args.firstIndex(of: "-koaEmotion"), i + 1 < args.count, let e = KoaEmotion.Emotion(rawValue: args[i + 1]) {
            devEmotion = e
          }
        }
        // `-koaMoods happy,5,sleep,14,happy`: đổi cảm xúc theo giờ hẹn (giây), để quay cảnh đi ngủ / thức dậy
        .task {
          let args = ProcessInfo.processInfo.arguments
          guard let i = args.firstIndex(of: "-koaMoods"), i + 1 < args.count else { return }
          for part in args[i + 1].split(separator: ",") {
            if let wait = Double(part) { try? await Task.sleep(for: .seconds(wait)) } else { devEmotion = KoaEmotion.Emotion(rawValue: String(part)) }
            guard !Task.isCancelled else { return }
          }
        }
        // soát đoạn diễn sửa đồ: `KOA_REPAIR=board` — ép Koa thức, tự diễn sau 2 giây
        .task {
          if ProcessInfo.processInfo.environment["KOA_REPAIR"] == "dust" {   // `KOA_REPAIR=dust`: đoạn dọn bụi
            devEmotion = .happy
            devDust = 3
            try? await Task.sleep(for: .seconds(2.5))
            startDustScene(from: 3)
            return
          }
          guard let name = ProcessInfo.processInfo.environment["KOA_REPAIR"], let item = KoaBreakage.Item(rawValue: name) else { return }
          devEmotion = .happy
          devBroken = item
          try? await Task.sleep(for: .seconds(2.5))
          startRepair(item)
        }
        // soát cảnh kéo thẻ từng khung: tự bấm nút sau vài giây
        .task {
          let args = ProcessInfo.processInfo.arguments
          // `-koaShop decor_scene_cabin,@lamp`: mở thẳng phòng thay đồ, thử món ấy và xem chỗ ấy
          if let i = args.firstIndex(of: "-koaShop"), i + 1 < args.count {
            while shop == nil { try? await Task.sleep(for: .seconds(0.3)); guard !Task.isCancelled else { return } }
            wardrobe = Wardrobe(item: args[i + 1])
          }
          guard args.contains("-koaAutoPull") else { return }
          try? await Task.sleep(for: .seconds(9))
          panel = true
        }
      #endif
      .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { clock = $0 }
      // nhạc nền và tiếng nền của phòng (04/11): chỉ khi phòng đang mở, app ở tiền cảnh, loa bật
      .onAppear { KoaSound.startRoom(day: daytime) }
      .onDisappear { KoaSound.stopRoom() }
      .onChange(of: soundOff) { _, off in if off { KoaSound.stopRoom() } else { KoaSound.startRoom(day: daytime) } }
      .onChange(of: daytime) { _, day in KoaSound.startRoom(day: day) }
      .onChange(of: roomPhase) { _, phase in
        if phase == .active { KoaSound.startRoom(day: daytime) } else if phase == .background { KoaSound.stopRoom() }
      }
      // xu về ví (nhận nhiệm vụ, thưởng tuần): tiếng xu nhỏ
      .onChange(of: room.balance) { old, new in if new > old { KoaSound.play(.coin) } }
      // KOA-T57: Gains về SAU lúc mở phòng (mở phòng ngay sau đăng nhập) — cửa hàng theo ngay, hết khoá nhầm.
      .onChange(of: room.gains) { _, g in if g != .zero { shop?.gains = g } }
      // thay đồ trong phòng: cảnh ăn mừng / màn nghỉ / cảnh kỷ lục ở nơi khác mặc theo ngay
      .onChange(of: shop?.inventory) { _, rows in
        if let rows { services.koaEquipped = rows.filter(\.equipped).map(\.itemKey) }
      }
      .onChange(of: room.welcomeGranted) { _, amount in
        guard let amount else { return }
        say(amount == 1 ? String(localized: "mr.welcome.one") : String(localized: "mr.welcome.other \(amount)"))
        room.welcomeShown()
      }
  }

  @ViewBuilder private var content: some View {
    switch room.phase {
    case .loading:
      DSLoadingView()
    case .failed(let f):
      if f == .offline {
        DSOfflineView { Task { await room.load() } }
      } else {
        DSErrorView(message: String(localized: "async.loadFailed")) { Task { await room.load() } }
      }
    case .ready:
      GeometryReader { g in
        let height = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
        // màn rộng (iPad, Duo mở): tranh giữ tỉ lệ khung dọc ở giữa, tường và sàn vẽ tiếp hai bên (22/12)
        let frame = KoaRoomFrame(screen: CGSize(width: g.size.width, height: height))
        let k = frame.k
        // bục (y 436 của tranh) nằm ở 3/4 màn như mock
        let drop = max(0, height * 0.75 - 436 * k)
        let _ = (lens.drop = drop)
        TimelineView(.animation(paused: repair == nil || reduceMotion)) { tl in
        ZStack(alignment: .top) {
          StudioTallRoom(drop: drop, room: frame, lens: lens, broken: repair == nil ? brokenItem : nil,
                         neonRepair: repair.flatMap { $0.item == .neon ? ($0.start, $0.shots) : nil }, posters: roofPosters)
            .koaDustFilm(roomDust)
            // sàn vẽ dài hơn màn, để lúc phòng nhích lên không hở một dải màu ở đáy
            .padding(.bottom, repair == nil && height < 750 ? -Self.lift : 0)
            // Kiệt 31/12: "tất cả các background phía sau không được phép nổi bật hơn Koa". Nền bớt rực một chút, và
            // tối dần ra xa Koa như một vùng đèn chiếu vào bục; màu và bố cục giữ nguyên, Koa (vẽ ở `stage`) không đổi.
            .saturation(daytime ? 0.85 : 0.78)
            .overlay { if repair == nil { Self.spotlight(daytime: daytime, center: CGPoint(x: g.size.width / 2, y: 330 * k + drop), k: k) } }
          stage(frame)
            // mép dưới tan vào sàn; mép trên của phòng tập tự tan (`MascotStage.scene`), còn phòng ngủ vẽ thẳng lên nóc
            .mask {
              VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
              }
              .padding(.top, -KoaVista.rise * k)
            }
            .offset(y: drop)
          // đoạn diễn: trên sân khấu nhưng ngoài mặt nạ của nó, phủ cả màn (21/12)
          if let run = repair {
            KoaRepairLayer(
              item: run.item, start: run.start, shots: run.shots, cues: run.cues, worn: sceneWorn, build: room.gains.rank,
              daytime: daytime, drop: Double(drop), frame: frame, room: lens.options, done: finishRepair)
              .frame(width: g.size.width, height: height)
              // thay chỗ Koa của phòng trong đúng một khung, không hiện dần (Koa mờ đi rồi hiện lại)
              .transition(.identity)
          }
          // chạm vào đèn trần: đèn lắc rồi tắt dần (Kiệt 23/11). Chỉ khi đèn đang treo và có chuyển động.
          if !reduceMotion, !lens.bedroom, repair == nil, lens.options.lamp || lens.options.decor["lamp"] == nil {
            lampTap(k: k, drop: drop, left: frame.side)
          }
        }
        .modifier(KoaRepairCamera(
          camera: repair.flatMap { KoaRepairLayer.shot($0.shots, at: tl.date, start: $0.start)?.camera },
          size: CGSize(width: g.size.width, height: height), drop: drop, scene: frame.scene))
        .environment(\.koaCameraRolling, repair != nil)
        .overlay {
          // dọn bụi: góc 3/4 từ trên cao phủ cả màn lúc Koa trượt khăn trên bục
          if let run = repair, run.item == nil, let s = KoaRepairLayer.shot(run.shots, at: tl.date, start: run.start), s.dust.high != nil {
            KoaDustHighAngle(shots: run.shots, index: max(0, min(run.shots.count - 1, Int(tl.date.timeIntervalSince(run.start) * KoaRepairLayer.fps))),
                             worn: sceneWorn, build: room.gains.rank, room: lens.options, frame: frame)
          }
          // lỗ tròn đóng màn cuối cảnh dọn bụi: phủ cả màn, nằm ngoài mặt nạ mờ của sân khấu (04/12)
          if let run = repair, run.item == nil, let s = KoaRepairLayer.shot(run.shots, at: tl.date, start: run.start),
             let iris = KoaRepairLayer.iris(s) {
            let size = CGSize(width: g.size.width, height: height)
            KoaIrisShape(
              center: KoaRepairCamera.project(
                CGPoint(x: frame.side + iris.center.x * k, y: iris.center.y * k + drop), camera: s.camera, size: size, drop: drop,
                scene: frame.scene),
              radius: iris.radius * k * KoaRepairCamera.frame(s.camera, size: size, drop: drop, scene: frame.scene).z)
              .fill(KoaRepairLayer.col(0x111111), style: FillStyle(eoFill: true))
              .allowsHitTesting(false)
          }
          // màn đã khép: sáng dần lại vào phòng sạch, không bật thẳng từ đen sang phòng
          if curtain > 0 { KoaRepairLayer.col(0x111111).opacity(curtain).allowsHitTesting(false) }
        }
        }
        // mở bảng: cả phòng dời lên, Koa vẫn đứng đủ người trên bục ở phần màn còn thấy. Màn rộng thì bảng nằm giữa màn,
        // không che đáy nên phòng đứng yên.
        .background(alignment: .bottom) { Color(hex: RoomLook.live(lens.options).floor).frame(height: height * 0.5).offset(y: height * 0.35) }
        .offset(y: panel && g.size.width < 600 ? -height * 0.33 : lifted && height < 750 ? -Self.lift : 0)
        .animation(DSMotion.animation(DSMotion.modal, reduceMotion: reduceMotion), value: panel)
        .animation(DSMotion.animation(DSMotion.modal, reduceMotion: reduceMotion), value: lifted)
        // phòng sáng tối theo giờ trên máy, bảng nhiệm vụ vẫn theo giao diện của app
        .environment(\.colorScheme, daytime ? .light : .dark)
        .ignoresSafeArea()
      }
      .ignoresSafeArea()
      .overlay(alignment: .bottom) {
        // sáng tối theo giao diện của app như bảng nhiệm vụ, không theo giờ của phòng (Kiệt 23/12)
        if !panel, repair == nil { roomBar.transition(.opacity) }
      }
      .animation(DSMotion.animation(DSMotion.modal, reduceMotion: reduceMotion), value: dockOpen)
      // mỗi lần vào phòng, đóng bảng hay quay lại từ trang con: thanh hiện đủ một lúc rồi tự thu
      .onAppear { showDock() }
      .onChange(of: panel) { _, open in if !open { showDock() } }
      .task(id: dockShownAt) { await foldDockLater() }
      // chạm bất cứ đâu trong phòng thì đếm lại từ đầu
      .simultaneousGesture(DragGesture(minimumDistance: 0).onEnded { _ in if dockOpen { dockShownAt = .now } })
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: panel)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: repair == nil)
      .sheet(isPresented: $panel, onDismiss: panelClosed) {
        questSheet
          .presentationDetents([.fraction(Self.panelShare), .large], selection: $panelDetent)
          .presentationBackgroundInteraction(.enabled(upThrough: .fraction(Self.panelShare)))
          .presentationDragIndicator(.visible)
          .presentationBackground(DS.Color.background.swiftUI)
          .fullSheet()
      }
    }
  }

  private var daytime: Bool {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaHour"), i + 1 < args.count, let hour = Int(args[i + 1]),
        let at = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: clock)
      {
        return KoaDaylight.isDay(at: at)
      }
    #endif
    return KoaDaylight.isDay(at: clock)
  }

  private var roomMoment: KoaJourney.Moment? { KoaMomentsStore.next(services, userId: room.userId, today: room.today) }

  private var companionFacts: KoaCompanion.Facts {
    var f = KoaCompanion.Facts(gains: room.gains, today: room.today, mood: moodRead.reason)
    let plan = todayPlan
    let moment = roomMoment
    f.milestone = moment != nil
    f.milestoneIsRecord = moment?.kind == .record
    // "Mình nhớ bạn" chỉ khi vắng app thật (1.9), và buổi vừa chốt trên máy tính ngay (1.4)
    f.awayDays = services.koaAwayDays(userId: room.userId, today: room.today)
    f.trainedToday = f.trainedToday || KoaMood.planTrained(plan)
    f.planRests = KoaMood.planRests(plan)
    f.unwell = KoaMood.planUnwell(plan)
    f.dust = devDust ?? dust?.level ?? 0
    return f
  }

  private func panelClosed() {
    panelDetent = .fraction(Self.panelShare)
    if let queued = queuedWardrobe {
      queuedWardrobe = nil
      wardrobe = queued
    }
    if let queued = queuedRepair {
      queuedRepair = nil
      preparing = nil
      repair = queued.restarted()
    }
    if startsWorkout {
      startsWorkout = false
      onStartWorkout?()
    }
  }

  /// Có lời báo nằm trên thanh dưới (hỏng đồ, bụi, đủ xu). Máy thấp mà thanh dưới đang mở đủ thì lời báo đè lên chân Koa, nên
  /// phòng nhích lên một hàng; thanh thu lại thì phòng về chỗ. Lời báo thoáng qua (`notice`) không tính: phòng nhích lên rồi xuống trong vài giây sẽ rối mắt.
  private static let lift: CGFloat = 52

  private var lifted: Bool {
    repair == nil && dockOpen && (brokenNow != nil || (dust?.level ?? 0) > 0 || savingGoal?.reached == true)
  }

  private func showDock() {
    dockOpen = true
    dockShownAt = .now
  }

  /// Folds the bottom bar after 15 seconds without a touch so the whole room can be seen. It never folds on its own for people who
  /// move through the screen with VoiceOver or Switch Control.
  ///
  /// Kiệt 23/12: "thẻ này tự động thu gọn lại để có thể nhìn được tổng thể của căn phòng"; "tự động thu gọn sau 30 giây không chạm" (trước là 4 giây).
  /// Kiệt 31/12: rút còn 15 giây.
  private func foldDockLater() async {
    guard !voiceOver, !switchControl else { return }
    var wait = 15.0
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-koaDockOpen") { return }
      let asked = UserDefaults.standard.double(forKey: "koaDockFold")
      if asked > 0 { wait = asked }
    #endif
    try? await Task.sleep(for: .seconds(wait))
    guard !Task.isCancelled, !panel else { return }
    dockOpen = false
  }

  /// Thanh dưới phòng: lời Koa nhờ (nếu có), nhiệm vụ, bốn lối tắt.
  private var roomBar: some View {
    VStack(spacing: DS.Spacing.sm) {
      if let notice {
        Text(notice)
          .font(DS.TextStyle.footnote.weight(.semibold))
          .padding(.horizontal, DS.Spacing.md)
          .padding(.vertical, 12)
          .modifier(KoaRoomGlass(radius: 22))
          .transition(.opacity)
      } else if dockOpen {
        roomAlert(compact: false)
      }
      if dockOpen {
        KoaRoomDock(segments: questSegments, done: questsDone, total: room.activeQuests.count, next: nextQuest) {
          panel = true
        } shortcuts: {
          shortcuts
        }
        // giành trước nút bên trong, để vuốt xuống ngay trên dòng nhiệm vụ không mở bảng
        .highPriorityGesture(DragGesture(minimumDistance: 16).onEnded { if $0.translation.height > 24 { dockOpen = false } })
        .transition(.scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))
      } else {
        // Thanh đã gập: lời báo (đồ hư, bụi, đủ xu) thu thành một nút tròn cạnh viên nhiệm vụ, cùng một hàng ở đáy màn
        // thay vì một thẻ chữ nằm trên (Kiệt 31/12: "thẻ hiện đồ hư cho lùi xuống cho gọn gàng").
        HStack(spacing: DS.Spacing.sm) {
          if notice == nil { roomAlert(compact: true) }
          KoaRoomPill(segments: questSegments, done: questsDone, total: room.activeQuests.count, open: showDock)
            .highPriorityGesture(DragGesture(minimumDistance: 16).onEnded { if $0.translation.height < -24 { showDock() } })
        }
        .transition(.scale(scale: 0.8, anchor: .bottom).combined(with: .opacity))
      }
    }
    .frame(maxWidth: 480)
    .padding(.horizontal, 12)
    .padding(.bottom, DS.Spacing.sm)
  }

  /// A soft pool of light on Koa: the room darkens a little with distance from the stage, so nothing behind Koa
  /// (the lit window, the neon sign) draws the eye before Koa does.
  ///
  /// Vùng đèn chiếu: sáng ở Koa, tối dần ra mép. Ban ngày nhẹ hơn, để phòng sáng không thành xám.
  static func spotlight(daytime: Bool, center: CGPoint, k: CGFloat) -> some View {
    GeometryReader { g in
      RadialGradient(
        stops: [
          .init(color: .clear, location: 0),
          .init(color: .clear, location: 0.32),
          .init(color: .black.opacity(daytime ? 0.12 : 0.3), location: 0.75),
          .init(color: .black.opacity(daytime ? 0.18 : 0.42), location: 1),
        ],
        center: UnitPoint(x: center.x / max(1, g.size.width), y: center.y / max(1, g.size.height)),
        startRadius: 0, endRadius: 520 * k)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// Koa nhờ một việc (đồ hư, phòng bụi, đủ xu cho món đang để dành); không có thì trống.
  @ViewBuilder private func roomAlert(compact: Bool) -> some View {
    if let x = brokenNow {
      KoaRoomAlert(
        symbol: "wrench.and.screwdriver.fill",
        text: Bundle.main.localizedString(forKey: "mr.broken.\(x.item.rawValue)", value: nil, table: nil), compact: compact) { panel = true }
    } else if let d = dust, d.level > 0 {
      KoaRoomAlert(symbol: "sparkles", text: String(localized: "mr.dust.title \(d.idle)"), compact: compact) { panel = true }
    } else if let goal = savingGoal, goal.reached {
      KoaRoomAlert(symbol: "star.fill", text: String(localized: "wd.goal.ready.item \(goal.item.name(lang))"), compact: compact) {
        wardrobe = Wardrobe(item: goal.item.key)
      }
    }
  }

  /// Việc đầu tiên chưa xong hôm nay.
  private var nextQuest: (title: String, coins: Int)? {
    room.activeQuests.first { !room.questDone($0.key) }.map { ($0.name(lang, stepsGoal: room.stepsGoal), $0.coins) }
  }

  /// Phòng thay đồ, có thể mở thẳng một món.
  struct Wardrobe { var item: String? }

  @ViewBuilder private func wardrobePage(_ w: Wardrobe) -> some View {
    if let shop {
      ShopView(
        book: shop, lang: lang, daytime: daytime, start: w.item, onWalletChange: { Task { await room.load() } },
        onBought: { items in
          // Có đồ mặc thì khoe đồ mặc; chỉ mua đồ phòng thì nói về phòng.
          news = items.contains { $0.kind == .outfit }
            ? String(localized: "koa.new.outfit") : String(localized: "koa.new.room")
        })
    }
  }

  /// Món đang để dành xu; chỉ tính khi tủ đồ đã đọc xong (chưa đọc thì chưa biết món ấy có rồi hay chưa).
  private var savingGoal: KoaCloset.Goal? {
    guard let shop, case .ready = shop.phase else { return nil }
    return closet?.closet.progress(balance: room.balance, owned: shop.owned)
  }

  @ViewBuilder private var shortcuts: some View {
    if shop != nil {
      Button { wardrobe = Wardrobe() } label: {
        KoaRoomShortcut(symbol: "tshirt.fill", title: String(localized: "mr.dock.wardrobe"))
      }
      .buttonStyle(TodayPressStyle())
      .accessibilityIdentifier("room.link.shop")
    }
    if let awards {
      NavigationLink {
        AwardsView(book: awards, lang: lang)
      } label: {
        KoaRoomShortcut(symbol: "medal.fill", title: String(localized: "mr.awards"))
      }
      .buttonStyle(TodayPressStyle())
      .accessibilityIdentifier("room.link.awards")
    }
    NavigationLink {
      rankPage
    } label: {
      KoaRoomShortcut(symbol: "shield.lefthalf.filled", title: String(localized: "mr.sec.rank"))
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityIdentifier("room.link.rank")
    if let state = koaWeekState {
      NavigationLink {
        weekPage(state)
      } label: {
        KoaRoomShortcut(symbol: "calendar", title: String(localized: "mr.dock.week \(min(state.done, state.target)) \(state.target)"))
      }
      .buttonStyle(TodayPressStyle())
      .accessibilityIdentifier("room.link.week")
    }
  }

  private var rankPage: some View {
    RoomDetailPage(title: String(localized: "mr.sec.rank")) {
      rankCard
      if !gainsPending { KoaLineup(ranks: MascotRules.ranks, current: room.gains.rank, lang: lang) }
    }
  }

  private func weekPage(_ state: KoaWeek.State) -> some View {
    RoomDetailPage(title: String(localized: "dp.week")) {
      VStack(spacing: DS.Spacing.md) {
        KoaSpotScene(spot: .week(state))
          .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        weeklyCard
      }
    }
  }

  /// Bảng nhiệm vụ: Koa nhờ gì, hôm nay còn gì, chạm một việc là mở đúng chỗ làm việc ấy.
  private var questSheet: some View {
    NavigationStack {
      questList
        .navigationTitle(Text("mr.quests"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("common.close") { panel = false }.accessibilityIdentifier("koa.quests.close")
          }
        }
    }
    // Mở bảng là đọc lại ngay. Không còn kéo để tải lại: kéo xuống ở đây là để đóng bảng (Kiệt 23/12).
    .loadTask {
      await room.load()
      await shop?.load()
      await settleRoom()
    }
    // ghi xong rồi đóng: xét lại ngay để Koa sửa luôn, không đợi mở lại bảng (Kiệt 28/12)
    .sheet(item: $fixing, onDismiss: { Task { await settleRoom(); await room.load() } }) { DeepLinkScreen(screen: $0.screen) }
  }

  private var questList: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.lg) {
        questHeader
        #if DEBUG
          // Chỉ khi chạy test giả lập hay mở với `ASCND_DEV_BAR=1` (21/12): bản Debug cũng là bản
          // Kiệt dùng hằng ngày trên iPhone, chip "dust 0 / hỏng neon" không thuộc sản phẩm.
          if ProcessInfo.processInfo.arguments.contains("-koaDevBar") || ProcessInfo.processInfo.environment["ASCND_DEV_BAR"] == "1" { devBar }
        #endif
        brokenCard
        dustCard
        if let goal = savingGoal {
          KoaGoalCard(goal: goal, lang: lang) {
            queuedWardrobe = Wardrobe(item: goal.item.key)
            panel = false
          }
        }
        questsCard
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.top, DS.Spacing.sm)
      .padding(.bottom, DS.Spacing.lg)
    }
  }

  private var questHeader: some View {
    HStack(spacing: DS.Spacing.md) {
      Text(Self.headline(room.energyHeadline))
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      EnergyRing(segments: questSegments, lineWidth: 7, gap: 10)
        .frame(width: 64, height: 64)
        .overlay {
          Text(verbatim: "\(questsDone)/\(room.activeQuests.count)")
            .font(.system(size: 17, weight: .heavy).monospacedDigit())
            .foregroundStyle(DS.Color.foreground.swiftUI)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(String(localized: "mr.energy.a11y \(questsDone) \(room.activeQuests.count)")))
    }
  }

  @ViewBuilder private var coinPill: some View {
    // như ô số dư của `ShopView`: `Label` + `.titleAndIcon`, không gói thành
    // `accessibilityElement(children: .ignore)` — gói như thế thì thanh công cụ
    // iOS 26 chỉ còn vẽ biểu tượng; số xu phải hiện như ô `Coin` của RN.
    let pill = Label {
      Text(verbatim: room.balance.formatted(.number.locale(.app)))
    } icon: {
      Image(systemName: room.walletStale ? "exclamationmark.arrow.circlepath" : "circle.circle.fill")
        .foregroundStyle(room.walletStale ? DS.Color.mutedForeground.swiftUI : DS.Color.readinessYellowGraphic.swiftUI)
    }
    .labelStyle(.titleAndIcon)
    .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
    .accessibilityLabel(
      Text(room.balance == 1 ? String(localized: "mr.balance.one") : String(localized: "mr.balance.other \(room.balance)")))
    if room.walletStale {
      // Sổ xu lần này đọc hỏng: số đang hiện là số cũ — nói ra, chạm để tải lại (KOA-T17).
      Button { Task { await room.load() } } label: { pill }
        .accessibilityValue(Text("mr.balance.stale"))
        .accessibilityIdentifier("room.balance.stale")
    } else {
      pill
    }
  }

  #if DEBUG
    /// Thanh DEV của RN (`__DEV__`): ép một cảm xúc để soát hình, mở spec
    /// sheet. Chữ cố ý không dịch — công cụ cho dev, bản Release không có.
    private var devBar: some View {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: DS.Spacing.xs) {
          ForEach(0..<4, id: \.self) { n in
            devChip("dust \(n)", on: devDust == n) { devDust = devDust == n ? nil : n }
          }
          ForEach(KoaBreakage.Item.allCases, id: \.self) { i in
            devChip("hỏng \(i.rawValue)", on: devBroken == i) { devBroken = devBroken == i ? nil : i }
          }
          devChip("diễn bảng", on: repair?.item == .board) { devBroken = .board; startRepair(.board) }
          devChip("diễn sân khấu", on: repair?.item == .stage) { devBroken = .stage; startRepair(.stage) }
          devChip("diễn ván sàn", on: repair?.item == .floor) { devBroken = .floor; startRepair(.floor) }
          devChip("diễn neon", on: repair?.item == .neon) { devBroken = .neon; startRepair(.neon) }
          devChip("diễn dọn bụi", on: repair != nil && repair?.item == nil) { devDust = 3; startDustScene(from: 3) }
          devChip("map", on: debugMap) { debugMap.toggle() }
          devChip("auto", on: devEmotion == nil) { devEmotion = nil }
          ForEach(KoaEmotion.devEmotions, id: \.self) { e in
            devChip(e.rawValue, on: devEmotion == e) { devEmotion = e }
          }
          NavigationLink {
            KoaSheetView()
          } label: {
            Text(verbatim: "spec sheet →")
              .font(DS.TextStyle.rounded(.caption2, weight: .medium))
              .padding(.horizontal, DS.Spacing.sm)
              .padding(.vertical, DS.Spacing.xs)
              .background(DS.Color.secondary.swiftUI, in: Capsule())
          }
        }
      }
    }

    private func devChip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
      Button(action: action) {
        Text(verbatim: label)
          .font(DS.TextStyle.rounded(.caption2, weight: .medium))
          .foregroundStyle(on ? DS.Color.background.swiftUI : DS.Color.foreground.swiftUI)
          .padding(.horizontal, DS.Spacing.sm)
          .padding(.vertical, DS.Spacing.xs)
          .background(on ? DS.Color.foreground.swiftUI : DS.Color.secondary.swiftUI, in: Capsule())
      }
      .buttonStyle(.plain)
      // Chip dev là bật / tắt một cờ → `.toggle` theo §5, không phải `.selection`.
      .dsHaptic(.toggle, trigger: on)
    }
  #endif

  /// Đồ đang mặc và đang bày, theo bối cảnh đang dùng (`RoomScene.dressed`).
  private var shown: [String] {
    guard let shop else { return [] }
    return RoomScene.dressed(shop.inventory.filter(\.equipped).map(\.itemKey), owned: shop.owned, picks: closet?.closet.rooms ?? [:])
  }

  private func stage(_ frame: KoaRoomFrame) -> some View {
      MascotStage(
        level: room.level, build: room.gains.rank,
        energy: Double(room.energyCount) / Double(MascotRules.energySignals.count),
        emotion: devEmotion ?? benchEmotion ?? mood,
        equipped: shown,
        // Không còn "dáng của ngày" (21/12): dang tay, lơ lửng giữa cú nhảy hay tròn mắt giữ cả ngày. Ăn mừng là
        // việc của đạo diễn (`KoaDirector`, một lần cho mỗi chuyện thật), có câu nói đi kèm.
        board: board,
        onBoard: tapBoard,
        dust: roomDust, walks: true, news: news, onNews: { news = nil },
        // sự kiện thật cho ký ức của Koa; Gains chưa tải xong thì chưa có gì để nói
        // Người mới chưa có Gains vẫn được Koa trò chuyện (21/12; trước số 0 bị coi là "chưa tải" nên Koa im mãi)
        companion: services.koaGainsNow?.userId == room.userId ? companionFacts : nil,
        userId: room.userId, sleep: KoaMood.SleepWindow(profile: profile?.profile),
        talkLine: { beat in
          // mốc hành trình: cùng nguồn với Hôm nay, nói rồi thì nơi nào cũng không nhắc lại
          if beat.topic == .milestone, let m = roomMoment {
            KoaMomentsStore.markSeen(m.id, userId: room.userId)
            Telemetry.once(
              .koaMomentShown, key: KoaAnalytics.momentKey(m, place: .room), userId: room.userId,
              KoaAnalytics.momentProps(m, place: .room))
            return KoaMomentsStore.line(m, lang: AppPreferences.Lang(rawValue: AppLanguage.shared.code ?? "") ?? .vi)
          }
          // kỷ lục hôm nay và mốc kỷ lục là một chuyện: kể rồi thì Hôm nay cũng thôi nhắc (1.3)
          if beat.topic == .record, let m = roomMoment, m.kind == .record { KoaMomentsStore.markSeen(m.id, userId: room.userId) }
          let (hour, minute, _) = moodClock
          return KoaTalkLine.text(
            beat, signals: room.signals,
            part: KoaTalk.part(hour: hour, minute: minute, sleep: KoaMood.SleepWindow(profile: profile?.profile)),
            questDay: room.questDay, known: talkKnown)
        }, lens: lens,
        offStage: repair != nil, frozen: repair != nil, boardRepair: repair?.item == .board, shelf: shelfItems, broken: repair == nil ? brokenItem : nil,
        sceneSway: repair.flatMap { run in
          run.item == nil ? { KoaRepairLayer.shot(run.shots, at: $0, start: run.start)?.dust.leafTime ?? 0 } : nil
        },
        frame: frame)
        // Đổi số liệu trên bảng là chọn trong danh sách → `.selection` qua bảng §3.
        .dsHaptic(.selection, trigger: boardStat)
        .dsHaptic(.toggle, trigger: boardOff)
        // kệ cúp (#792): tính lại kỷ lục khi lịch sử tập đổi (buổi mới, buổi bị xoá)
        .loadTask(id: services.koaGainsHistory?.days.count) { await services.ensureKoaShelf() }
  }

  /// Tên buổi, kỷ lục, số buổi trong tuần cho lời của Koa: chỉ số thật đã đọc, thiếu thì để trống.
  private var talkKnown: KoaTalkLine.Known {
    var k = KoaTalkLine.Known()
    let day = room.today
    if let r = services.koaShelfRecords, r.userId == room.userId, let record = r.records[day] {
      k.record = KoaTalkLine.short(record, unit: unit)
    }
    k.stronger = GymStrength.grown(lifts).flatMap { l in l.changePct.map { (l.name, "\(Int($0.rounded()))%") } }
    k.weekSessions = services.widgetWeek(userId: room.userId)?.done ?? 0
    guard let today = flow?.today, today.userId == room.userId, today.today == day else { return k }
    if let plan = today.plan, let name = plan.template?.name {
      if plan.status == .done { k.doneToday = WorkoutHistoryView.shortName(name) }
      if plan.status == .todo { k.plannedToday = WorkoutHistoryView.shortName(name) }
    }
    k.tomorrow = (today.library?.plan(for: day.adding(days: 1), today: day).template?.name).map(WorkoutHistoryView.shortName)
    return k
  }

  /// Cúp và khung mốc của phòng (#792): hành trình của chính người này và số của kỷ lục đã tính lại.
  private var shelfItems: [ShelfItem] {
    guard let h = services.koaGainsHistory else { return [] }
    let records = services.koaShelfRecords.flatMap { $0.userId == room.userId ? $0.records : nil } ?? [:]
    return ShelfItem.items(
      moments: KoaJourney.moments(h.days, week: h.week, logged: h.logged, today: room.today), records: records, unit: unit, lang: lang,
      locale: locale)
  }

  // MARK: - Bụi (phần 5)

  @State private var cleaning = false
  /// Câu Koa sẽ nói khi người xem quay lại phòng sau lúc mua đồ (22/12, đề xuất 4.4). Nói một lần.
  @State private var news: String?
  /// Màn ghi mở từ thẻ đồ hỏng.
  @State private var fixing: FixSheet?
  /// Bấm "Bắt đầu buổi tập" ở thẻ đồ hỏng: bảng đóng xong mới chuyển sang màn tập.
  @State private var startsWorkout = false
  @State private var resting = false

  /// Món đang hỏng kèm việc Koa nhờ (thanh DEV ép thì nhờ uống nước).
  private var brokenNow: KoaBreakage.Broken? {
    #if DEBUG
      if let devBroken { return KoaBreakage.Broken(item: devBroken, day: LocalDate(SystemWallClock().nowMillis(), in: .current), habit: ProcessInfo.processInfo.environment["KOA_BROKEN_ASK"].flatMap(KoaBreakage.Habit.init) ?? .water) }
    #endif
    guard let b = services.koaBreakage, b.userId == room.userId, case .broken(let x) = b.outcome else { return nil }
    return x
  }

  /// Món đang hỏng trong phòng (ép từ thanh DEV, hoặc `KoaBreakage` của người dùng này).
  private var brokenItem: KoaBreakage.Item? {
    #if DEBUG
      if let devBroken { return devBroken }
    #endif
    if case .repair(let item) = preparing { return item }
    guard let b = services.koaBreakage, b.userId == room.userId, case .broken(let x) = b.outcome else { return nil }
    return x.item
  }

  /// Mức bụi phòng đang vẽ: lúc diễn dọn bụi thì tắt bụi thật, chỉ còn bụi của cảnh (khăn lau qua đâu sạch đấy).
  private var roomDust: Int {
    if let run = repair, run.item == nil { return 0 }
    if case .dust(let level) = preparing { return level }
    return devDust ?? dust?.level ?? 0
  }

  private var dust: KoaDust.State? {
    #if DEBUG
      if let n = devDust { return KoaDust.State(level: n, idle: n == 0 ? 0 : KoaDust.thresholds[n - 1]) }
    #endif
    guard let d = services.koaDust, d.userId == room.userId else { return nil }
    return d.state
  }

  /// Đồ hỏng trước, bụi sau: mỗi lúc chỉ diễn được một cảnh, và cảnh sửa đồ là việc người dùng vừa làm xong.
  private func settleRoom() async {
    await loadBreakage()
    guard !Task.isCancelled else { return }
    await loadDust()
  }

  /// Phòng bám bụi: vì sao, dọn miễn phí thế nào, hay dọn ngay bằng 30 xu.
  /// Xét đồ hỏng; vừa được sửa (người dùng đã làm việc Koa nhờ) thì Koa cảm ơn một lần.
  private func loadBreakage() async {
    await services.loadKoaBreakage(userId: room.userId, sleep: KoaMood.SleepWindow(profile: profile?.profile))
    guard let b = services.koaBreakage, b.userId == room.userId else { return }
    switch b.outcome {
    case .fixed(let x):
      services.koaBreakage = (room.userId, .fine)
      if !startRepair(x.item) { say(String(localized: "mr.broken.fixed")) }
    case .selfRepaired(let x, _):
      // Koa tự sửa vì chờ lâu (1.8): diễn cảnh sửa, không cảm ơn — người dùng chưa phải làm gì cả
      services.koaBreakage = (room.userId, .fine)
      startRepair(x.item)
    case .fine, .broken: break
    }
  }

  /// Bắt đầu đoạn diễn sửa món này (nếu đã có cảnh). Giảm chuyển động hay Koa đang ngủ: không diễn.
  @discardableResult
  private func startRepair(_ item: KoaBreakage.Item) -> Bool {
    guard canPlayScene else { return false }
    prepare(.repair(item)) {
      switch item {
      case .board: (KoaRepairScene.Board.shots(), KoaRepairScene.Board.cues)
      case .stage: (KoaRepairScene.Stage.shots(), KoaRepairScene.Stage.cues)
      case .floor: (KoaRepairScene.Floor.shots(), KoaRepairScene.Floor.cues)
      case .neon: (KoaRepairScene.Neon.shots(), KoaRepairScene.Neon.cues)
      }
    }
    return true
  }

  private var canPlayScene: Bool {
    !reduceMotion && !lens.bedroom && repair == nil && queuedRepair == nil && preparing == nil
  }

  /// Tính mọi khung của cảnh ở nền rồi mới bấm giờ (21/12): khoảng 0,1 giây trên simulator, trước đây chặn luồng giao diện
  /// ngay sau khi đã lấy giờ bắt đầu.
  private func prepare(
    _ what: Preparing, _ build: @escaping @Sendable () -> ([KoaRepairScene.Shot], [KoaRepairScene.Cue])
  ) {
    preparing = what
    Task {
      let (shots, cues) = await Task.detached(priority: .userInitiated, operation: build).value
      preparing = nil
      // trong lúc tính, Koa có thể đã đi ngủ hay người dùng vừa bật Giảm chuyển động
      guard canPlayScene else { return }
      let item: KoaBreakage.Item? = if case .repair(let x) = what { x } else { nil }
      play(RepairRun(item: item, start: .now, shots: shots, cues: cues))
      // còn chờ bảng xuống: đồ vẫn hỏng, bụi vẫn còn tới lúc cảnh mở, không sáng lên một thoáng rồi hỏng lại
      if queuedRepair != nil { preparing = what }
    }
  }

  /// Diễn ngay; bảng nhiệm vụ đang mở thì đóng bảng trước, bảng xuống hết mới diễn (`panelClosed`).
  private func play(_ run: RepairRun) {
    if panel {
      queuedRepair = run
      fixing = nil
      panel = false
    } else {
      repair = run
    }
  }

  /// Tải bụi; bụi vừa giảm so với lần trước Koa thấy (người dùng ghi chép, tập, hay trả xu dọn) thì Koa diễn dọn bụi.
  private func loadDust() async {
    let key = "koa.dust.seen.\(room.userId)"
    let before = UserDefaults.standard.object(forKey: key) as? Int
    await services.loadKoaDust(userId: room.userId)
    guard let now = services.koaDust.flatMap({ $0.userId == room.userId ? $0.state.level : nil }) else { return }
    UserDefaults.standard.set(now, forKey: key)
    if let before, now < before { startDustScene(from: before) }
  }

  /// Đoạn diễn dọn bụi (cảnh B). Giảm chuyển động hay Koa đang ngủ: không diễn.
  @discardableResult
  private func startDustScene(from level: Int) -> Bool {
    guard canPlayScene else { return false }
    prepare(.dust(level: level)) { (KoaRepairScene.Dust.shots(), KoaRepairScene.Dust.cues) }
    return true
  }

  private func finishRepair() {
    if let run = repair, run.item == nil {
      #if DEBUG
        devDust = nil
      #endif
      if !reduceMotion {
        curtain = 1
        Task {
          try? await Task.sleep(for: .milliseconds(60))
          withAnimation(.easeOut(duration: 0.6)) { curtain = 0 }
        }
      }
    }
    repair = nil
    #if DEBUG
      devBroken = nil
    #endif
  }

  /// Đồ hỏng (cảnh A, Kiệt duyệt 06/11): Koa không than, nhờ đúng việc người dùng đang thiếu.
  private struct FixSheet: Identifiable {
    let screen: DeepLink.Screen
    var id: DeepLink.Screen { screen }
  }

  private static func fixScreen(_ habit: KoaBreakage.Habit) -> DeepLink.Screen? {
    switch habit {
    case .water: .water
    case .meal: .logMeal(date: nil, meal: nil)
    case .sleep: .logSleep
    case .workout: nil
    }
  }

  @ViewBuilder private var brokenCard: some View {
    if let x = brokenNow {
      DSCard {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
          Label(Bundle.main.localizedString(forKey: "mr.broken.\(x.item.rawValue)", value: nil, table: nil), systemImage: "wrench.and.screwdriver")
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)
          if x.swapped != nil { Text("mr.broken.rested").font(DS.TextStyle.footnote.weight(.semibold)) }
          Text(Bundle.main.localizedString(forKey: "mr.broken.ask.\(x.habit.rawValue)", value: nil, table: nil))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
          // Làm ngay tại chỗ (22/12, đề xuất 5.5): trước đây thẻ nhờ ghi mà không có nút ghi.
          if let screen = Self.fixScreen(x.habit) {
            Button(Bundle.main.localizedString(forKey: "mr.broken.do.\(x.habit.rawValue)", value: nil, table: nil)) {
              fixing = FixSheet(screen: screen)
            }
            .buttonStyle(.dsPillSecondary)
            .accessibilityIdentifier("koa.room.broken.log")
          } else if case .planned = boardSession {
            workoutOrRest
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityIdentifier("koa.room.broken")
    }
  }

  /// Koa nhờ tập: tập luôn, hay nói thật là hôm nay nghỉ để Koa nhờ việc nhẹ hơn (Kiệt 24/12: quên đổi sang ngày nghỉ
  /// nên không biết phải làm gì).
  private var workoutOrRest: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: DS.Spacing.sm) { workoutOrRestButtons }
      VStack(alignment: .leading, spacing: DS.Spacing.sm) { workoutOrRestButtons }
    }
  }

  @ViewBuilder private var workoutOrRestButtons: some View {
    if onStartWorkout != nil {
      Button("mr.broken.do.workout") {
        startsWorkout = true
        panel = false
      }
      .buttonStyle(.dsPillSecondary)
      .fixedSize()
      .accessibilityIdentifier("koa.room.broken.workout")
    }
    if let onRestToday {
      Button {
        Task {
          resting = true
          defer { resting = false }
          if await onRestToday() { await loadBreakage() } else { say(String(localized: "dp.failed")) }
        }
      } label: {
        HStack(spacing: 6) {
          if resting { ProgressView().controlSize(.small) }
          Text("mr.broken.do.rest").fixedSize()
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .font(DS.TextStyle.footnote.weight(.semibold))
      .foregroundStyle(DS.Color.primary.swiftUI)
      .disabled(resting)
      .accessibilityIdentifier("koa.room.broken.rest")
    }
  }

  @ViewBuilder private var dustCard: some View {
    if let d = dust, d.level > 0 {
      DSCard {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
          Label(String(localized: "mr.dust.title \(d.idle)"), systemImage: "sparkles")
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Text("mr.dust.how")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
          Button {
            Task { await clean() }
          } label: {
            HStack(spacing: 6) {
              if cleaning { ProgressView().controlSize(.small) }
              Text(String(localized: "mr.dust.clean \(KoaDust.cleanCoins)"))
            }
          }
          .buttonStyle(.dsPillSecondary)
          .disabled(cleaning || room.balance < KoaDust.cleanCoins)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }

  private func clean() async {
    guard !cleaning else { return }
    cleaning = true
    defer { cleaning = false }
    let level = roomDust
    if let f = await services.cleanKoaRoom(userId: room.userId) {
      say(f == .insufficientCoins ? String(localized: "shop.notenough") : Self.message(f))
    } else {
      Telemetry.capture(.koaRoomCleaned)
      devDust = nil
      UserDefaults.standard.set(0, forKey: "koa.dust.seen.\(room.userId)")
      if !startDustScene(from: level) {
        KoaSound.play(.sweep)
        say(String(localized: "mr.dust.cleaned"))
      }
      await room.load()
    }
  }

  /// Bảng tường: trang đang chọn trong các trang đang có số liệu (`RoomPanel`, 23/12).
  private var board: StudioScene.Board {
    let l = String(locale.identifier.prefix(2)), pages = boardPages, stat = shownStat
    var b: StudioScene.Board =
      switch stat {
      case .today: RoomBoard.today(boardSession, lang: l)
      case .week: RoomBoard.week(koaWeekState, today: room.today, lang: l)
      case .rank: rankBoard(l)
      case .record: RoomBoard.recordPage(RoomBoard.latestRecord(flow?.insights?.performances ?? []), unit: unit, lang: l)
      case .strength: RoomBoard.strengthPage(lifts, unit: unit, lang: l) ?? RoomBoard.today(boardSession, lang: l)
      }
    b = RoomBoard.placed(b, stat, in: pages)
    b.off = boardOff
    return b
  }

  /// Các tấm trên biển quảng cáo của sân thượng; phòng khác không có biển.
  private var roofPosters: [RoofSign] {
    guard RoomScene.of(lens.options) == .rooftop else { return [] }
    let l = String(locale.identifier.prefix(2)), record = RoomBoard.latestRecord(flow?.insights?.performances ?? [])
    return RoofSign.posters(
      lang: l, date: Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.defaultDigits).locale(locale)).uppercased(with: locale),
      week: koaWeekState, record: record.map { RoomBoard.recordPage($0, unit: unit, lang: l) }, weather: StudioTallRoom.weather(lens.options))
  }

  /// Chưa có bài tạ chính nào thì không có trang "Sức mạnh".
  private var boardPages: [RoomBoard.Stat] {
    RoomBoard.Stat.allCases.filter { $0 != .strength || RoomBoard.strength(lifts, unit: unit) != nil }
  }

  private var shownStat: RoomBoard.Stat {
    let s = RoomBoard.Stat(rawValue: boardStat) ?? .today
    return boardPages.contains(s) ? s : .today
  }

  /// Gains chưa về thì chưa có hạng để nói: không hiện "Newbie" như số thật (cùng luật với thẻ hạng).
  private func rankBoard(_ l: String) -> StudioScene.Board {
    let tier = KoaGains.tier(room.gains.points)
    guard !gainsPending else {
      return RoomBoard.rank(points: 0, name: "…", caption: String(localized: "mr.board.loading"), lang: l)
    }
    return RoomBoard.rank(
      points: room.gains.points, name: KoaTierText.name(tier, lang: lang),
      caption: String(localized: "koa.gains.toRank \(tier.remaining) \(KoaTierText.nextName(tier, lang: lang))"), lang: l)
  }

  /// Buổi của hôm nay theo đúng lịch của màn Hôm nay.
  private var boardSession: RoomBoard.Session {
    guard let today = flow?.today, let library = today.library else { return .free }
    let plan = library.plan(for: today.today, today: today.today, trained: today.trained)
    if plan.status == .done || today.trained.contains(today.today) { return .done(plan.template?.name) }
    if let name = plan.template?.name { return .planned(name) }
    return plan.status == .rest ? .rest : .free
  }

  private func tapBoard(_ tap: MascotStage.BoardTap) {
    switch tap {
    case .power: boardOff.toggle()
    case .next:
      // bảng đang tắt thì bấm nút nào cũng là bật lại
      if boardOff { boardOff = false; return }
      let pages = boardPages
      boardStat = pages[((pages.firstIndex(of: shownStat) ?? 0) + 1) % pages.count].rawValue
    case .open:
      if boardOff { boardOff = false; return }
      switch shownStat {
      case .today:
        let trained = if case .done = boardSession { true } else { false }
        boardSheet = FixSheet(screen: trained ? .history : .logWorkout)
      case .week where koaWeekState == nil: boardSheet = FixSheet(screen: .logWorkout)
      case .record where flow?.insights == nil, .strength where flow?.insights == nil: boardSheet = FixSheet(screen: .history)
      case let page: boardPage = page
      }
    }
  }

  @ViewBuilder private func boardDetail(_ page: RoomBoard.Stat) -> some View {
    switch page {
    case .week: if let state = koaWeekState { weekPage(state) }
    case .record, .strength: if let insights = flow?.insights { GymStrengthView(insights: insights, today: room.today) }
    case .today, .rank: rankPage
    }
  }

  /// Sức mạnh từng bài (23/12), cùng số với trang Sức mạnh.
  private var lifts: [GymStrength.Lift] { GymStrength.lifts(flow?.insights?.performances ?? [], on: room.today) }

  /// Nét mặt của ngày (Koa đợt 1) — CÙNG bộ máy với Koa ở Hôm nay.
  private var mood: KoaEmotion.Emotion { moodRead.emotion }

  /// Đồ Koa đang mặc trên sân khấu: đồ trong tủ, chồng đồ của cảm xúc (áo ấm khi lạnh…) — đúng như
  /// `MascotFigureView`. Koa của cảnh kéo thẻ và các đoạn diễn mặc đúng bộ này, không thì chạy khỏi bục là mất đồ
  /// (04/12, Kiệt thấy).
  private var sceneWorn: KoaFlags.Worn {
    let emotion = devEmotion ?? benchEmotion ?? mood
    return KoaEmotion.worn(shop?.inventory.filter(\.equipped).map(\.itemKey) ?? [], emotion: emotion).merging(KoaEmotion.state(emotion).outfit) { _, new in new }
  }

  /// Giờ, phút, tháng cho nét mặt. DEBUG: `-koaMoodHour N` / `-koaMonth N` thử nét mặt theo giờ / mùa
  /// (vd. áo ấm sáng tháng 12–2, KOA-T29); `-koaHour` chỉ đổi trời ngày / đêm như cũ.
  private var moodClock: (Int, Int, Int?) {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      func arg(_ name: String) -> Int? {
        args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil }
      }
      if let h = arg("-koaMoodHour") { return (h, 0, arg("-koaMonth")) }
      if let m = arg("-koaMonth") {
        return (Calendar.current.component(.hour, from: clock), Calendar.current.component(.minute, from: clock), m)
      }
    #endif
    return (Calendar.current.component(.hour, from: clock), Calendar.current.component(.minute, from: clock), nil)
  }

  /// Kế hoạch của đúng người, đúng ngày đang xem.
  private var todayPlan: DailyPlan.Result? {
    services.dailyPlan.flatMap { $0.userId == room.userId && $0.date == room.today ? $0.result : nil }
  }

  /// Tín hiệu ngày gồm cả việc vừa ghi còn trong hàng đợi — như Hôm nay.
  private var roomPending: TodayDay.Pending? { services.todayPending(userId: room.userId, today: room.today) }

  private var dayDone: Bool {
    KoaToday.dayDone(
      room: room, signals: TodayDay.merging(room.signals, localWaterMl: nil, pending: roomPending), plan: todayPlan)
  }

  private var moodRead: KoaMood.Read {
    let (hour, minute, month) = moodClock
    let plan = todayPlan
    let day = KoaToday.read(
      room: room, localWaterMl: nil, pending: roomPending, profile: profile?.profile,
      riskHour: KoaToday.riskHour(services.habitHours, userId: room.userId), hour: hour, minute: minute, month: month, plan: plan)
    // KOA-T30: cùng pha theo lịch với Hôm nay (vừa tập xong → tự hào, tới giờ tập → khởi động).
    let phase = TodayDayBlock.schedulePhase(
      services: services, room: room, plannedToday: room.questDay == .training, profile: profile?.profile,
      hour: hour, minute: minute, plan: plan)
    return KoaMood.resolve(day, phase: phase, plan: plan)
  }

  /// Mỗi nhiệm vụ đang tính là một đoạn vòng, tô màu khi đã làm.
  private var questSegments: [(on: Bool, color: Color)] {
    room.activeQuests.map { (on: room.questDone($0.key), color: Self.signalColor($0.key)) }
  }

  // MARK: - Năng lượng

  private var questsDone: Int { room.activeQuests.filter { room.questDone($0.key) }.count }

  // MARK: - Cấp, hạng

  /// `levelCard` của RN: huy hiệu sao + số cấp tô màu hạng; tên hạng đậm màu
  /// hạng cạnh "Cấp N"; thanh 6 điểm màu hạng trên rãnh xám; còn bao nhiêu XP.
  /// Hạng (thiết kế lại 15/10): cấp + thanh XP + trục hạng trong MỘT thẻ (trước là
  /// hai thẻ "Cấp" và "Hành trình").
  private var rankCard: some View {
    DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        levelRow.redacted(reason: gainsPending ? .placeholder : [])
        Divider().opacity(0.6)
        journeySub
        RankJourneyView(ranks: MascotRules.ranks, currentKey: gainsRank.key, lang: lang)
      }
    }
  }

  /// KOA-T57 (24/11): Gains của tài khoản này chưa về (mạng chậm) → thẻ hạng hiện khung chờ, không
  /// hiện "Newbie · 0 Gains" như số thật.
  private var gainsPending: Bool { services.koaGainsNow?.userId != room.userId }

  /// Hạng theo Gains (GĐ2) — CÙNG hạng của vóc dáng Koa; cấp XP rời giao diện.
  private var gainsRank: MascotRules.Rank {
    MascotRules.ranks[min(room.gains.rank, MascotRules.ranks.count - 1)]
  }

  /// Hạng + Gains (GĐ2, mock `gd2-progress-koa-week.html`): tên hạng màu hạng, số
  /// Gains, thanh tới hạng kế, "còn N Gains tới …". Không còn "Cấp N" / XP.
  private var levelRow: some View {
    let rank = gainsRank
    let rankColor = Color.rank(rank)
    let pct = KoaGains.tier(room.gains.points).progress
    return HStack(spacing: DS.Spacing.md) {
      Image(systemName: "dumbbell.fill")
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(rankColor)
        .frame(width: 46, height: 46)
        .background(rankColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(rankColor.opacity(0.33), lineWidth: 1))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
          Text(verbatim: rank.name(lang))
            .font(DS.TextStyle.headline.weight(.heavy))
            .foregroundStyle(rankColor)
          Text(String(localized: "mr.gains.points \(room.gains.points)"))
            .font(DS.TextStyle.caption.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          Spacer(minLength: 0)
        }
        ThinBar(fraction: pct, tint: rankColor)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: rank.name(lang)))
        .accessibilityValue(Text(verbatim: "\(Int((pct * 100).rounded()))%"))
      }
    }
  }

  // MARK: - Băng chuỗi

  // MARK: - Hành trình hạng

  private var journeySub: some View {
    Text(journeySubtitle)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }

  private var journeySubtitle: AttributedString {
    // Mốc kế là bậc kế trong hạng (10/11); hạng cuối có bậc không giới hạn nên luôn có mốc kế.
    let ranks = MascotRules.ranks
    let tier = KoaGains.tier(room.gains.points)
    let next = ranks[min(tier.next.rank, ranks.count - 1)]
    let name = KoaTierText.nextName(tier, lang: lang)
    var a = AttributedString(String(localized: "koa.gains.toRank \(tier.remaining) \(name)"))
    if let r = a.range(of: name, options: .backwards) {
      a[r].foregroundColor = Color.rank(next)
      a[r].font = DS.TextStyle.footnote.weight(.bold)
    }
    return a
  }

  // MARK: - Nhiệm vụ

  /// Ba loại nhiệm vụ (#527 phần 4, Kiệt duyệt 29/10): Hôm nay (chỉ xu), Tập luyện
  /// (xu + Gains), Khám phá app (một lần, chỉ xu). Việc xong mờ đi và xuống cuối nhóm;
  /// việc khám phá xong thì biến mất. Không có nút: mọi nhiệm vụ tự nhận ở nơi khác.
  private var questsCard: some View {
    VStack(spacing: DS.Spacing.lg) {
      questGroup(String(localized: "mr.q.today"), tag: String(localized: "mr.q.coinsOnly"), rows: todayRows)
      questGroup(String(localized: "mr.q.training"), tag: String(localized: "mr.q.coinsGains"), rows: trainingRows)
      let explore = exploreRows
      if !explore.isEmpty {
        questGroup(String(localized: "mr.q.explore"), tag: String(localized: "mr.q.once"), rows: explore)
      }
    }
  }

  /// Một hàng nhiệm vụ: đã xong (tô vòng) / đã nhận (mờ, "Đã nhận").
  struct QuestRow: Identifiable {
    let id: String
    let title: String
    var hint: String?
    let coins: Int
    var gains: Int?
    let done: Bool
    let claimed: Bool
    var symbol = "sparkles"
    var tint = DS.Color.primary.swiftUI
    /// Màn làm việc này, mở ngay từ hàng.
    var screen: DeepLink.Screen?
  }

  /// Biểu tượng và chỗ làm của một nhiệm vụ trong ngày.
  static func questLook(_ q: MascotRules.Quest) -> (symbol: String, screen: DeepLink.Screen?) {
    switch q {
    case .meal: ("fork.knife", .logMeal(date: nil, meal: nil))
    case .workout: ("dumbbell.fill", .logWorkout)
    case .water: ("drop.fill", .water)
    case .sleep: ("moon.fill", .logSleep)
    case .steps: ("figure.walk", nil)
    case .recovery: ("heart.fill", nil)
    }
  }

  static func exploreLook(_ q: ExploreQuest) -> (symbol: String, screen: DeepLink.Screen?) {
    switch q {
    case .photo: ("person.crop.rectangle", .progressPhotos)
    case .voice: ("waveform", .logMeal(date: nil, meal: nil))
    case .mealcam: ("camera.fill", .photoMeal)
    case .barcode: ("barcode.viewfinder", .logMeal(date: nil, meal: nil))
    case .reminder: ("bell.fill", .reminders)
    case .review: ("doc.text.magnifyingglass", .weeklyReview)
    case .askkoa: ("bubble.left.fill", nil)
    }
  }

  private var todayRows: [QuestRow] {
    room.activeQuests.filter { $0.key != .workout }.map { q in
      QuestRow(
        id: q.key.rawValue, title: q.name(lang, stepsGoal: room.stepsGoal), coins: q.coins, done: room.questDone(q.key),
        claimed: room.isClaimed(MascotRules.questRefKey(room.today, q.key)), symbol: Self.questLook(q.key).symbol,
        tint: Self.signalColor(q.key), screen: Self.questLook(q.key).screen)
    }
  }

  private var trainingRows: [QuestRow] {
    var rows: [QuestRow] = []
    if let w = room.activeQuests.first(where: { $0.key == .workout }) {
      rows.append(
        QuestRow(
          id: "workout", title: w.name(lang, stepsGoal: room.stepsGoal), coins: w.coins, gains: KoaGains.plannedSession,
          done: room.questDone(.workout), claimed: room.isClaimed(MascotRules.questRefKey(room.today, .workout)),
          symbol: "dumbbell.fill", tint: Self.signalColor(.workout), screen: .logWorkout))
    }
    let overload = room.isClaimed(OverloadQuest.refKey(room.today))
    rows.append(
      QuestRow(
        id: "overload", title: String(localized: "mr.q.overload"), hint: String(localized: "mr.q.overload.hint"),
        coins: OverloadQuest.coins, gains: OverloadQuest.gains, done: overload, claimed: overload,
        symbol: "chart.line.uptrend.xyaxis", tint: Self.signalColor(.workout)))
    if let state = koaWeekState {
      let claim = services.koaWeek(userId: room.userId)?.claim ?? .notYet
      let claimed = if case .notYet = claim { false } else if case .failed = claim { false } else { true }
      rows.append(
        QuestRow(
          id: "week", title: String(localized: "mr.q.week"),
          hint: String(localized: "mr.q.week.progress \(min(state.done, state.target)) \(state.target)"),
          coins: KoaWeek.rewardCoins, gains: KoaGains.fullWeek, done: state.complete, claimed: claimed,
          symbol: "calendar", tint: DS.Color.readinessGreen.swiftUI))
    }
    return rows
  }

  /// Việc khám phá còn lại — xong (đã có trong sổ) thì không hiện nữa.
  private var exploreRows: [QuestRow] {
    ExploreQuest.allCases.filter { q in
      // việc cần AI chỉ mời khi AI ấy có trên máy chủ, như chính nút của nó
      let ready = switch q {
      case .review: services.isAIDeployed(.weeklyReview)
      case .mealcam: services.isAIDeployed(.scanFood)
      default: true
      }
      return q.isOffered && ready && !room.isClaimed(q.refKey)
    }.map { q in
      QuestRow(
        id: q.rawValue, title: Self.exploreTitle(q), hint: Self.exploreHint(q), coins: q.coins, done: false,
        claimed: false, symbol: Self.exploreLook(q).symbol, tint: DS.Color.metricPurple.swiftUI, screen: Self.exploreLook(q).screen)
    }
  }

  private func questGroup(_ title: String, tag: String, rows: [QuestRow]) -> some View {
    // xong / đã nhận xuống cuối, giữ thứ tự gốc trong mỗi phần
    let sorted = rows.enumerated().sorted { ($0.element.claimed ? 1 : 0, $0.offset) < ($1.element.claimed ? 1 : 0, $1.offset) }.map(\.element)
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: title).font(DS.TextStyle.headline).foregroundStyle(DS.Color.foreground.swiftUI)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: DS.Spacing.sm)
        Text(verbatim: tag).font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .padding(.horizontal, 4)
      VStack(spacing: 0) {
        ForEach(sorted) { r in
          KoaQuestRow(row: r, act: r.screen.map { screen in { fixing = FixSheet(screen: screen) } })
          if r.id != sorted.last?.id { RowDivider(66) }
        }
      }
      .dsCard(radius: 22)
    }
  }

  static func exploreTitle(_ q: ExploreQuest) -> String {
    switch q {
    case .photo: String(localized: "mr.x.photo")
    case .voice: String(localized: "mr.x.voice")
    case .mealcam: String(localized: "mr.x.mealcam")
    case .barcode: String(localized: "mr.x.barcode")
    case .reminder: String(localized: "mr.x.reminder")
    case .review: String(localized: "mr.x.review")
    case .askkoa: String(localized: "mr.x.askkoa")
    }
  }

  static func exploreHint(_ q: ExploreQuest) -> String {
    switch q {
    case .photo: String(localized: "mr.x.photo.hint")
    case .voice: String(localized: "mr.x.voice.hint")
    case .mealcam: String(localized: "mr.x.mealcam.hint")
    case .barcode: String(localized: "mr.x.barcode.hint")
    case .reminder: String(localized: "mr.x.reminder.hint")
    case .review: String(localized: "mr.x.review.hint")
    case .askkoa: String(localized: "mr.x.askkoa.hint")
    }
  }

  // MARK: - Thử thách tuần (biên nhận)

  /// "Tuần của Koa" (GĐ2) thay thẻ thử thách tuần chung.
  @ViewBuilder private var weeklyCard: some View {
    if let state = koaWeekState {
      KoaWeekCard(state: state, claim: services.koaWeek(userId: room.userId)?.claim ?? .notYet) {
        Task {
          if await services.koaWeek(userId: room.userId)?.claimIfComplete(koaWeekState) != nil { await room.load() }
        }
      }
    }
  }

  private var koaWeekState: KoaWeek.State? {
    guard let flow else { return nil }
    return KoaWeek.state(
      today: flow.today.today, library: flow.today.library, trained: flow.today.trained,
      paused: services.koaPausedDay(userId: flow.today.userId, today: flow.today.today), walkOnly: KoaWeek.walkOnly(services.koaGainsHistory?.days))
  }

  // MARK: - Việc

  /// Thay toast của RN: một dòng dưới sân khấu + VoiceOver, tự ẩn.
  private func say(_ text: String) {
    notice = text
    AccessibilityNotification.Announcement(text).post()
    Task {
      try? await Task.sleep(for: .seconds(3))
      if notice == text { notice = nil }
    }
  }

  private var lang: AppPreferences.Lang {
    AppPreferences.Lang(rawValue: String(locale.identifier.prefix(2))) ?? .en
  }

  static func headline(_ h: MascotRules.EnergyHeadline) -> String {
    switch h {
    case .empty: String(localized: "mr.energy.empty")
    case .low: String(localized: "mr.energy.low")
    case .mid: String(localized: "mr.energy.mid")
    case .full: String(localized: "mr.energy.full")
    }
  }

  /// Cùng token với RN (`SIGNAL_META`).
  static func signalColor(_ q: MascotRules.Quest) -> Color {
    switch q {
    case .meal: DS.Color.metricOrangeGraphic.swiftUI
    case .workout: DS.Color.metricRose.swiftUI
    case .water: DS.Color.metricCyan.swiftUI
    case .sleep: DS.Color.metricPurple.swiftUI
    case .steps: DS.Color.readinessGreen.swiftUI
    case .recovery: DS.Color.metricPurple.swiftUI
    }
  }

  /// Vùng chạm của đèn trần (chao / đèn đã mua quanh dây x 195, y −150…−30 của phòng khung dọc), cao ít nhất
  /// 44 điểm. Chạm bên trái đẩy đèn sang phải và ngược lại (góc dương = xoay chiều kim đồng hồ quanh điểm treo
  /// trên chao = chao lệch sang TRÁI, nên chạm trái đẩy góc âm).
  private func lampTap(k: CGFloat, drop: CGFloat, left: CGFloat) -> some View {
    let w: CGFloat = 110 * k
    let h: CGFloat = max(120 * k, 44)
    let x: CGFloat = left + 140 * k
    let y: CGFloat = drop - 150 * k + (120 * k - h) / 2
    return Color.clear
      .contentShape(Rectangle())
      .frame(width: w, height: h)
      .onTapGesture(coordinateSpace: .local) { p in
        let push: Double = p.x < w / 2 ? -1 : 1
        lens.lamp.push(at: Date.now.timeIntervalSinceReferenceDate, strength: 0.8, direction: push)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .offset(x: x, y: y)
      .accessibilityHidden(true)
  }

  static func message(_ f: MascotFailure) -> String {
    switch f {
    case .offline: String(localized: "auth.error.network")
    case .notSignedIn: String(localized: "mr.error.signedOut")
    case .insufficientCoins: String(localized: "mr.error.coins")
    case .freezeLimit: String(localized: "mr.error.freezeLimit")
    case .dailyCeiling: String(localized: "mr.error.ceiling")
    case .alreadyOwned: String(localized: "shop.error.owned")
    case .unknownReward, .unknownItem, .server: String(localized: "auth.error.generic")
    }
  }
}

/// Vòng năng lượng (`EnergyRing`): năm cung, cung nào xong thì sáng màu của nó.
struct EnergyRing: View {
  let segments: [(on: Bool, color: Color)]
  /// Nét và khe (độ) — phòng linh vật 10 / 6; vòng nhỏ trên Today 8 / 8 (RN `size 64, stroke 8`).
  var lineWidth: CGFloat = 10
  var gap = 6.0
  var track = ThinBar.track

  var body: some View {
    Canvas { ctx, size in
      let n = max(segments.count, 1)
      let rect = CGRect(origin: .zero, size: size).insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
      for (i, s) in segments.enumerated() {
        let start = -90.0 + Double(i) * 360 / Double(n) + gap / 2
        let end = -90.0 + Double(i + 1) * 360 / Double(n) - gap / 2
        var path = Path()
        path.addArc(
          center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2, startAngle: .degrees(start),
          endAngle: .degrees(end), clockwise: false)
        ctx.stroke(
          path, with: .color(s.on ? s.color : track),
          style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
      }
    }
  }
}

/// Sân khấu của linh vật (#527, S1) — `StageRenderer` của RN: căn phòng studio
/// (`StudioBackdrop`, VẼ LẠI theo bản RN, Kiệt đồng ý) phủ ngang cả màn, Koa
/// đứng ở chỗ đứng trên bục (`STAGE_MARK`) với đúng cỡ / độ dời của RN, mép
/// tan vào nền trang (`stageFadeV` / `stageFadeH`). Skin theo sân khấu đang
/// mặc, sàn + bục sáng theo năng lượng, bảng hạng Gains, trăng theo ngày. Gật đầu
/// khi vừa nhận thưởng (`acknowledge`: nghiêng 6° rồi lò xo về, phóng 1,03).
/// CHƯA có: cây / bụi sáng chuyển động (`PlantsCanvas`, `Motes` — ở đây đứng
/// yên), côn trùng, cái liếc, cảm xúc tự chọn của engine (`useMascotEmotion`).
struct MascotStage: View {
  let level: Int
  /// Hạng vóc dáng (Gains) của Koa trên sân khấu.
  var build = 0
  /// 0…1 — số tín hiệu đã xong / năm.
  let energy: Double
  var emotion: KoaEmotion.Emotion = .idle
  /// Khoá đang mặc, theo thứ tự hàng của `mascot_inventory`.
  var equipped: [String] = []
  /// Dáng biểu cảm mới theo tình huống (25/10).
  var gesture: KoaGesture?
  /// Bảng số trên tường (29/10); `nil` = bảng hạng.
  var board: StudioScene.Board?
  /// Chạm bảng; `nil` = bảng chỉ để xem.
  var onBoard: ((BoardTap) -> Void)?
  /// Màn hình mở trang chi tiết; hai nút dưới mép là nguồn và sang trang.
  enum BoardTap { case open, next, power }
  /// Mức bụi 0…3 (phần 5).
  var dust = 0
  /// Koa sống trong phòng (29/10): đạo diễn hành vi (`KoaDirector`) — chào người xem, ghé
  /// đồ vật, tự hào khi có buổi tập thật; chạm sàn thì đi tới đó. Chỉ phòng linh vật; cửa
  /// hàng giữ Koa đứng trên bục.
  var walks = false
  /// Câu về món vừa mua; sân khấu nói một lần rồi gọi `onNews`.
  var news: String?
  var onNews: () -> Void = {}
  /// Sự thật của ngày cho ký ức của Koa (`nil` = chưa có dữ liệu).
  var companion: KoaCompanion.Facts?
  /// Chủ của ký ức.
  var userId = ""
  /// Giờ ngủ của người này: Koa trầm dần trước giờ ngủ.
  var sleep = KoaMood.SleepWindow.standard
  /// Câu chữ của một nhịp trò chuyện.
  var talkLine: ((KoaTalk.Beat) -> String?)?
  /// Khung máy quay cho tiền cảnh.
  var lens: KoaLens?
  /// Koa đang chạy đi kéo bảng: sân khấu nhường chỗ cho Koa của cảnh diễn.
  var offStage = false
  /// Đoạn diễn sửa đồ đang chạy: phòng đứng yên (không lia theo chiều sâu) để đồ vật của cảnh trùng khít.
  var frozen = false
  /// Đoạn diễn sửa bảng số đang chạy: cảnh tự vẽ dây / phích, phòng thôi vẽ dây của bảng.
  var boardRepair = false
  /// Cúp trên kệ và khung mốc trên tường (#792): chạm thì Koa kể. Trống = phòng như cũ.
  var shelf: [ShelfItem] = []
  /// Món đang hỏng (`KoaBreakage`): bảng kỷ lục / sân khấu / sàn vẽ ở đây, trên lớp của chúng;
  /// bảng neon thuộc tranh khung dọc (`StudioTallRoom`).
  var broken: KoaBreakage.Item?
  /// Cảnh dọn bụi phủi lá: chậu cây của phòng rung theo (giây kể từ cú phủi, như `KoaDirector.Frame.plantSway`).
  var sceneSway: ((Date) -> Double)?
  /// Khung phòng trên màn rộng; `nil` (cửa hàng, thẻ nhỏ): tranh rộng bằng sân khấu.
  var frame: KoaRoomFrame?
  private var side: CGFloat { frame?.side ?? 0 }

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(KoaTiltSensor.offKey) private var spatialOff = false
  @Environment(\.scenePhase) private var scenePhase
  @State private var director = KoaDirectorDriver()
  @State private var lifts = KoaLiftClock()
  /// Câu Koa đang kể về một món trên kệ (#792): bóng thoại của chủ đề `.shelf` đọc ở đây.
  @State private var shelfLine: String?
  #if DEBUG
    private var benchMode: Bool { ![nil, .live].contains(KoaDirectorDriver.bench) }
  #else
    private var benchMode: Bool { false }
  #endif
  /// Lần cuối người xem ở phòng (giây epoch) — quyết định chào hay chỉ nhìn.
  @AppStorage("koa.room.seen") private var seenAt = 0.0
  /// Lượt ở phòng cho đo lường.
  @State private var visit = KoaRoomVisit()
  #if DEBUG
    /// Lớp debug: sân khấu, sàn, vùng chặn, chỗ ghé, đích, đường đi, hành vi (chỉ bản Debug).
    @AppStorage("koa.debug.map") private var debugMap = false
  #endif
  /// Sân khấu còn trong khung cuộn (như `KoaFigureView`): ngoài khung thì không đi dạo.
  @State private var onScreen = true
  /// Cảnh đi ngủ đang chạy (`KoaBedtime`): mốc bắt đầu, và Koa của cảnh cho tới lúc chạm giường.
  @State private var bedScene: Date?
  @State private var bedClock: KoaSceneClock?
  /// Cảnh Koa dậy đang chạy (`KoaWakeUp`).
  @State private var wakeScene: Date?
  @State private var wakeClock: KoaSceneClock?
  /// Phòng ngủ đang hiện. Tách khỏi `inBedroom`: dậy rồi phòng ngủ còn ở lại tới khi Koa xuống giường.
  @State private var bedShown = false
  @AppStorage(KoaBedroomView.lampKey) private var lampOff = false
  @State private var seenBed = false
  /// Mở phòng giữa giờ ngủ (21/12, video Kiệt): Koa nằm sẵn — phòng ngủ hiện ngay, không lia máy quay từ phòng
  /// gym, không cảnh "đi tới, nhảy lên giường" (cảnh ấy chỉ khi Koa tự đi ngủ lúc phòng đang mở).
  @State private var openedAsleep = false
  /// Lúc sân khấu vừa hiện. Cảm xúc ngủ đọc từ dữ liệu tải sau (giờ ngủ trong hồ sơ, lịch trong ngày): vào `sleep`
  /// trong `openGrace` giây đầu vẫn tính là mở phòng lúc Koa đã ngủ (21/12, Kiệt: thi thoảng vẫn thấy phòng gym ở
  /// khung chưa phóng rồi lia sang phòng ngủ).
  @State private var openedAt = Date.distantPast
  private static let openGrace = 3.0
  @Environment(\.colorScheme) private var scheme
  @Environment(\.locale) private var locale
  /// Ngôn ngữ của chữ vẽ trên tranh trong phòng.
  private var lang: String { String(locale.identifier.prefix(2)) }

  private var studio: StudioScene.Options {
    var o = StudioScene.Options()
    o.look = true
    o.stage = KoaPlatform.active(equipped: Set(equipped))
    o.energy = energy
    o.board = board ?? RoomBoard.rankOnly(build, lang: lang)
    o.decor = MascotShop.decorChoice(equipped: Set(equipped))
    #if DEBUG
      // `-koaStage sunset`: thử sân khấu mà không cần mua.
      if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-koaStage"), i + 1 < ProcessInfo.processInfo.arguments.count {
        o.stage = KoaPlatform(rawValue: ProcessInfo.processInfo.arguments[i + 1]) ?? .oak
      }
      // `-koaDecor window=mountain`: thử cửa sổ / đồ đã mua mà không cần mua trong tiệm.
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaDecor"), i + 1 < args.count {
        for pair in args[i + 1].split(separator: ",") {
          let kv = pair.split(separator: "=")
          if kv.count == 2 { o.decor[String(kv[0])] = String(kv[1]) }
        }
        if let scene = RoomScene.of(o) { o.stage = KoaPlatform.active(equipped: [scene.itemKey]) }
      }
    #endif
    o.boardButton = !boardRepair
    o.dust = dust
    o.shelf = ShelfItem.display(shelf)
    // theo ngày: `.now` đổi mỗi lần tính, làm bộ nhớ đệm của phòng trượt ở mọi khung
    o.moon = StudioScene.moonPhase(Calendar.current.startOfDay(for: .now))
    o.label = "Koa"
    // Phòng ban ngày ở giao diện sáng (15/10 — trước đây chỉ có cảnh đêm).
    o.light = scheme == .light
    // Bản tối giữ nguyên đèn treo như cũ; ban ngày tắt đèn (15/10, chủ dự án: "đèn
    // và koa bản cũ phải giữ y nguyên ở bản tối, bản buổi sáng mới là tắt đèn").
    // Cả hai bản có lớp chiều sâu.
    o.lamp = scheme == .dark
    o.depth = !walks
    o.lang = lang
    // phòng chính: tường, cửa sổ, đèn, sàn đã vẽ mới ở `StudioTallRoom`
    if walks {
      o.omit = StudioTall.omit(o)
      o.cast = false   // bóng trên bục đi theo Koa (`KoaCastShadow`)
    }
    return o
  }

  /// Phòng vẽ sẵn, luôn đủ mọi lớp.
  private var backdrop: StudioScene.Options { studio }

  private static var heroWidth: Double { KoaRoomMap.heroWidth }

  /// (a) Người xem tới phòng: đi vắng từ 5 phút thì Koa chào đầy đủ (nhìn trước, lại gần);
  /// mới rời đi thì chỉ nhìn — không chào đi chào lại mỗi lần mở.
  private func arrive() {
    guard walks, !benchMode else { return }
    let away = Date.now.timeIntervalSince1970 - seenAt
    seenAt = Date.now.timeIntervalSince1970
    // Giảm chuyển động (#799): không lại gần, máy quay không đẩy vào — nhưng Koa vẫn nói.
    if !reduceMotion {
      if away >= 300 { director.pushIn() }
      director.request(away >= 300 ? .greet : .notice)
    }
    director.openTalk(greeting: away >= 300, userId: userId, day: companion?.day ?? "")
  }

  /// Giảm chuyển động mà phòng đang hiện: lời nói chạy bằng `quietTick` thay cho đồng hồ dựng hình.
  private var quietTalk: Bool {
    walks && !benchMode && reduceMotion && onScreen && scenePhase == .active && !inBedroom && !bedShown
      && wakeScene == nil
  }

  private func openVisit() {
    guard walks, visit.open(at: Date.now.timeIntervalSince1970) else { return }
    Telemetry.capture(.koaRoomOpened)
  }

  private func closeVisit() {
    guard let props = visit.close(at: Date.now.timeIntervalSince1970) else { return }
    Telemetry.capture(.koaRoomLeft, props)
  }

  /// Chỉ đi được khi Koa đang đứng (ngồi thiền / cầm tạ thì ở yên).
  private var canWalk: Bool {
    walks && KoaEmotion.state(emotion).pose == .idle
  }

  /// Phòng nhiều lớp theo máy quay (01/11). Giảm chuyển động: cùng các lớp ấy nhưng máy đứng yên (21/12; trước vẽ
  /// phòng một lớp cỡ 1,0 trong khi tường cao phóng 1,09 — lệch tỷ lệ).
  private var layered: Bool {
    #if DEBUG
      // đo so sánh: `-koaFlat` chạy phòng một lớp
      if ProcessInfo.processInfo.arguments.contains("-koaFlat") { return false }
    #endif
    return walks
  }

  /// Phòng nhiều lớp vẽ trong đồng hồ của sân khấu (`livingHero`), đây chỉ giữ khung.
  @ViewBuilder private var roomBase: some View {
    if layered { Color.clear } else { StudioBackdrop(options: backdrop).koaDustFilm(dust) }
  }

  /// Giờ ngủ, có độ trễ khi ra (21/12, video Kiệt: cảnh sang phòng ngủ chạy hai lần, tiếng ngáp + im bặt giữa
  /// chừng): vào ngay khi cảm xúc thành `sleep`, ra chỉ khi hết `sleep` liền `bedtimeRelease` giây — một khung
  /// cảm xúc chập chờn không còn đánh thức Koa, lia máy quay về rồi lại đi ngủ.
  @State private var bedtimeHeld = false
  private static let bedtimeRelease = 3.0
  private var bedtime: Bool { emotion == .sleep || bedtimeHeld }

  /// Đang ngủ và đã tới chỗ: sang phòng ngủ gác mái, sân khấu nghỉ hẳn. Đã sang rồi thì ở lại tới khi hết giờ
  /// ngủ — `director.inBed` chớp tắt (Koa xê dịch một khung) không kéo phòng về.
  private var inBedroom: Bool { walks && bedtime && (director.inBed || bedShown) }

  /// Cảm xúc là dáng ngồi mà Koa chưa về tới bục: vẫn đứng và đi về, tới nơi mới ngồi.
  private var shownEmotion: KoaEmotion.Emotion {
    walks && !canWalk && !director.settled ? .idle : emotion
  }

  /// Lia sang / về phòng ngủ; không lia khi bật Giảm chuyển động hay mở phòng lúc Koa đã ngủ (`KoaLens.instant`).
  /// Tách khỏi `body`: viết thẳng trong chuỗi modifier thì trình biên dịch trên CI không kịp suy kiểu.
  private var bedroomPan: Animation? {
    if reduceMotion || lens?.instant == true { return nil }
    return .timingCurve(0.42, 0, 0.58, 1, duration: KoaBedtime.pan)
  }

  /// Đổi phòng cho sân khấu và phần phòng cao (`StudioTallRoom` đọc `lens`) trong cùng một lượt cập nhật. Để `lens`
  /// đổi sau qua `onChange` thì nửa trên lia trễ một khung hình, mảng tường và nóc nhà gãy ngang (24/12).
  private func showBedroom(_ shown: Bool) {
    lens?.bedroom = shown
    bedShown = shown
  }

  // `body` tách hai nửa (21/12/2026): một chuỗi modifier dài quá thì Xcode 26.3 trên CI báo "unable to
  // type-check this expression in reasonable time" (Xcode 26.6 thì qua) — cảnh ở `scene`, vòng đời ở `lifecycle`.
  var body: some View {
    lifecycle(scene)
  }

  @ViewBuilder private var scene: some View {
    // không có dòng "Cấp N" dưới sân khấu (RN cũng không) — thẻ cấp ngay dưới nói rồi
    let asleep = bedShown
    let koaAway = bedShown || wakeScene != nil || offStage
    ZStack {
      roomBase
        .overlay {
          GeometryReader { g in
            let width = g.size.width - 2 * side
            ZStack(alignment: .topLeading) {
              if walks {
                floorTaps(width)
                livingHero(width, away: koaAway)
              } else {
                hero(width)
              }
            }
            .frame(width: width, height: g.size.height, alignment: .topLeading)
            .offset(x: side)
          }
        }
        // mép trên tan vào tường cao của phòng tập, không lộ đường nối
        .mask {
          VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 70)
            Color.black
          }
        }
        // phòng phóng sẵn nên tràn hai bên: cắt đúng bề ngang, không thì lúc lia đồ ở mép phải (quả bóng) đè sang phòng ngủ
        .clipped()
        // lia ngang: Koa đi sang phải, phòng trôi sang trái
        .visualEffect { content, proxy in content.offset(x: asleep ? -proxy.size.width : 0) }
      if asleep {
        KoaBedroomView(equipped: equipped, build: build, scene: bedScene, wake: wakeScene, side: side, reach: frame?.reach ?? 0)
          .transition(.move(edge: .trailing))
      }
      if let bedScene, let bedClock {
        KoaBedtimeActor(start: bedScene, clock: bedClock, equipped: equipped, build: build, side: side)
          .transition(.identity)
      }
      if let wakeScene, let wakeClock {
        KoaBedtimeActor(start: wakeScene, clock: wakeClock, equipped: equipped, build: build, side: side)
          .transition(.identity)
      }
      // mảng tường ở tiền cảnh, trôi nhanh hơn phòng và che chỗ đổi phòng
      if walks, !reduceMotion {
        GeometryReader { g in
          let k = (g.size.width - 2 * side) / StudioScene.width
          KoaBedroomLayer(plan: Self.wallPlan(light: scheme == .light)).equatable()
            .frame(width: g.size.width - 2 * side, height: g.size.height)
            // đỗ sát mép màn (1 điểm): đỗ xa thì đầu cú lia hở một dải phòng kia trước khi tường tới che (21/12)
            .offset(x: asleep ? -KoaBedtime.wall * k - 1 : g.size.width + 1)
        }
        .allowsHitTesting(false)
      }
    }
    // cắt hai bên; phía trên chừa phần kính của phòng ngủ
    .clipShape(KoaStageClip())
    .animation(bedroomPan, value: asleep)
    .onChange(of: bedShown, initial: true) { _, shown in
      lens?.bedroom = shown
      KoaSound.setAsleep(shown, day: scheme == .light, settled: lens?.instant == true)
    }
    .onChange(of: studio, initial: true) { _, o in lens?.options = o }
    // đang diễn: Koa của phòng (đang ẩn) chờ ở giữa bục, đúng chỗ cảnh diễn trả Koa về
    .onChange(of: frozen) { _, on in if on { director.place(KoaRoomMap.stageMark) } }
    .onChange(of: inBedroom, initial: true) { old, now in
      if now {
        wakeScene = nil
        wakeClock = nil
        if openedAsleep {
          openedAsleep = false
          var t = Transaction()
          t.disablesAnimations = true
          // cả phần phòng cao ở trên (`StudioTallRoom` đọc `lens`) cũng không lia
          // máy ở giữa như lúc Koa tự sang phòng ngủ: dậy rồi, Koa của cảnh dậy khớp chỗ với phòng gym
          director.restCamera()
          withTransaction(t) {
            lens?.instant = true
            lens?.bedroom = true
            bedShown = true
          }
          return
        }
        showBedroom(true)
        // chỉ lúc Koa vừa tự đi tới; mở phòng giữa giờ ngủ thì Koa đã nằm sẵn
        guard old != now, !reduceMotion else { return }
        bedClock = KoaSceneClock(stageWidth: Self.heroWidth * levelScale)
        bedScene = .now
      } else if bedShown {
        bedScene = nil
        bedClock = nil
        lens?.instant = false
        guard !reduceMotion else {
          showBedroom(false)
          return
        }
        wakeClock = KoaSceneClock(waking: true, stageWidth: Self.heroWidth * levelScale)
        wakeScene = .now
        KoaSound.play(.yawn)
      }
    }
    // Giảm chuyển động (#799): đồng hồ dựng hình dừng, Koa vẫn nói theo lịch (mỗi giây xem tới lượt chưa).
    .task(id: quietTalk) {
      guard quietTalk else { return }
      while !Task.isCancelled {
        director.quietTick(.now)
        try? await Task.sleep(for: .seconds(1))
      }
    }
    .task(id: wakeScene) {
      guard wakeScene != nil else { return }
      // Koa xuống giường xong khung hình mới lia về, Koa đi cùng
      try? await Task.sleep(for: .seconds(KoaWakeUp.lead))
      guard !Task.isCancelled else { return }
      showBedroom(false)
      try? await Task.sleep(for: .seconds(KoaBedtime.pan))
      guard !Task.isCancelled else { return }
      wakeScene = nil
      wakeClock = nil
    }
    .task(id: bedScene) {
      guard bedScene != nil else { return }
      try? await Task.sleep(for: .seconds(KoaBedtime.land))
      guard !Task.isCancelled else { return }
      bedClock = nil
      KoaSound.play(.land)
    }
  }

  private var rankName: String {
    let lang = AppPreferences.Lang(rawValue: AppLanguage.shared.code ?? "") ?? .vi
    return MascotRules.ranks[min(max(0, build), MascotRules.ranks.count - 1)].name(lang)
  }

  /// Khung, trợ năng và vòng đời của sân khấu (nửa sau của `body`).
  private func lifecycle(_ content: some View) -> some View {
    return content
    .modifier(StageSize(units: StudioScene.sceneBottom + (walks ? KoaBedroom.tail : 0), frame: frame))
    .accessibilityElement(children: .ignore)
    // 22/12 (đề xuất 5.6): đọc hạng vóc dáng và lời Koa đang nói, thay cho cấp XP đã bỏ khỏi giao diện.
    .accessibilityLabel(Text(String(localized: "mr.stage.a11y.rank \(rankName)")))
    .accessibilityValue(Text(verbatim: director.speech.flatMap { $0.topic.toldByRoom ? shelfLine : talkLine?($0) } ?? ""))
    .accessibilityIdentifier("koa.stage.\(director.plane)")
    .accessibilityAction(named: Text("mr.walk.a11y")) {
      guard canWalk else { return }
      if reduceMotion { director.place(KoaRoomMap.user) } else { director.request(.greet) }
    }
    .accessibilityAction(named: Text(lampOff ? "mr.lamp.on.a11y" : "mr.lamp.off.a11y")) {
      if bedShown { lampOff.toggle() }
    }
    // đèn trần cho VoiceOver (Devin #1004): cùng điều kiện và cùng cú đẩy với vùng chạm `lampTap`
    .accessibilityAction(named: Text("mr.lamp.swing.a11y")) {
      guard !reduceMotion, !inBedroom, !bedShown, let lens, studio.lamp || studio.decor["lamp"] == nil else { return }
      lens.lamp.push(at: Date.now.timeIntervalSinceReferenceDate, strength: 0.8, direction: 1)
    }
    // cúp / khung mốc (#792): mỗi món một hành động, Koa kể và VoiceOver đọc câu ấy
    .accessibilityActions {
      ForEach(shelf) { item in
        Button(item.label) { tell(item, announce: true) }
      }
    }
    .onScrollVisibilityChange(threshold: 0.2) { onScreen = $0 }
    .task(id: onScreen && !inBedroom ? news : nil) {
      guard onScreen, !inBedroom, let news else { return }
      // đợi trang cửa hàng trượt đi hẳn rồi mới nói
      guard (try? await Task.sleep(for: .milliseconds(900))) != nil else { return }
      shelfLine = news
      director.tell(news, topic: .newItem)
      onNews()
    }
    // cuộn xuống đọc thẻ (sân khấu khuất quá nửa): Koa không đi lại, không kéo mắt khỏi nội dung
    .onScrollVisibilityChange(threshold: 0.6) { director.context.quiet = !$0 }
    .onChange(of: companion, initial: true) { _, facts in
      if walks, !benchMode { director.sync(facts, userId: userId) }
      // mở phòng giữa giờ ngủ: Koa đã nằm sẵn, không đi lại từ đầu
      if !seenBed { openAsleep() }
      seenBed = true
      settle()
    }
    // theo cảm xúc, không theo `canWalk`: từ dáng ngồi khác sang ngủ thì `canWalk` không đổi
    .onChange(of: emotion) {
      // dữ liệu về chậm hơn lúc mở phòng: vẫn là "mở ra đã ngủ", không phải Koa tự đi ngủ
      if Date.now.timeIntervalSince(openedAt) < Self.openGrace { openAsleep() }
      settle()
    }
    .onChange(of: bedtimeHeld) { settle() }
    .task(id: emotion == .sleep) {
      if emotion == .sleep {
        bedtimeHeld = true
        return
      }
      try? await Task.sleep(for: .seconds(Self.bedtimeRelease))
      if !Task.isCancelled { bedtimeHeld = false }
    }
    .onAppear {
      openedAt = .now
      openVisit()
      arrive()
    }
    .onDisappear {
      seenAt = Date.now.timeIntervalSince1970
      director.save()
      closeVisit()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        openVisit()
        arrive()
      } else {
        seenAt = Date.now.timeIntervalSince1970
        director.save()
        closeVisit()
      }
    }
    // vừa dọn phòng: Koa ngoái nhìn kệ
    .onChange(of: dust) { old, new in
      if new < old, !reduceMotion { director.request(.look("shelf")) }
    }
    .overlay {
      if let onBoard, !inBedroom {
        GeometryReader { g in boardButtons(g.size.width - 2 * side, act: onBoard).offset(x: side) }
      }
    }
  }

  /// Mở phòng lúc Koa đã ngủ: đặt Koa ở cửa phòng ngủ, `onChange(of: inBedroom)` hiện phòng ngủ ngay (không lia).
  private func openAsleep() {
    guard walks, emotion == .sleep, !bedShown, !openedAsleep else { return }
    openedAsleep = true
    director.place(KoaRoomMap.door)
  }

  /// Tới giờ ngồi: Koa tự đi về bục. Giảm chuyển động thì đứng ngay ở đó, không đi.
  private func settle() {
    guard walks else { return }
    director.context.settle = !canWalk
    director.context.bedtime = bedtime
    if !canWalk, reduceMotion, bedtime ? !director.inBed : !director.settled {
      director.place(bedtime ? KoaRoomMap.door : KoaRoomMap.stageMark)
    }
  }

  private static func wallPlan(light: Bool) -> [KoaPaint.Op] {
    KoaPaint.plan(KoaRender.Element("Svg", kids: KoaBedroom.wall(light: light)))
  }

  /// Vùng chạm của bảng: màn hình mở chi tiết, hai nút dưới mép là nguồn và sang trang (mỗi nút cao ≥ 44 điểm).
  private func boardButtons(_ width: CGFloat, act: @escaping (BoardTap) -> Void) -> some View {
    // phòng luôn phóng sẵn `overscan` quanh (giữa, anchorY): vùng chạm theo đúng chỗ hình đang hiện
    let zoom = KoaParallax.overscan, k = width / StudioScene.width * zoom, mid = StudioScene.width / 2
    let left = mid - mid / zoom, top = KoaParallax.anchorY - KoaParallax.anchorY / zoom
    let r = (x: RoomPanel.rect.x - left, y: RoomPanel.rect.y - top, w: RoomPanel.rect.w, h: RoomPanel.rect.h)
    let b = studio.board, off = b?.off == true
    let gap = RoomPanel.next.x - RoomPanel.power.x
    let spoken = [b?.word, b?.value, b?.detail?.aside, b?.detail?.caption].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    return ZStack(alignment: .topLeading) {
      boardTap(.open, x: r.x * k, y: r.y * k, width: r.w * k, height: r.h * k, act)
        .accessibilityLabel(off ? Text("mr.board.off") : Text(verbatim: spoken))
        .accessibilityHint(Text(off ? "mr.board.turnOn" : "mr.board.hint"))
        .accessibilityIdentifier("room.board")
      boardTap(.power, x: (RoomPanel.power.x - left - gap / 2) * k, y: (r.y + r.h) * k, width: gap * k, height: 44, act)
        .accessibilityLabel(Text(off ? "mr.board.turnOn" : "mr.board.turnOff"))
        .accessibilityIdentifier("room.board.power")
      boardTap(.next, x: (RoomPanel.next.x - left - gap / 2) * k, y: (r.y + r.h) * k, width: gap * k, height: 44, act)
        .accessibilityLabel(Text("mr.board.next"))
        .accessibilityIdentifier("room.board.next")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func boardTap(
    _ tap: BoardTap, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, _ act: @escaping (BoardTap) -> Void
  ) -> some View {
    Button {
      act(tap)
      // số trên bảng vừa đổi: Koa ngoái nhìn
      if tap != .open, !reduceMotion { director.request(.look("board")) }
    } label: {
      Color.clear.contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .frame(width: width, height: height)
    .offset(x: x, y: y)
  }

  /// Vùng chạm cúp và khung mốc (#792), theo đúng tầng máy quay của kệ (`props`) và của tường để
  /// ngón tay trúng món đang thấy. Nằm dưới Koa: Koa đứng trước kệ thì chạm vẫn là chọc Koa.
  @ViewBuilder
  private func shelfTaps(_ width: CGFloat, height: CGFloat, shot: KoaParallax.Shot, anchor: UnitPoint) -> some View {
    let k = Double(width) / StudioScene.width
    let variant = studio.decor["shelf"]
    ZStack(alignment: .topLeading) {
      ForEach(shelf) { item in
        if case .cup(let i) = item.place, let r = KoaShelf.cupRect(i, shelf: variant, scene: studio.decor["scene"]) {
          // ba cúp cách nhau ~38 điểm: vùng chạm không lấn sang cúp bên cạnh
          shelfButton(item, r, k: k, minWidth: 38)
        }
      }
    }
    .frame(width: width, height: height, alignment: .topLeading)
    .parallax(.props, shot, k: k, anchor: anchor)
    ZStack(alignment: .topLeading) {
      ForEach(shelf) { item in
        if case .frame(let kind) = item.place { shelfButton(item, KoaShelf.frameRect(kind), k: k, minWidth: 32) }
      }
    }
    .frame(width: width, height: height, alignment: .topLeading)
    .parallax(.wall, shot, k: k, anchor: anchor)
  }

  /// Chạm vào khóm lá (04/11, Kiệt): lá ngả ra xa ngón tay rồi lắc tắt dần, tiếng lá sột soạt.
  private func plantTap(_ width: CGFloat, height: CGFloat, shot: KoaParallax.Shot, anchor: UnitPoint) -> some View {
    let k = Double(width) / StudioScene.width
    let leaves = (x: 268.0, y: 300.0, width: 96.0, height: 70.0)  // khóm lá trên chậu cây (gốc lá ~ x 316)
    return Color.clear
      .contentShape(Rectangle())
      .frame(width: leaves.width * k, height: leaves.height * k)
      .onTapGesture(coordinateSpace: .local) { p in
        director.touchPlant(fromLeft: Double(p.x) / k < leaves.width / 2)
      }
      .offset(x: leaves.x * k, y: leaves.y * k)
      .frame(width: width, height: height, alignment: .topLeading)
      .parallax(.props, shot, k: k, anchor: anchor)
      .accessibilityHidden(true)
  }

  /// Một vùng chạm trong suốt, giữa đúng món, cao ít nhất 44 điểm.
  private func shelfButton(
    _ item: ShelfItem, _ r: (x: Double, y: Double, width: Double, height: Double), k: Double, minWidth: Double
  ) -> some View {
    let w = max(r.width * k, minWidth)
    let h = max(r.height * k, 44)
    return Button { tell(item) } label: {
      Color.clear.contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .frame(width: w, height: h)
    .offset(x: (r.x + r.width / 2) * k - w / 2, y: (r.y + r.height / 2) * k - h / 2)
    // VoiceOver đi qua hành động có tên của sân khấu
    .accessibilityHidden(true)
  }

  /// Chạm cúp / khung (#792): Koa nhìn về kệ rồi kể, có ngày và số thật. VoiceOver không đọc bóng
  /// thoại vẽ trên tranh, nên lúc gọi bằng hành động thì đọc to câu của Koa.
  private func tell(_ item: ShelfItem, announce: Bool = false) {
    shelfLine = item.line
    director.tell(item.line)
    if !reduceMotion { director.request(.look("shelf")) }
    if announce { AccessibilityNotification.Announcement(item.line).post() }
  }

  /// Vùng sàn nhận chạm (dưới Koa — chạm Koa vẫn là chọc Koa): chạm đâu Koa đi tới đó
  /// (ngoài vùng sàn hợp lệ thì tới điểm gần nhất).
  private func floorTaps(_ width: CGFloat) -> some View {
    let k = Double(width) / StudioScene.width
    let top = 360.0, bottom = StudioScene.sceneBottom
    return Color.clear
      .contentShape(Rectangle())
      .frame(width: width, height: (bottom - top) * k)
      // chạm tính từ đỉnh vùng sàn: `.offset` phải nằm ngoài cử chỉ, không thì `p.y` đã gồm `top`
      .onTapGesture(coordinateSpace: .local) { p in
        guard canWalk else { return }
        let s = KoaParallax.floorTap(x: p.x, y: p.y, scale: k, top: top, zoom: layered ? KoaParallax.overscan : 1)
        visit.walked()
        if reduceMotion { director.place(s) } else { director.request(.walkTo(s)) }
      }
      .offset(y: top * k)
      .accessibilityHidden(true)
  }

  /// Koa lớn dần theo cấp (neo ở chân).
  private var levelScale: Double { min(1 + Double(level - 1) * 0.012, 1.1) }

  /// Koa sống trong phòng theo `KoaDirectorDriver`. Giảm chuyển động / rời màn / app ra
  /// nền: đồng hồ dừng, Koa đứng nguyên chỗ (như trước khi có đạo diễn).
  /// `away`: Koa của sân khấu nhường chỗ ngay cho Koa của cảnh đi ngủ, không trôi theo phòng.
  private func livingHero(_ width: CGFloat, away: Bool) -> some View {
    let running = !reduceMotion && onScreen && scenePhase == .active && !inBedroom && !bedShown && wakeScene == nil
    let height = width / StudioScene.width * (StudioScene.sceneBottom + KoaBedroom.tail)
    let anchor = UnitPoint(x: 0.5, y: KoaParallax.anchorY / (StudioScene.sceneBottom + KoaBedroom.tail))
    return TimelineView(.animation(minimumInterval: director.moving ? nil : 1.0 / 30, paused: !running)) { tl in
      let f = running ? step(tl.date) : director.frame
      // đồng hồ dừng và Koa vừa được đặt chỗ mới (Giảm chuyển động): đứng ở đó
      let still = running ? nil : director.placed
      // đoạn diễn sửa đồ: giữ khung phóng sẵn như lúc đứng yên (không lia, không đẩy) để đồ vật của cảnh trùng khít
      let shot = !layered ? KoaParallax.Shot(framing: 0) : frozen || reduceMotion || spatialOff ? KoaParallax.Shot() : director.shot
      let _ = (lens?.shot = shot)
      // nghiêng máy mạnh: đèn trần lắc (Kiệt 23/11)
      let _ = director.takeLampJolt().map { j in
        lens?.lamp.push(at: tl.date.timeIntervalSinceReferenceDate, strength: j.strength, direction: j.direction)
      }
      let x = still?.x ?? f?.x ?? KoaRoomMap.stageMark.x
      let y = still.map(KoaRoomMap.screenY) ?? f?.screenY ?? StudioScene.stageMark.y
      let _ = (lens?.koa = (x: x, y: y, scale: still.map { KoaRoomMap.scale($0.d) } ?? f?.scale ?? 1))
      let koaAmp = KoaParallax.amp(koa: still?.plane ?? f?.plane ?? .stage, y: y)
      let play = running && !away ? f?.play : nil
      let ballOut = if case .ball = play?.prop { true } else { false }
      ZStack(alignment: .topLeading) {
        if layered {
          StudioLayers(
            options: backdrop, plantSway: sceneSway?(tl.date) ?? (director.swaying ? f?.plantSway ?? 0 : 0), shot: shot,
            size: CGSize(width: width, height: height), light: scheme == .light, showsHaze: false, ballOut: ballOut, side: side)
          .koaDustFilm(dust)
          if !reduceMotion, !away, RoomScene.of(backdrop) != nil {
            RoomNearLife(t: tl.date.timeIntervalSinceReferenceDate, k: width / StudioScene.width, room: backdrop)
              .frame(width: width, height: height)
              .parallax(.stage, shot, k: width / StudioScene.width, anchor: anchor)
          }
          if let broken, broken != .neon {
            StudioBroken(item: broken, t: reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate, drop: 0, k: width / StudioScene.width, room: backdrop)
              .frame(width: width, height: height)
              .parallax(broken == .board ? .props : .stage, shot, k: width / StudioScene.width, anchor: anchor)
              .allowsHitTesting(false)
          }
        } else if director.swaying {
          // lá cây đang rung (~3 giây): vẽ cả căn phòng đè lên phòng tĩnh, có cây đang lay. Trước đây
          // tách phần từ chậu cây trở lên sang lớp riêng: đèn và viền tối vẽ hai lớp nên độ sáng
          // nhảy lúc bật / tắt (Kiệt 31/10). Bậc 0,25° nên `StudioPlans` dùng lại được.
          var o = studio
          let _ = (o.plantSway = f?.plantSway ?? 0)
          StudioBackdrop(options: o)
            .koaDustFilm(dust)
            .frame(width: width, height: width / StudioScene.width * StudioScene.sceneBottom)
            .allowsHitTesting(false)
        }
        if !away {
          let spot = still ?? f.map { KoaRoomMap.Spot($0.plane, $0.x, $0.depth) } ?? KoaRoomMap.stageMark
          KoaCastShadow(
            x: spot.x + shot.shift(koaAmp) + (play?.x ?? 0) * playUnit, ground: spot.d - KoaRoomMap.stageHeight,
            scale: KoaRoomMap.scale(spot.d), k: Double(width) / StudioScene.width, lift: (play?.air ?? 0) * playUnit)
            .frame(width: width, height: height, alignment: .topLeading)
            .scaleEffect(shot.scale(koaAmp), anchor: anchor)
        }
        if !shelf.isEmpty, !away { shelfTaps(width, height: height, shot: shot, anchor: anchor) }
        if !away { plantTap(width, height: height, shot: shot, anchor: anchor) }
        if let play {
          playProps(play, front: false, width, height: height, x: x + shot.shift(koaAmp), y: y)
            .scaleEffect(shot.scale(koaAmp), anchor: anchor)
        }
        hero(
          width, x: x + shot.shift(koaAmp), y: y,
          scale: still.map { KoaRoomMap.scale($0.d) } ?? f?.scale ?? 1,
          direct: running ? f : nil, date: tl.date
        )
        .scaleEffect(shot.scale(koaAmp), anchor: anchor)
        .opacity(away ? 0 : 1)
        .animation(nil, value: away)
        if let play {
          playProps(play, front: true, width, height: height, x: x + shot.shift(koaAmp), y: y)
            .scaleEffect(shot.scale(koaAmp), anchor: anchor)
        }
        if !away, let beat = director.speech, let line = beat.topic.toldByRoom ? shelfLine : talkLine?(beat) {
          KoaBubble(
            line: line, width: width, x: x, headY: y - Self.heroWidth * KoaMath.aspect * levelScale * (f?.scale ?? 1)
          )
          .transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
        }
        if !away {
          occlusion(width, still ?? f.map { KoaRoomMap.Spot($0.plane, $0.x, $0.depth) }, plantSway: f?.plantSway ?? 0)
            .parallax(.props, shot, k: Double(width) / StudioScene.width, anchor: anchor)
        }
        #if DEBUG
          // chế độ đo luôn bỏ qua lớp debug (nó chiếm ~5–7 điểm % CPU, làm sai số đo)
          if debugMap, !benchMode { KoaMapOverlay(frame: f).frame(width: width, height: width / StudioScene.width * StudioScene.sceneBottom) }
        #endif
      }
      .scaleEffect(shot.zoom, anchor: anchor)
    }
    .onChange(of: running) { _, on in
      if !on {
        director.pause()
        if inBedroom || bedShown { director.restCamera() }
      }
    }
  }

  /// Một đơn vị của khung Koa (240 bề ngang) là bao nhiêu đơn vị phòng, lúc Koa đứng ở chỗ gốc trên bục.
  private var playUnit: Double { Self.heroWidth * levelScale / 240 }
  /// Mặt sàn dưới chân Koa trong tranh phòng, theo cách `hero` đặt hình.
  private func playFloor(_ y: Double) -> Double { y + 6 - (KoaMath.aspect * 240 - KoaPlay.Frame.floor) * playUnit }

  /// Đồ của cảnh diễn, trước hay sau Koa.
  private func playProps(_ f: KoaPlay.Frame, front: Bool, _ width: CGFloat, height: CGFloat, x: Double, y: Double) -> some View {
    let k = Double(width) / StudioScene.width
    return KoaPlayProps(
      frame: f, front: front, foot: CGPoint(x: Double(side) + x * k, y: playFloor(y) * k), unit: playUnit * k, light: scheme == .light, room: studio)
      // màn rộng: đồ của cảnh ra tới tận mép màn
      .frame(width: width + 2 * side, height: height)
      .offset(x: -side)
      .frame(width: width, height: height, alignment: .topLeading)
  }

  private func step(_ date: Date) -> KoaDirector.Frame {
    director.context.canWalk = canWalk && !frozen
    let hour = Calendar.current.component(.hour, from: date)
    director.context.night = sleep.winding(hour: hour, minute: Calendar.current.component(.minute, from: date))
    director.framed = !bedtime
    director.spatial = !spatialOff
    director.held = frozen
    let mark = KoaRoomMap.stageMark
    // bóng thuộc lớp đồ đạc, Koa thuộc lớp bục: bù độ lệch của máy quay để bóng rời chỗ và về chỗ không giật
    let drift = layered && !spatialOff ? director.shot.shift(KoaParallax.Plane.props.amp) - director.shot.shift(KoaParallax.Plane.stage.amp) : 0
    director.context.ball = KoaPlayBall.home(studio, foot: (mark.x - drift, playFloor(KoaRoomMap.screenY(mark))), unit: playUnit)
    director.context.guest = .suited(
      StudioTallRoom.weather(studio), night: scheme == .dark, outdoors: RoomScene.of(studio) == .rooftop)
    director.dayFace = KoaEmotion.state(emotion).expression
    director.lineOf = talkLine
    return director.step(date, heroWidth: Self.heroWidth * levelScale)
  }

  /// Đồ vật đứng TRƯỚC Koa (Koa ở sàn, sau chân đồ): vẽ lại đúng phần ảnh của căn phòng
  /// trong hình đồ vật, đè lên Koa. Lớp này trùng từng điểm ảnh với phòng bên dưới nên không
  /// thấy được ở chỗ không có Koa — đồ vật không "hiện lên" (Kiệt 30/10).
  @ViewBuilder
  private func occlusion(_ width: CGFloat, _ spot: KoaRoomMap.Spot?, plantSway: Double) -> some View {
    if let spot {
      let objects = KoaRoomMap.occluding(spot)
      if !objects.isEmpty {
        var o = studio
        let _ = (o.plantSway = director.swaying ? plantSway : 0)
        StudioFront(options: o, indices: Set(objects.flatMap(\.elements)), side: side)
          .equatable()
          .koaDustFilm(dust)
          .roomBleed(side, width: width, height: width / StudioScene.width * StudioScene.sceneBottom)
          .allowsHitTesting(false)
      }
    }
  }

  /// Koa đứng trên bục: `size = round(HERO_W·k)`, đỉnh ở `412k − 1,25·size + 6k`. Đi trong
  /// phòng: chân ở `(x, y)` của phòng, to / nhỏ theo chiều sâu (`scale`, neo ở chân).
  private func hero(
    _ width: CGFloat, x: Double = StudioScene.stageMark.x, y: Double = StudioScene.stageMark.y, scale: Double = 1,
    direct: KoaDirector.Frame? = nil, date: Date? = nil
  ) -> some View {
    let k: Double = Double(width) / StudioScene.width
    let size: Double = (Self.heroWidth * k).rounded()
    let left: Double = x * k - size / 2
    let top: Double = y * k - size * KoaMath.aspect + 6 * k
    return MascotFigureView(
      emotion: shownEmotion, equipped: equipped, gesture: gesture, size: size, build: build, interactive: true,
      walks: walks, direct: direct,
      // chạm Koa (Kiệt 04/11): không nhảy nữa — giật mình tại chỗ, rồi cảm xúc và câu nói theo
      // chỗ chạm (`KoaTap`); giọng koala kiểu mèo Tom thay tiếng "boop"
      // KOA-T44: Giảm chuyển động chỉ bỏ cú nhún / giật, KHÔNG bỏ phản ứng — chạm vẫn ra nét mặt, tiếng, câu
      // nói (đúng hợp đồng của `KoaFigureView.onTap`; trước đây chạm Koa không làm gì).
      onTap: walks
        ? {
          if !reduceMotion { director.boost() }
          director.touched()
          visit.poked()
        } : nil,
      onTapZone: walks ? { zone, left in director.tapped(zone, left: left) } : nil,
      // phòng: Koa theo đồng hồ của sân khấu (một đồng hồ, không vẽ hai lần)
      date: walks ? date : nil, onTouch: walks ? { director.boost() } : nil,
      idleClock: walks ? director.frame?.idleClock : nil,
      lift: lifts.frame(at: date, on: walks && !reduceMotion && shownEmotion == .curl, sound: onScreen && scenePhase == .active))
      .environment(\.koaAmbience, .room(studio, weather: StudioTallRoom.weather(studio)))
      .scaleEffect(levelScale * scale, anchor: .bottom)
      .modifier(KoaPlayMotion(frame: direct?.play, unit: playUnit * k))
      .scaleEffect(x: walks ? director.squash.x : 1, y: walks ? director.squash.y : 1, anchor: .bottom)
      // KOA-T48: bỏ cú gật `celebrateSignal` — bộ đếm của phòng không tăng từ 29/10 (bỏ thưởng chuỗi,
      // 2a883637) nên gật không bao giờ chạy; phòng mừng qua đạo diễn (`KoaDirector`).
      .offset(x: left, y: top)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

/// Đồng hồ của các bài tập trong phòng: chỉ chạy khi Koa đang tập và màn đang vẽ, nên mở lại phòng thì tập tiếp đúng chỗ.
@MainActor
final class KoaLiftClock {
  private var t = 0.0
  private var last: Date?

  func frame(at date: Date?, on: Bool, sound: Bool = false) -> KoaLift.Frame? {
    guard on, let date else {
      t = 0
      last = nil
      return nil
    }
    #if DEBUG
      // `-koaLift deadlift`: bắt đầu từ bài này
      if last == nil, let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-koaLift"),
        let m = KoaLift.Move(rawValue: ProcessInfo.processInfo.arguments.dropFirst(i + 1).first ?? "")
      {
        t = Double(KoaLift.Move.allCases.firstIndex(of: m)!) * KoaLift.turn
      }
    #endif
    if let last {
      let was = t
      t += min(0.1, max(0, date.timeIntervalSince(last)))
      if sound { KoaLift.sounds(from: was, to: t).forEach(KoaSound.lift) }
    }
    last = date
    return KoaLift.frame(at: t)
  }
}

/// Cỡ của sân khấu: theo tỉ lệ tranh trên điện thoại; trên màn rộng thì hết bề ngang, cao theo tranh ở giữa.
private struct StageSize: ViewModifier {
  /// Chiều cao tranh, đơn vị phòng.
  let units: Double
  let frame: KoaRoomFrame?

  func body(content: Content) -> some View {
    if let frame, frame.side > 0 {
      content.frame(maxWidth: .infinity).frame(height: units * frame.k)
    } else {
      content
        .aspectRatio(StudioScene.width / units, contentMode: .fit)
        .frame(maxWidth: .infinity)
    }
  }
}

/// Căn phòng studio (#527, S1): `StudioScene.tree` → `KoaPaint` → `Canvas`,
/// toạ độ 390 phủ theo bề ngang (`xMidYMin slice` của RN).
struct StudioBackdrop: View {
  let options: StudioScene.Options
  var side: CGFloat = 0

  var body: some View {
    let plan = StudioPlans.room(options)
    Canvas { ctx, canvas in
      var c = ctx
      c.enterRoom(canvas, side: side)
      KoaCanvas.draw(plan, in: &c)
    }
    .accessibilityHidden(true)
  }
}

/// Kế hoạch vẽ của căn phòng, lưu sẵn theo `Options` (30/10, hiệu năng): phòng tĩnh — dựng
/// cây + giải kiểu một lần cho mỗi bộ tuỳ chọn, không dựng lại mỗi lần sân khấu cập nhật.
@MainActor
enum StudioPlans {
  private struct Key: Hashable {
    let options: StudioScene.Options
    let only: Set<Int>?
    var layer: String?
  }
  private static var cache: [Key: [KoaPaint.Op]] = [:]
  private static var order: [Key] = []

  static func room(_ o: StudioScene.Options) -> [KoaPaint.Op] {
    plan(Key(options: o, only: nil)) { StudioScene.tree(o) }
  }

  /// Riêng sân khấu đang dùng (góc nhìn từ trên lúc dọn bụi).
  static func stage(_ o: StudioScene.Options) -> [KoaPaint.Op] {
    plan(Key(options: o, only: nil, layer: "stage")) { RoomGround.stage(o) }
  }

  static func objects(_ o: StudioScene.Options, _ indices: Set<Int>) -> [KoaPaint.Op] {
    plan(Key(options: o, only: indices)) { StudioScene.objects(o, indices) }
  }

  static func attic(light: Bool, reach: Double = 0) -> [KoaPaint.Op] {
    var o = StudioScene.Options()
    o.light = light
    return plan(Key(options: o, only: nil, layer: "attic.\(reach)")) { KoaBedroom.tall(light: light, reach: reach) }
  }

  static func tall(_ o: StudioScene.Options, _ id: String, reach: Double = 0) -> [KoaPaint.Op] {
    plan(Key(options: o, only: nil, layer: "tall.\(id).\(reach)")) { StudioTall.tree(o, layer: id, reach: reach) }
  }

  static func layer(_ o: StudioScene.Options, _ id: String) -> [KoaPaint.Op] {
    plan(Key(options: o, only: nil, layer: id)) {
      StudioScene.layers.first { $0.id == id }.map { StudioScene.tree(o, layer: $0) } ?? []
    }
  }

  private static func plan(_ k: Key, _ build: () -> [KoaRender.Element]) -> [KoaPaint.Op] {
    if let p = cache[k] { return p }
    let p = KoaPaint.plan(KoaRender.Element("Svg", kids: build()))
    cache[k] = p
    order.append(k)
    // lá rung tạo vài chục bộ tuỳ chọn (bậc 0,25°): giữ đủ để một đợt rung dùng lại, có chặn
    if order.count > 96 { cache[order.removeFirst()] = nil }
    return p
  }
}

/// Phần phòng che Koa: căn phòng hoàn chỉnh (cả viền tối, vệt đèn, bục nằm trên đồ vật), chỉ
/// lộ trong hình đồ vật. Vẽ riêng đồ vật thì thiếu các lớp ấy nên đồ sáng bừng lên khi bật.
/// `Equatable`: đồng hồ sân khấu chạy mà phòng không đổi thì không vẽ lại.
struct StudioFront: View, Equatable {
  let options: StudioScene.Options
  let indices: Set<Int>
  var side: CGFloat = 0

  var body: some View {
    StudioBackdrop(options: options, side: side)
      .mask { StudioObjects(options: options, indices: indices, side: side) }
  }
}

/// Vài đồ vật của căn phòng (`StudioScene.objects`) — hình mặt nạ của lớp che Koa, chậu cây đang rung.
struct StudioObjects: View {
  let options: StudioScene.Options
  let indices: Set<Int>
  var side: CGFloat = 0

  var body: some View {
    let plan = StudioPlans.objects(options, indices)
    Canvas { ctx, canvas in
      var c = ctx
      c.enterRoom(canvas, side: side)
      KoaCanvas.draw(plan, in: &c)
    }
    .accessibilityHidden(true)
  }
}

/// Chữ thử thách tuần (`CHALLENGE_TEXT`: tên, mô tả, phần thưởng), chép máy
/// vào `challenge-text.json` (`apps/ios/tools/challenge-text/gen.mjs --check`).
enum ChallengeText {
  private struct File: Decodable {
    let titles: [String: [String: String]]
    let descs: [String: [String: String]]
    let rewards: [String: [String: String]]
  }

  private static let file: File? = {
    guard let url = Bundle.main.url(forResource: "challenge-text", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return nil }
    return try? JSONDecoder().decode(File.self, from: data)
  }()

  /// `nil` khi khoá lạ — màn dùng tiêu đề đã lưu trong hàng (`t ? … : ch.title`).
  static func title(_ key: String, lang: AppPreferences.Lang) -> String? { file?.titles[key]?[lang.rawValue] }
  static func desc(_ key: String, lang: AppPreferences.Lang) -> String? { file?.descs[key]?[lang.rawValue] }
  static func reward(_ key: String, lang: AppPreferences.Lang) -> String? { file?.rewards[key]?[lang.rawValue] }

  /// Tiếng Anh — giá trị lịch sử ghi vào hàng gieo (RN: `t.title.en`, …).
  static func english(_ key: String) -> (title: String, desc: String, reward: String) {
    (file?.titles[key]?["en"] ?? key, file?.descs[key]?["en"] ?? "", file?.rewards[key]?["en"] ?? "")
  }
}

extension Color {
  /// "#rrggbb" — màu nhấn của hạng (`RANKS[].color`), cố định như RN.
  init(hex: String) {
    let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    let v = UInt32(s, radix: 16) ?? 0x8b93a4
    self.init(
      red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
  }
}

/// Khung cắt của sân khấu: đúng bề ngang, cao thêm phần kính phòng ngủ vẽ trên mép tranh (`KoaVista.rise`).
private struct KoaStageClip: Shape {
  func path(in rect: CGRect) -> Path {
    let extra = rect.width / StudioScene.width * KoaVista.rise
    return Path(CGRect(x: rect.minX, y: rect.minY - extra, width: rect.width, height: rect.height + extra))
  }
}

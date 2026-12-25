import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Phòng thay đồ của Koa trên `MascotShopBook` — thiết kế lại 23/12 (Kiệt: "cải thiện lại toàn bộ UI UX").
///
/// - Trên: chính căn phòng của Koa (`ShopStage`), tràn mép; máy quay đi giữa Koa và từng chỗ trong phòng.
/// - Dưới: một bảng ba phần Trang phục / Đồ phòng / Bộ đồ. Ô chỉ có hình, tên và giá; không khung trong khung.
/// - Đồ đã có: chạm là Koa mặc và lưu luôn, chạm lại hay "Không mặc" là tháo, có nút hoàn tác (Kiệt 23/12: "UI UX lúc mặc
///   và thử và tháo đồ"; trước phải bấm thêm "Mặc" / "Cởi" ở thanh dưới).
/// - Đồ chưa có: chạm là thử, và chỉ lúc ấy mới có thanh ở đáy màn: Mua (có bảng xác nhận, hỏng thì dừng và nói rõ;
///   server định giá, trừ xu), hay Để dành khi chưa đủ xu.
/// - Phối ngẫu nhiên từ đồ đã có, lưu bộ tự phối, gửi ảnh Koa (`KoaCloset`, giữ trên máy).
struct ShopView: View {
  let book: MascotShopBook
  let lang: AppPreferences.Lang
  /// Phòng đang ban ngày hay ban đêm, để cảnh ở đây nối liền với phòng.
  var daytime = false
  /// Món thử sẵn khi mở (chạm "Đang để dành" ở phòng).
  var start: String?
  /// Sổ xu đổi (mua / nhận thưởng) — phòng linh vật đọc lại.
  var onWalletChange: () -> Void = {}
  /// Những món vừa mua được, để Koa ở phòng nói một câu khi quay lại.
  var onBought: ([MascotShop.Item]) -> Void = { _ in }

  enum Tab: Hashable { case outfits, room, sets }
  enum Filter: Hashable { case all, mine, buyable }

  @State private var retrying = false
  @State private var tab: Tab = .outfits
  @State private var slot: KoaFlags.Slot?
  /// Chỗ đang chọn ở tab Đồ phòng: `scene` là bối cảnh, `podium` là sân khấu, còn lại theo `StudioScene.decorSpots`.
  @State private var spot = RoomScene.spot
  @State private var filter: Filter = .all
  /// Đang thử: nhóm mặc (`MascotShop.wearGroup`) → món, `nil` = cởi món đang mặc ở nhóm ấy.
  @State private var trying: [String: String?] = [:]
  /// Nhóm đang thử chung với một món chưa mua (thử cả bộ): chờ mua xong mới lưu, bỏ thử thì về nguyên như cũ.
  @State private var held: Set<String> = []
  @State private var saving = false
  /// Các bộ vừa mặc trước đây, mới nhất ở cuối, để hoàn tác.
  @State private var past: [[String]] = []
  @State private var taps = 0
  @State private var notice: Notice?
  @State private var confirming = false
  @State private var applying = false
  @State private var bought = 0
  @State private var store: KoaClosetStore?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize

  /// Bảng chọn bo góc đè lên chân sân khấu chừng này.
  private static let lap: CGFloat = 26
  /// Bề rộng trang; từ 900 điểm sân khấu đứng cạnh kệ đồ thay vì nằm trên.
  @State private var page = PageWidth.compact
  private var wide: Bool { page == .wide }

  struct Notice: Equatable {
    let text: String
    let good: Bool
  }

  var body: some View {
    GeometryReader { g in
      let height = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
      if wide {
        HStack(alignment: .top, spacing: DS.Spacing.lg) {
          stage(top: 0, bottom: 0)
            .frame(width: 440)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.bottom, DS.Spacing.md)
          panel
        }
        .padding(.horizontal, DS.Spacing.lg)
        .frame(maxWidth: 1100)
        .frame(maxWidth: .infinity)
      } else {
        VStack(spacing: -Self.lap) {
          stage(top: g.safeAreaInsets.top, bottom: Self.lap)
            .frame(height: height * stageShare(height))
          panel
            .padding(.top, DS.Spacing.md)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .background(
              DS.Color.background.swiftUI,
              in: UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous))
        }
        .ignoresSafeArea(edges: .top)
        .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: stageShare(height))
      }
    }
    .onGeometryChange(for: PageWidth.self) { PageWidth($0.size.width) } action: { page = $0 }
    .background(DS.Color.background.swiftUI)
    .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    .navigationTitle(Text(verbatim: ""))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    // Giờ và pin đọc được trên tranh, bất kể máy để chế độ nào.
    .toolbarColorScheme(wide ? nil : daytime ? .light : .dark, for: .navigationBar)
    // cùng hàng nút với phòng Koa, sáng tối theo giao diện app (Kiệt 23/12)
    .toolbar(.hidden, for: .navigationBar)
    .safeAreaInset(edge: .top, spacing: 0) { KoaRoomTopBar { coins.padding(.horizontal, 14) } }
    .keepsSwipeBack()
    .loadTask {
      if store == nil { store = KoaClosetStore(userId: book.userId) }
      if case .loading = book.phase { await book.load() }
      open(start)
    }
    .sensoryFeedback(.success, trigger: bought)
    .sensoryFeedback(.selection, trigger: taps)
    .onChange(of: free.map { "\($0.group)=\($0.key ?? "")" }) { _, _ in save() }
    .onChange(of: notice) { _, new in
      if let new { AccessibilityNotification.Announcement(new.text).post() }
    }
    .sheet(isPresented: $confirming) { confirmSheet }
  }

  /// Phần màn của sân khấu. Đồ phòng mỗi chỗ chỉ ba, bốn món nên căn phòng được cao hơn, không để trống nửa dưới.
  /// Máy cao thì tab Trang phục cũng nhích lên một chút, để viên xu ở góc không che bảng số trên tường.
  private func stageShare(_ height: CGFloat) -> CGFloat {
    if tab == .room && !typeSize.isAccessibilitySize { return 0.58 }
    return height > 750 && !typeSize.isAccessibilitySize ? 0.48 : 0.45
  }

  /// Mở thẳng một món: đúng tab, đúng ô, Koa thử sẵn.
  private func open(_ key: String?) {
    #if DEBUG
      // chụp soát: nhiều món cách nhau dấu phẩy, `@chỗ` để xem một chỗ của phòng
      if let key, key.contains(",") {
        for part in key.split(separator: ",").map(String.init) {
          if part.hasPrefix("@") { spot = String(part.dropFirst()) } else if let it = MascotShop.item(part) {
            tab = .room
            trying[MascotShop.wearGroup(it.key)] = .some(it.key)
          }
        }
        return
      }
    #endif
    guard let key, trying.isEmpty, let it = MascotShop.item(key), !book.owned.contains(key) else { return }
    if it.kind == .outfit {
      tab = .outfits
      slot = it.slot.flatMap(KoaFlags.Slot.init)
    } else {
      tab = .room
      spot = MascotShop.isStage(it) ? "podium" : it.slot ?? "podium"
    }
    trying[MascotShop.wearGroup(key)] = .some(key)
  }

  private func noticeLine(_ notice: Notice) -> some View {
    Text(verbatim: notice.text)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(notice.good ? DS.Color.readinessGreen.swiftUI : DS.Color.destructive.swiftUI)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 4)
  }

  private var coins: some View {
    Label {
      Text(verbatim: book.balance.formatted(.number.locale(.app)))
    } icon: {
      Image(systemName: "circle.circle.fill").foregroundStyle(DS.Color.readinessYellowGraphic.swiftUI)
    }
    .labelStyle(.titleAndIcon)
    .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
    .foregroundStyle(DS.Color.foreground.swiftUI)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("shop.balance \(book.balance.formatted(.number.locale(.app)))"))
  }

  // MARK: - Sân khấu

  /// Đồ trên người Koa: đang mặc, rồi các món đang thử đè lên từng nhóm.
  private var worn: [String] {
    var on = book.inventory.filter(\.equipped).map(\.itemKey)
    for (group, key) in trying where group != "stage" {
      on.removeAll { MascotShop.wearGroup($0) == group }
      if let key { on.append(key) }
    }
    return on
  }

  private func stage(top: CGFloat, bottom: CGFloat) -> some View {
    ShopStage(
      equipped: wornWithStage, spot: tab == .room ? spot : nil, ready: book.phase == .ready, cheers: bought,
      rank: book.gains.rank, daytime: daytime, top: top, bottom: bottom,
      pick: tab == .room ? { s in spot = s; notice = nil } : nil,
      pickSlot: tab == .outfits && book.phase == .ready ? { s in choose { slot = s } } : nil)
      .overlay(alignment: .bottomLeading) {
        // đang thử món chưa mua thì nút ✕ ở thanh dưới đã là lối quay lại
        if tab != .room, toBuy.isEmpty, let back = undoable {
          tool("arrow.uturn.backward", String(localized: "wd.undo")) { undo(to: back) }
            .accessibilityIdentifier("shop.undo")
            .padding(DS.Spacing.md)
            .padding(.bottom, bottom)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
      }
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: toBuy.isEmpty && undoable != nil)
      .overlay(alignment: .bottomTrailing) {
        if case .ready = book.phase {
          tools.padding(DS.Spacing.md).padding(.bottom, bottom)
        }
      }
  }

  /// Ba việc với bộ đang đứng trên bục: phối ngẫu nhiên, giữ lại, gửi ảnh.
  private var tools: some View {
    VStack(spacing: DS.Spacing.sm) {
      if tab != .room {
        if KoaCloset.canShuffle(owned: book.owned) {
          tool("shuffle", String(localized: "wd.shuffle"), action: shuffle)
            .accessibilityIdentifier("shop.shuffle")
        }
        if !KoaCloset.clothes(worn).isEmpty {
          let kept = store?.closet.keeps(worn) == true
          tool(kept ? "bookmark.fill" : "bookmark", String(localized: kept ? "wd.outfit.kept" : "wd.outfit.keep")) { keepOutfit() }
            .accessibilityIdentifier("shop.keep")
        }
      }
      let photo = KoaRoomPhoto(equipped: wornWithStage, rank: book.gains.rank, daytime: daytime, lang: String(Locale.app.identifier.prefix(2)))
      ShareLink(item: photo, preview: SharePreview(Text("wd.photo"), image: photo)) { toolFace("square.and.arrow.up") }
        .buttonStyle(TodayPressStyle())
        .accessibilityLabel(Text("wd.photo"))
    }
  }

  private func tool(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { toolFace(symbol) }
      .buttonStyle(TodayPressStyle())
      .accessibilityLabel(Text(verbatim: label))
  }

  private func toolFace(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(.system(size: 17, weight: .semibold))
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .contentTransition(.symbolEffect(.replace))
      .frame(width: 46, height: 46)
      .modifier(KoaRoomGlass(radius: 23))
      .contentShape(Circle())
  }

  private func shuffle() {
    var rng = SystemRandomNumberGenerator()
    guard let pick = KoaCloset.shuffle(owned: book.owned, wearing: worn, using: &rng) else { return }
    wear(pick)
  }

  /// Koa mặc thử đúng bộ này, ô nào bộ không có thì để trống.
  private func wear(_ outfit: [String]) {
    remember()
    put(on: outfit)
  }

  private func put(on outfit: [String]) {
    notice = nil
    taps += 1
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      for s in KoaFlags.Slot.allCases {
        let group = "outfit:\(s.rawValue)"
        let key = outfit.first { MascotShop.wearGroup($0) == group }
        let current = book.inventory.first { $0.equipped && MascotShop.wearGroup($0.itemKey) == group }?.itemKey
        if key == current { trying[group] = nil } else { trying[group] = .some(key) }
      }
      hold()
    }
  }

  /// Cả bộ có món chưa mua thì những món đã có trong bộ cũng chỉ là đang thử.
  private func hold() {
    held = toBuy.isEmpty ? [] : Set(changes.map(\.group))
  }

  /// Nhớ bộ đang mặc trước khi đổi.
  private func remember() {
    let now = KoaCloset.clothes(worn)
    guard past.last != now else { return }
    past.append(now)
    if past.count > 12 { past.removeFirst() }
  }

  /// Bộ gần nhất khác bộ đang đứng trên bục.
  private var undoable: [String]? {
    let now = KoaCloset.clothes(worn)
    return past.last { $0 != now }
  }

  private func undo(to outfit: [String]) {
    if let i = past.lastIndex(of: outfit) { past.removeSubrange(i...) }
    put(on: outfit)
  }

  private func keepOutfit() {
    let kept = store?.closet.keeps(worn) == true
    store?.change { c in
      if kept { c.outfits.removeAll { $0 == KoaCloset.clothes(worn) } } else { c.keep(worn) }
    }
    notice = Notice(text: String(localized: kept ? "wd.outfit.removed" : "wd.outfit.saved"), good: true)
  }

  // MARK: - Bối cảnh

  private static let sceneGroup = "decor:\(RoomScene.spot)"

  /// Bối cảnh đang hiện (đang dùng hoặc đang thử); `nil` = phòng thành phố.
  private var scene: RoomScene? {
    if let tried = trying[Self.sceneGroup] { return tried.flatMap { key in RoomScene.allCases.first { $0.itemKey == key } } }
    return RoomScene.active(book.equipped)
  }

  /// Món đang dùng ở một nhóm. Trong một bối cảnh thì đồ phòng là món tự chọn cho riêng nơi ấy, không phải món đang bày ở
  /// phòng thành phố.
  private func current(_ group: String) -> String? {
    if RoomScene.groups.contains(group) {
      if let scene { return scene.chosen(store?.closet.rooms ?? [:], owned: book.owned)[group] }
      if group == "stage" { return MascotShop.activeStageKey(book.equipped) }
    }
    return book.inventory.first { $0.equipped && MascotShop.wearGroup($0.itemKey) == group }?.itemKey
  }

  /// Đổi bối cảnh thì những món phòng đang thử dở ở nơi cũ không còn nghĩa.
  private func leaveScene() {
    for g in RoomScene.groups { trying[g] = nil }
  }

  private func isLockedHere(_ it: MascotShop.Item) -> Bool { scene?.fits(it.key) == false }

  private func sceneName(_ s: RoomScene?) -> String {
    s.flatMap { MascotShop.item($0.itemKey)?.name(lang) } ?? String(localized: "wd.scene.city")
  }

  /// Đồ đang dùng + đang thử, kể cả sân khấu (nhóm `stage`).
  private var wornWithStage: [String] {
    var on = KoaCloset.clothes(worn)
    for group in [Self.sceneGroup] + RoomScene.groups {
      if let tried = trying[group] {
        if let tried { on.append(tried) }
      } else if let now = current(group) {
        on.append(now)
      }
    }
    return on
  }

  /// Món đổi so với đang mặc: (nhóm, món mới hay `nil` = cởi).
  private var changes: [(group: String, key: String?)] {
    trying.compactMap { group, key in
      return key == current(group) ? nil : (group, key)
    }
    .sorted { $0.group < $1.group }
  }

  /// Món đang thử mà chưa có.
  private var toBuy: [MascotShop.Item] {
    changes.compactMap { $0.key.flatMap(MascotShop.item) }.filter { !book.owned.contains($0.key) }
  }

  private var lockedTry: MascotShop.Item? {
    toBuy.first { ($0.unlockRank ?? 0) > book.gains.rank }
  }

  /// Thay đổi không phải mua gì: lưu ngay.
  private var free: [(group: String, key: String?)] {
    changes.filter { c in
      guard c.key.map(book.owned.contains) ?? true else { return false }
      return toBuy.isEmpty || !held.contains(c.group)
    }
  }

  /// Lưu lần lượt những gì vừa đổi. Hình trên Koa đã đổi từ lúc chạm; server từ chối thì trả về như cũ và nói lý do.
  private func save() {
    guard !saving, !free.isEmpty else { return }
    saving = true
    Task {
      defer { saving = false }
      var waits = 0
      while let change = free.first {
        let result: MascotShopBook.WearOutcome
        if let scene, RoomScene.groups.contains(change.group) {
          // đồ của một bối cảnh giữ trên máy: phòng thành phố trên server còn nguyên cách bày
          store?.change { c in
            var rooms = c.rooms ?? [:]
            rooms[scene.rawValue, default: [:]][change.group] = change.key
            c.rooms = rooms
          }
          drop(change)
          continue
        }
        if let key = change.key {
          result = await book.setWorn(key, on: true)
        } else if let current = book.inventory.first(where: { $0.equipped && MascotShop.wearGroup($0.itemKey) == change.group })?.itemKey {
          result = await book.setWorn(current, on: false)
        } else {
          drop(change)
          continue
        }
        switch result {
        case .done: drop(change)
        case .busy:
          waits += 1
          guard waits < 20 else { return }
          try? await Task.sleep(for: .milliseconds(150))
        case .gone:
          drop(change)
          notice = Notice(text: String(localized: "shop.error.gone"), good: false)
        case .failed(let f):
          drop(change)
          // Đổi món đã có thì không trừ xu nào: câu "xu được trừ ở máy chủ" của lúc mua không hợp ở đây.
          notice = Notice(text: f == .offline ? String(localized: "shop.wear.offline") : Self.message(f), good: false)
        }
      }
    }
  }

  /// Xong một thay đổi, trừ khi trong lúc chờ người dùng đã đổi ý lần nữa.
  private func drop(_ change: (group: String, key: String?)) {
    guard let now = trying[change.group], now == change.key else { return }
    trying[change.group] = nil
    held.remove(change.group)
  }

  private var total: Int { toBuy.reduce(0) { $0 + $1.price } }

  /// Món nên để dành khi chưa đủ xu: món đắt nhất trong các món đang thử mà chưa có.
  private var savingFor: MascotShop.Item? { toBuy.max { $0.price < $1.price } }

  /// Thanh ở đáy màn: câu báo (nếu có) và việc làm được với những món đang thử.
  @ViewBuilder private var bottomBar: some View {
    VStack(spacing: DS.Spacing.sm) {
      if let notice {
        noticeLine(notice)
          .padding(.horizontal, DS.Spacing.md)
          .padding(.vertical, 10)
          .modifier(KoaRoomGlass(radius: 20))
          .transition(.opacity)
          .task(id: notice) {
            guard notice.good else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { self.notice = nil } }
          }
      }
      if case .ready = book.phase, !toBuy.isEmpty { tryBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
    }
    .frame(maxWidth: 560)
    .padding(.horizontal, 12)
    .padding(.bottom, DS.Spacing.sm)
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: toBuy.isEmpty)
  }

  private var tryBar: some View {
    let short = total - book.balance
    return HStack(spacing: DS.Spacing.sm) {
      Button {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
          trying = [:]
          held = []
        }
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(width: 44, height: 44)
          .background(DS.Color.foreground.swiftUI.opacity(0.1), in: Circle())
      }
      .buttonStyle(TodayPressStyle())
      .accessibilityLabel(Text("wd.try.clear"))
      VStack(alignment: .leading, spacing: 1) {
        // từ hai món thì tên bị cắt giữa chừng trên máy hẹp: nói số món, tên từng món đã có dưới ô của nó
        Text(verbatim: toBuy.count > 1 ? String(localized: "wd.try.count \(toBuy.count)") : toBuy.map { $0.name(lang) }.joined())
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
        if lockedTry == nil {
          if short > 0 {
            Text("wd.short \(short.formatted(.number.locale(.app)))")
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          } else {
            Text(String(localized: "wd.confirm.left \((book.balance - total).formatted(.number.locale(.app)))"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        } else {
          Text("wd.state.trying")
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.85)
      Spacer(minLength: 4)
      if let locked = lockedTry {
        let need = locked.unlockRank ?? 0
        Label(MascotRules.ranks[min(need, MascotRules.ranks.count - 1)].name(lang), systemImage: "lock.fill")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .padding(.horizontal, 12)
          .frame(minHeight: 44)
          .background(DS.Color.foreground.swiftUI.opacity(0.1), in: Capsule())
      } else if short > 0 {
        let saving = savingFor.map { $0.key == store?.closet.goal } ?? false
        Button {
          let key = saving ? nil : savingFor?.key
          store?.change { $0.goal = key }
          notice = saving ? nil : Notice(text: String(localized: "wd.goal.set"), good: true)
        } label: {
          Label(String(localized: saving ? "wd.goal.on" : "wd.goal.save"), systemImage: saving ? "star.fill" : "star")
            .lineLimit(1)
            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
        }
        .buttonStyle(DSPillButtonStyle(saving ? .secondary : .primary))
        .accessibilityIdentifier("shop.goal")
      } else {
        Button {
          confirming = true
        } label: {
          HStack(spacing: 4) {
            if applying { ProgressView().controlSize(.small) }
            Text("wd.try.buy \(total.formatted(.number.locale(.app)))")
          }
        }
        .buttonStyle(DSPillButtonStyle(.primary))
        .disabled(applying)
        .accessibilityIdentifier("shop.apply")
      }
    }
    .padding(8)
    .modifier(KoaRoomGlass(radius: 30))
    // thanh một dòng: chữ lớn hơn nữa thì cụt; tấm xác nhận ghi lại đủ
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
  }

  // MARK: - Kệ

  /// Bảng chọn: ba phần, hàng ô, rồi lưới.
  private var panel: some View {
    VStack(spacing: DS.Spacing.md) {
      switch book.phase {
      case .loading:
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      case .failed:
        // KOA-T57 (24/11): màn lỗi có nút thử lại (trước chỉ có kéo-làm-mới, khó thấy).
        VStack(spacing: DS.Spacing.sm) {
          Text("shop.loadfailed")
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .multilineTextAlignment(.center)
          Button {
            Task { retrying = true; await book.load(); retrying = false }
          } label: {
            if retrying { ProgressView() } else { Text("common.retry") }
          }
          .buttonStyle(.bordered)
          .disabled(retrying)
          .accessibilityIdentifier("shop.retry")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      case .ready:
        VStack(spacing: DS.Spacing.md) {
          Picker(selection: $tab) {
            Text("shop.tab.outfit").tag(Tab.outfits)
            Text("wd.tab.room").tag(Tab.room)
            Text(verbatim: book.setsReady > 0 ? "\(String(localized: "wd.tab.sets")) (\(book.setsReady))" : String(localized: "wd.tab.sets"))
              .tag(Tab.sets)
          } label: {
            Text("shop.title")
          }
          .pickerStyle(.segmented)
          .onChange(of: tab) { _, _ in notice = nil }
          if tab == .outfits { slots } else if tab == .room { spots }
        }
        .padding(.horizontal, DS.Spacing.md)
        ScrollView {
          grid
            .padding(.horizontal, DS.Spacing.md)
            .padding(.bottom, DS.Spacing.lg)
        }
        .refreshable { await book.load() }
        // đổi ô thì về đầu lưới
        .id("\(tab)\(slot?.rawValue ?? "")\(spot)")
        .transition(.identity)
      }
    }
  }

  private var columns: [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : wide ? 4 : 3)
  }

  @ViewBuilder private var grid: some View {
    switch tab {
    case .outfits:
      let shown = items
      VStack(spacing: 2) {
        HStack {
          Text("wd.count \(shown.count)")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          Spacer()
          filterMenu
        }
        // nút lọc cao 44 để dễ bấm; kéo hàng lên cho gần hàng ô
        .padding(.top, typeSize.isAccessibilitySize ? 0 : -10)
        if shown.isEmpty {
          Text(filter == .mine ? "shop.empty.closet" : "shop.empty.category")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Spacing.lg)
        } else {
          LazyVGrid(columns: columns, spacing: DS.Spacing.md) {
            if let slot, filter != .buyable { bareTile(slot) }
            ForEach(shown) { tile($0) }
          }
        }
      }
    case .room:
      VStack(alignment: .leading, spacing: DS.Spacing.lg) {
        LazyVGrid(columns: columns, spacing: DS.Spacing.md) {
          defaultTile
          ForEach(items) { tile($0) }
        }
        if spot == RoomScene.spot {
          if let scene { gifts(scene) }
        } else if let scene, items.contains(where: isLockedHere) {
          Text("wd.scene.note \(sceneName(scene))")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(.top, 2)
    case .sets:
      sets
    }
  }

  /// Tám món đi cùng bối cảnh: chạm thì máy quay tới đúng chỗ của món.
  private func gifts(_ scene: RoomScene) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      VStack(alignment: .leading, spacing: 2) {
        setsTitle("wd.scene.gifts \(scene.gifts.count)")
        Text("wd.scene.keep")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      LazyVGrid(columns: columns, spacing: DS.Spacing.md) {
        ForEach(scene.gifts, id: \.spot) { gift in
          Button {
            choose { spot = gift.spot }
          } label: {
            VStack(alignment: .leading, spacing: 7) {
              Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { ShopThumb(item: nil, spot: gift.spot, scene: scene) }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(DS.Color.foreground.swiftUI.opacity(0.08), lineWidth: 0.75) }
              Text(verbatim: gift.name(lang))
                .font(DS.TextStyle.footnote.weight(.semibold))
                .foregroundStyle(DS.Color.foreground.swiftUI)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(TodayPressStyle())
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Text(verbatim: gift.name(lang)))
          .accessibilityHint(Text("shop.preview"))
        }
      }
    }
  }

  private var filterMenu: some View {
    Menu {
      Picker(selection: $filter) {
        Text("shop.cat.all").tag(Filter.all)
        Text("wd.filter.mine \(book.owned.count)").tag(Filter.mine)
        Text("wd.filter.buyable").tag(Filter.buyable)
      } label: {
        Text("wd.filter")
      }
    } label: {
      HStack(spacing: 5) {
        Image(systemName: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        Text(filterName)
      }
      .font(DS.TextStyle.footnote.weight(.semibold))
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .accessibilityIdentifier("shop.filter")
  }

  private var filterName: String {
    switch filter {
    case .all: String(localized: "shop.cat.all")
    case .mine: String(localized: "wd.filter.mine \(book.owned.count)")
    case .buyable: String(localized: "wd.filter.buyable")
    }
  }

  /// Món theo tab / ô / bộ lọc, độ hiếm rồi giá (như lưới cũ). Tab Đồ phòng: sáu sân
  /// khấu hay món của chỗ đang chọn, không lọc.
  private var items: [MascotShop.Item] {
    if tab == .room {
      let list = spot == "podium" ? MascotShop.stages : MascotShop.decor.filter { $0.slot == spot }
      return list.sorted { (isLockedHere($0) ? 1 : 0, $0.price) < (isLockedHere($1) ? 1 : 0, $1.price) }
    }
    return MascotShop.onSale
      .filter { $0.kind == .outfit }
      .filter { slot == nil || $0.slot == slot?.rawValue }
      .filter {
        switch filter {
        case .all: true
        case .mine: book.owned.contains($0.key)
        case .buyable:
          !book.owned.contains($0.key) && ($0.unlockRank ?? 0) <= book.gains.rank && $0.price <= book.balance
        }
      }
      .sorted { ($0.rarity.order, $0.price) < ($1.rarity.order, $1.price) }
  }

  /// SF Symbols không có hình cái quần (trước là hình người đi bộ).
  private static let shortsIcon = "koa.shorts"

  private static let slotIcon: [KoaFlags.Slot: String] = [
    .head: "hat.cap", .face: "eyeglasses", .top: "tshirt", .bottom: shortsIcon, .shoes: "shoe",
    .back: "backpack", .hand: "hand.raised",
  ]

  static func slotName(_ s: KoaFlags.Slot) -> String {
    switch s {
    case .head: String(localized: "wd.slot.head")
    case .face: String(localized: "wd.slot.face")
    case .top: String(localized: "wd.slot.top")
    case .bottom: String(localized: "wd.slot.bottom")
    case .shoes: String(localized: "wd.slot.shoes")
    case .back: String(localized: "wd.slot.back")
    case .hand: String(localized: "wd.slot.hand")
    }
  }

  private var slots: some View {
    HStack(spacing: 0) {
      choice("square.grid.2x2", String(localized: "shop.cat.all"), on: slot == nil) { slot = nil }
      ForEach(MascotShop.liveSlots, id: \.self) { s in
        choice(Self.slotIcon[s] ?? "circle", Self.slotName(s), on: slot == s) { slot = s }
      }
    }
  }

  private func choose(_ action: @escaping () -> Void) {
    notice = nil
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), action)
  }

  /// Một ô chọn của hàng trên lưới; dùng chung cho đồ mặc và đồ phòng.
  private func choice(_ symbol: String, _ name: String, on: Bool, action: @escaping () -> Void) -> some View {
    Button {
      choose(action)
    } label: {
      VStack(spacing: 5) {
        Group {
          if symbol == Self.shortsIcon {
            ShortsShape().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).frame(width: 20, height: 16)
          } else {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
          }
        }
          .foregroundStyle(on ? DS.Color.background.swiftUI : DS.Color.foreground.swiftUI)
          .frame(width: 44, height: 44)
          .background(on ? DS.Color.foreground.swiftUI : DS.Color.foreground.swiftUI.opacity(0.07), in: Circle())
        Text(verbatim: name)
          .font(.system(size: 11, weight: on ? .semibold : .regular))
          .foregroundStyle(on ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .frame(maxWidth: .infinity)
      // nhãn co được nên từng bị ép nhỏ mỗi khi thanh mua hiện lên; phần nhường chỗ phải là lưới bên dưới
      .fixedSize(horizontal: false, vertical: true)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: name))
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    // bảy ô trên một hàng nên nhãn không lớn theo cỡ chữ: giữ tay thì hệ thống phóng to
    .accessibilityShowsLargeContentViewer { Text(verbatim: name) }
  }

  private static let spotIcon: [String: String] = [
    RoomScene.spot: "photo.artframe",
    "shelf": "dumbbell", "board": "number.square", "window": "window.casement",
    "plants": "leaf", "lamp": "lamp.ceiling", "podium": "circle.bottomhalf.filled", "floor": "square.grid.3x3", "rug": "circle.circle",
  ]

  static func spotName(_ s: String) -> String {
    switch s {
    case RoomScene.spot: String(localized: "wd.spot.scene")
    case "shelf": String(localized: "wd.spot.shelf")
    case "board": String(localized: "wd.spot.board")
    case "window": String(localized: "wd.spot.window")
    case "plants": String(localized: "wd.spot.plants")
    case "lamp": String(localized: "wd.spot.lamp")
    case "floor": String(localized: "wd.spot.floor")
    case "rug": String(localized: "wd.spot.rug")
    default: String(localized: "wd.spot.podium")
    }
  }

  /// Bối cảnh, sân khấu, thảm, sàn rồi 5 chỗ còn lại, cùng kiểu với hàng ô trang phục. Chín ô: máy hẹp thì lướt ngang.
  private var spots: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 0) {
        ForEach([RoomScene.spot, "podium", "rug", "floor"] + StudioScene.decorSpots.filter { $0 != "podium" }, id: \.self) { s in
          choice(Self.spotIcon[s] ?? "circle", Self.spotName(s), on: spot == s) { spot = s }
            .containerRelativeFrame(.horizontal) { w, _ in Self.tileWidth(w) }
        }
      }
    }
    .noPullRefresh()
    .scrollIndicators(.hidden)
    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
  }

  /// Đủ chỗ thì chín ô chia đều; không đủ thì ô cuối luôn ló một nửa, để biết hàng còn lướt được.
  private static func tileWidth(_ w: CGFloat) -> CGFloat {
    let fit = w / 56
    return fit >= 9 ? w / 9 : w / ((fit - 0.5).rounded(.down) + 0.5)
  }

  // MARK: - Thẻ món

  /// Món đang hiện trên Koa (đang mặc hoặc đang thử) ở nhóm của nó.
  private func shown(_ it: MascotShop.Item) -> Bool {
    let group = MascotShop.wearGroup(it.key)
    if let tried = trying[group] { return tried == it.key }
    return current(group) == it.key
  }

  private func tap(_ it: MascotShop.Item) {
    let group = MascotShop.wearGroup(it.key)
    notice = nil
    taps += 1
    if isLockedHere(it) {
      notice = Notice(text: String(localized: "wd.scene.locked \(it.name(lang)) \(sceneName(scene))"), good: false)
      return
    }
    if it.kind == .outfit { remember() }
    held.remove(group)
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      if group == Self.sceneGroup { leaveScene() }
      if let tried = trying[group], tried == it.key {
        // chạm lại món đang thử → bỏ thử, về đồ đang mặc
        trying[group] = nil
      } else if trying[group] == nil, current(group) == it.key {
        // chạm bối cảnh đang dùng thì giữ nguyên: về thành phố bằng ô của thành phố
        guard group != Self.sceneGroup else { return }
        // chạm món đang mặc → tháo
        trying[group] = .some(nil)
      } else {
        trying[group] = .some(it.key)
      }
    }
  }

  /// Nhóm mặc của chỗ đang chọn ở tab Đồ phòng.
  private var spotGroup: String { spot == "podium" ? "stage" : "decor:\(spot)" }

  /// Tên món gốc của chỗ đang chọn: thành phố gọi là "Gốc", bối cảnh gọi đúng tên món tặng kèm.
  private var defaultName: String {
    if spot == RoomScene.spot { return sceneName(nil) }
    return scene?.gifts.first { $0.spot == spot }?.name(lang) ?? String(localized: "wd.default")
  }

  /// Món gốc của chỗ (miễn phí, luôn có): đang hiện khi nhóm không có món nào.
  private var defaultTile: some View {
    let group = spotGroup
    let current = current(group)
    let on: Bool = {
      if let tried = trying[group] { return tried == nil }
      return current == nil
    }()
    return Button {
      notice = nil
      taps += 1
      held.remove(group)
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
        // về gốc = cởi món đang dùng; đang thử gốc mà chạm lại thì bỏ thử
        if group == Self.sceneGroup { leaveScene() }
        if trying[group] != nil { trying[group] = nil }
        if current != nil, !on { trying[group] = .some(nil) }
      }
    } label: {
      tileFace(nil, name: defaultName, on: on) {
        Text(on ? (current == nil ? "shop.using" : "wd.state.trying") : scene != nil && spot != RoomScene.spot ? "wd.scene.gift" : "wd.state.free")
      }
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityHint(Text("shop.preview"))
  }

  /// Ô đầu của một chỗ trên người: không mặc gì ở đó. Lối tháo đồ nhìn thấy được, cạnh việc chạm lại món đang mặc.
  private func bareTile(_ slot: KoaFlags.Slot) -> some View {
    let group = "outfit:\(slot.rawValue)"
    let on = !worn.contains { MascotShop.wearGroup($0) == group }
    return Button {
      guard !on else { return }
      notice = nil
      taps += 1
      remember()
      held.remove(group)
      let current = book.inventory.contains { $0.equipped && MascotShop.wearGroup($0.itemKey) == group }
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
        trying[group] = current ? .some(nil) : nil
      }
    } label: {
      tileFace(nil, name: String(localized: "wd.none"), on: on, bare: true) { Text(on ? "wd.none.on" : "shop.takeoff") }
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier("shop.none.\(slot.rawValue)")
  }

  /// Hình của ô: vuông, bo góc; đang ở trên Koa thì có viền, đang mặc thì thêm dấu tích, đang để dành thì có sao.
  private func tileFace<Status: View>(
    _ it: MascotShop.Item?, name: String, on: Bool, worn: Bool = false, locked: Bool = false, bare: Bool = false, @ViewBuilder status: () -> Status
  ) -> some View {
    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
    return VStack(alignment: .leading, spacing: 7) {
      Color.clear
        .aspectRatio(1, contentMode: .fit)
        .overlay {
          if bare {
            ShopBackdrop().overlay {
              Image(systemName: "nosign").font(.system(size: 34, weight: .light)).foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.55))
            }
          } else {
            ShopThumb(item: it, spot: spot, scene: spot == RoomScene.spot || it.map(isLockedHere) == true ? nil : scene)
          }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(DS.Color.foreground.swiftUI.opacity(on ? 1 : 0.08), lineWidth: on ? 2.5 : 0.75) }
        .overlay(alignment: .topTrailing) {
          if worn {
            badge("checkmark")
          } else if let it, it.key == store?.closet.goal {
            badge("star.fill")
          } else if locked {
            badge("lock.fill")
          }
        }
      // Tên tối đa hai dòng, chữ trạng thái ngay dưới tên; hàng cao theo ô dài nhất.
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: name)
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(2)
          .minimumScaleFactor(0.8)
          .multilineTextAlignment(.leading)
        status()
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .lineLimit(1)
      }
      .padding(.horizontal, 2)
    }
    .contentShape(Rectangle())
  }

  private func badge(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(.system(size: 11, weight: .heavy))
      .foregroundStyle(DS.Color.background.swiftUI)
      .frame(width: 24, height: 24)
      .background(DS.Color.foreground.swiftUI, in: Circle())
      .padding(8)
      .accessibilityHidden(true)
  }

  private func tile(_ it: MascotShop.Item) -> some View {
    let on = shown(it)
    let owned = book.owned.contains(it.key)
    let equipped = current(MascotShop.wearGroup(it.key)) == it.key
    let need = it.unlockRank ?? 0
    let misfit = isLockedHere(it)
    let locked = misfit || (!owned && need > book.gains.rank)
    let saving = it.key == store?.closet.goal
    return Button {
      tap(it)
    } label: {
      tileFace(it, name: it.name(lang), on: on, worn: equipped, locked: locked) {
        status(it, owned: owned, equipped: equipped, on: on, locked: locked)
      }
      .opacity(misfit ? 0.5 : 1)
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityHint(Text("shop.preview"))
    .accessibilityIdentifier("shop.item.\(it.key)")
    .contextMenu {
      if !owned, !locked {
        Button {
          store?.change { $0.goal = saving ? nil : it.key }
          notice = saving ? nil : Notice(text: String(localized: "wd.goal.set"), good: true)
        } label: {
          Label(String(localized: saving ? "wd.goal.stop" : "wd.goal.save"), systemImage: saving ? "star.slash" : "star")
        }
      }
    }
  }

  @ViewBuilder private func status(
    _ it: MascotShop.Item, owned: Bool, equipped: Bool, on: Bool, locked: Bool
  ) -> some View {
    Group {
      if isLockedHere(it) {
        Text("wd.scene.unfit")
      } else if equipped && on {
        Text(it.kind == .stage || it.kind == .decor ? "shop.using" : "wd.state.wearing")
      } else if on {
        Text("wd.state.trying")
      } else if owned {
        Text("wd.state.owned")
      } else if locked {
        let need = it.unlockRank ?? 0
        Label(MascotRules.ranks[min(need, MascotRules.ranks.count - 1)].name(lang), systemImage: "lock.fill")
      } else {
        HStack(spacing: 3) {
          Image(systemName: "circle.circle.fill")
            .foregroundStyle(DS.Color.readinessYellowGraphic.swiftUI)
            .accessibilityHidden(true)
          Text(verbatim: it.price.formatted(.number.locale(.app))).monospacedDigit()
        }
      }
    }
  }

  // MARK: - Mua / mặc

  private var confirmSheet: some View {
    let list = toBuy
    let total = list.reduce(0) { $0 + $1.price }
    return VStack(alignment: .leading, spacing: DS.Spacing.md) {
      Text(list.count == 1 ? String(localized: "wd.confirm.title.one") : String(localized: "wd.confirm.title \(list.count)"))
        .font(DS.TextStyle.title)
        .foregroundStyle(DS.Color.foreground.swiftUI)
      VStack(spacing: 0) {
        ForEach(list) { it in
          HStack(spacing: 12) {
            // hình của món, để biết đang mua gì mà không phải nhìn ra sau tấm
            ShopThumb(item: it)
              .frame(width: 52, height: 52)
              .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
              Text(verbatim: it.name(lang))
              if let s = RoomScene.allCases.first(where: { $0.itemKey == it.key }) {
                Text("wd.scene.gifts \(s.gifts.count)").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
              }
            }
            Spacer()
            price(it.price)
          }
          .font(DS.TextStyle.body)
          .padding(.vertical, 6)
          if it.key != list.last?.key { Divider().opacity(0.6) }
        }
        // một món thì tổng bằng giá món, không nhắc lại
        if list.count > 1 {
          Divider().opacity(0.6)
          HStack {
            Text("wd.confirm.total")
            Spacer()
            price(total)
          }
          .font(DS.TextStyle.headline)
          .frame(minHeight: 48)
        }
      }
      .foregroundStyle(DS.Color.foreground.swiftUI)
      if book.balance < total {
        Text("shop.notenough")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      } else {
        Text(String(localized: "wd.confirm.left \((book.balance - total).formatted(.number.locale(.app)))"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      // đồ phòng / sân khấu thì "dùng", có đồ mặc thì "mặc"
      let wearing = list.contains { $0.kind == .outfit }
      DSButton(wearing ? String(localized: "wd.confirm.buy") : String(localized: "wd.confirm.buyUse"), style: .primary) {
        confirming = false
        Task { await apply() }
      }
      .disabled(book.balance < total || applying)
      // Lối ra không mua (04/12): trước chỉ có nút mua, thiếu Gains thì không còn nút nào bấm được.
      DSButton(String(localized: "common.cancel"), style: .secondary) { confirming = false }
        .accessibilityIdentifier("shop.confirm.cancel")
    }
    .padding(DS.Spacing.lg)
    .mediumSheet()
  }

  private func price(_ value: Int) -> some View {
    HStack(spacing: 5) {
      Image(systemName: "circle.circle.fill")
        .foregroundStyle(DS.Color.readinessYellowGraphic.swiftUI)
        .accessibilityHidden(true)
      Text(verbatim: value.formatted(.number.locale(.app))).monospacedDigit()
    }
  }

  /// Mua món chưa có (lần lượt, hỏng thì dừng). Mua xong thì mọi thứ đang thử là của mình, `save` lưu tiếp.
  private func apply() async {
    guard !applying else { return }
    applying = true
    defer { applying = false }
    let buying = toBuy
    var got = 0
    for it in buying {
      switch await book.buy(it) {
      case .bought:
        got += 1
        // mua lúc đang ở một bối cảnh: món cũng được bày ngay ở đây
        let group = MascotShop.wearGroup(it.key)
        if let scene, RoomScene.groups.contains(group) {
          store?.change { c in
            var rooms = c.rooms ?? [:]
            rooms[scene.rawValue, default: [:]][group] = it.key
            c.rooms = rooms
          }
        }
      case .locked(let need):
        let name = MascotRules.ranks[min(need, MascotRules.ranks.count - 1)].name(lang)
        return stop(got, of: buying, String(localized: "shop.lockedRank \(name)"))
      case .poor, .failed(.insufficientCoins):
        return stop(got, of: buying, String(localized: "shop.notenough"))
      case .failed(.unknownItem):
        // server chưa có giá của món (đồ phòng trước khi migration `koa_room_decor` chạy)
        return stop(got, of: buying, String(localized: "wd.notForSale"))
      case .busy:
        return
      case .failed(let f):
        return stop(got, of: buying, Self.message(f))
      }
    }
    noteBought(got, of: buying)
    held = []
    if notice == nil { notice = Notice(text: String(localized: "shop.bought"), good: true) }
    save()
  }

  private func noteBought(_ got: Int, of buying: [MascotShop.Item]) {
    guard got > 0 else { return }
    bought += 1
    onWalletChange()
    onBought(Array(buying.prefix(got)))
    Telemetry.capture(.koaItemBought, ["items": String(got)])
  }

  private func stop(_ got: Int, of buying: [MascotShop.Item], _ why: String) {
    let total = buying.count
    noteBought(got, of: buying)
    notice = Notice(
      text: got > 0 ? String(localized: "wd.partial \(got) \(total) \(why)") : why, good: false)
  }

  static func message(_ f: MascotFailure) -> String {
    f == .offline ? String(localized: "shop.offline") : MascotRoomView.message(f)
  }

  // MARK: - Bộ sưu tập

  private var sets: some View {
    let two = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: wide ? 3 : 2)
    return VStack(alignment: .leading, spacing: DS.Spacing.lg) {
      if let kept = store?.closet.outfits, !kept.isEmpty {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
          setsTitle("wd.sets.mine")
          LazyVGrid(columns: columns, spacing: 12) {
            ForEach(kept, id: \.self) { outfit in keptTile(outfit) }
          }
        }
      }
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        setsTitle("shop.collections")
        LazyVGrid(columns: two, spacing: DS.Spacing.lg) {
          ForEach(MascotShop.liveCollections) { c in setTile(c) }
        }
      }
    }
  }

  private func setsTitle(_ key: LocalizedStringKey) -> some View {
    Text(key)
      .font(DS.TextStyle.headline)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .accessibilityAddTraits(.isHeader)
  }

  /// Chỉ bộ đồ, không có người (một màn một Koa); chạm thì Koa trên sân khấu mặc.
  private func outfitArt(_ keys: [String], on: Bool, ratio: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
    return Color.clear
      .aspectRatio(ratio, contentMode: .fit)
      .overlay {
        GeometryReader { g in
          let w = min(g.size.width, g.size.height / KoaMath.aspect) * 0.94
          KoaFigureView(itemsOnly: true, worn: KoaEmotion.worn(keys), size: w, animated: false)
            .frame(width: g.size.width, height: g.size.height)
        }
        .background { ShopBackdrop() }
      }
      .clipShape(shape)
      .overlay { shape.strokeBorder(DS.Color.foreground.swiftUI.opacity(on ? 1 : 0.08), lineWidth: on ? 2.5 : 0.75) }
      .accessibilityHidden(true)
  }

  private func keptTile(_ outfit: [String]) -> some View {
    let on = KoaCloset.clothes(worn) == outfit
    let names = outfit.compactMap { MascotShop.item($0)?.name(lang) }.joined(separator: ", ")
    return Button {
      wear(outfit)
    } label: {
      VStack(alignment: .leading, spacing: DS.Spacing.xs) {
        outfitArt(outfit, on: on, ratio: 1)
        Text(verbatim: names)
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .multilineTextAlignment(.leading)
          .lineLimit(2)
      }
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityLabel(Text(verbatim: names))
    .accessibilityAddTraits(on ? .isSelected : [])
    .contextMenu {
      Button(role: .destructive) {
        store?.change { $0.outfits.removeAll { $0 == outfit } }
      } label: {
        Label(String(localized: "wd.outfit.remove"), systemImage: "bookmark.slash")
      }
    }
  }

  private func setTile(_ c: MascotShop.Collection) -> some View {
    let p = MascotShop.progress(c, owned: book.owned)
    let on = Set(c.itemKeys).isSubset(of: worn)
    let coins = c.rewardCoins.formatted(.number.locale(.app))
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Button {
        tryOn(c)
      } label: {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
          outfitArt(c.itemKeys, on: on, ratio: 0.92)
          Text(verbatim: c.name(lang))
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(1)
          HStack(spacing: 4) {
            ForEach(c.itemKeys, id: \.self) { key in
              Capsule()
                .fill(book.owned.contains(key) ? DS.Color.readinessGreen.swiftUI : DS.Color.foreground.swiftUI.opacity(0.14))
                .frame(height: 5)
            }
          }
          .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle())
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        Text(verbatim: "\(c.name(lang)), \(String(localized: "shop.set.progress \(p.have.formatted(.number.locale(.app))) \(p.total.formatted(.number.locale(.app)))"))"))
      .accessibilityHint(Text("wd.set.try"))
      .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
      if book.isClaimed(c) {
        Label(String(localized: "shop.set.claimed"), systemImage: "checkmark")
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      } else if p.complete {
        Button {
          Task { await claim(c) }
        } label: {
          Text("shop.claim \(coins)").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(DSPillButtonStyle(.primary))
        .disabled(book.claiming)
      } else {
        // Chưa đủ món thì chỉ nói phần thưởng (22/12), không có nút xám bấm không được.
        HStack(spacing: 4) {
          Text(verbatim: "\(p.have)/\(p.total)")
          Spacer(minLength: 0)
          Image(systemName: "circle.circle.fill").foregroundStyle(DS.Color.readinessYellowGraphic.swiftUI)
          Text(verbatim: "+\(coins)")
        }
        .font(DS.TextStyle.caption.monospacedDigit())
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("shop.set.reward \(coins)"))
      }
    }
  }

  /// Koa mặc thử cả bộ trên sân khấu; món nào chưa có thì thanh dưới tính tổng tiền như khi thử từng món.
  private func tryOn(_ c: MascotShop.Collection) {
    notice = nil
    taps += 1
    remember()
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      for key in c.itemKeys { trying[MascotShop.wearGroup(key)] = .some(key) }
      hold()
    }
  }

  private func claim(_ c: MascotShop.Collection) async {
    notice = nil
    switch await book.claim(c) {
    case .claimed:
      bought += 1
      onWalletChange()
    case .notReady, .busy: break
    case .failed(let f):
      notice = Notice(text: f == .offline ? String(localized: "shop.claim.offline") : Self.message(f), good: false)
    }
  }
}

/// Ảnh của một món: chính món ấy, cùng bộ vẽ với sân khấu, đặt giữa ô theo khung thật của nó (23/12; trước cắt theo ô
/// đồ nên nón nằm lệch lên, quần tụt xuống). 22/12: không vẽ Koa ở từng ô, Koa duy nhất của trang đứng trên sân khấu.
struct WardrobeThumb: View {
  let item: MascotShop.Item
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let art = Self.art(item, paper: scheme == .light)
    Canvas { ctx, size in
      let r = art.box
      // món nhỏ (băng cổ tay) không phóng tới mức thô nét
      let k = min(size.width / max(r.width, 48), size.height / max(r.height, 48)) * 0.8
      var c = ctx
      c.translateBy(x: size.width / 2 - (r.x + r.width / 2) * k, y: size.height / 2 - (r.y + r.height / 2) * k)
      c.scaleBy(x: k, y: k)
      KoaCanvas.draw(art.plan, in: &c)
    }
    .accessibilityHidden(true)
  }

  private struct Key: Hashable { let item: String, paper: Bool }
  @MainActor private static var cache: [Key: (plan: [KoaPaint.Op], box: KoaPaint.Rect)] = [:]

  @MainActor private static func art(_ item: MascotShop.Item, paper: Bool) -> (plan: [KoaPaint.Op], box: KoaPaint.Rect) {
    let key = Key(item: item.key, paper: paper)
    if let hit = cache[key] { return hit }
    var o = KoaRender.Options()
    o.itemsOnly = true
    o.live = false
    o.paper = paper
    o.flat = paper
    o.worn = KoaEmotion.worn([item.key])
    let plan = KoaPaint.plan(KoaRender.figure(o))
    let whole = KoaPaint.bounds([.move(.init(0, 0)), .line(.init(KoaMath.width, KoaMath.height))])
    // Băng cổ tay có hai chiếc ở hai bên người, mỗi chiếc cắt trong khung cánh tay xoay: lấy chiếc bên phải.
    let wrap = KoaPaint.bounds([.move(.init(164, 212)), .line(.init(197, 242))])
    let made = (plan: plan, box: item.slot == "hand" ? wrap : KoaPaint.extent(plan) ?? whole)
    cache[key] = made
    return made
  }
}

/// Quần short nhìn thẳng: cạp, hai ống, đường đáy.
private struct ShortsShape: Shape {
  func path(in r: CGRect) -> Path {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
    var s = Path()
    s.move(to: p(0.12, 0))
    s.addLine(to: p(0.88, 0))
    s.addLine(to: p(1, 1))
    s.addLine(to: p(0.6, 1))
    s.addLine(to: p(0.5, 0.52))
    s.addLine(to: p(0.4, 1))
    s.addLine(to: p(0, 1))
    s.closeSubpath()
    s.move(to: p(0.1, 0.22))
    s.addLine(to: p(0.9, 0.22))
    return s
  }
}

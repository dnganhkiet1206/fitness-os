import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn huy chương (#527) — `app/awards.tsx` @ fac9ac2 trên `AwardsBook`.
///
/// Như RN:
/// - đầu màn: ô huy chương vàng, "Đã đạt N / 29 huy chương", vòng phần trăm;
/// - tám nhóm theo miền (Buổi tập gộp `first_workout`), mỗi nhóm đếm "x/y";
/// - mỗi huy chương: đĩa theo hạng (chưa mở thì xám), mốc trên mặt đĩa
///   ("10K"), tên + mô tả theo ngôn ngữ app (`award-text.json`, chép máy từ
///   RN), thanh tiến độ "12 / 30" chỉ khi biết CẢ HAI đầu (nguồn hỏng không vẽ
///   thành 0%), ngày đạt + nút chia sẻ khi đã có;
/// - mở màn là xét và trao một lần (`checkAndGrant`), từng cái một.
///
/// Vừa trao: thêm vào hàng ăn mừng (`fireCelebration`) — pháo hoa + thẻ hiện ở
/// gốc Hôm nay — kèm một dòng + VoiceOver trên màn này. Khác RN: Koa chưa
/// "ăn mừng" theo (`triggerMascotAction`); RN
/// không báo lỗi đọc (vẽ như chưa có gì) — ở đây đọc hỏng là màn lỗi có thử lại.
struct AwardsView: View {
  let book: AwardsBook
  let lang: AppPreferences.Lang

  @Environment(AppServices.self) private var services
  @Namespace private var medalZoom
  /// Huy chương đang cầm xem ở dạng 3D.
  @State private var held: Medal3DView.Item?

  var body: some View {
    content
      .fullScreenCover(item: $held) { item in
        Medal3DView(item: item)
          .navigationTransition(.zoom(sourceID: item.key, in: medalZoom))
      }
      // nền trang như mọi màn (`Screen` của RN) — thẻ trắng mới nổi lên trên nó
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      // Thiết kế lại 15/10: nền giấy + tiêu đề lớn trong nội dung.
      .mainPage()
      .fullSheet()
      .background { TodayAmbient(accent: nil) }
      .statusBarScrim()
      .navigationTitle(Text(verbatim: ""))
      .navigationBarTitleDisplayMode(.inline)
      .loadTask { if case .loading = book.phase { await book.load() } }
      .refreshable { await book.load() }
      .onChange(of: book.newlyGranted) { _, _ in
        // `enqueueAward` của `useCheckAwards`: chữ theo ngôn ngữ app, khoá để
        // thẻ vẽ ĐÚNG tấm đĩa. Thẻ tự đọc cho VoiceOver.
        for key in book.takeUncelebrated() {
          guard let def = Awards.def(key) else { continue }
          let text = AwardText.text(key, lang: lang)
          services.celebrations.enqueue(
            title: text?.title ?? key, description: text?.desc ?? "", icon: def.icon, tier: def.tier.rawValue,
            awardKey: key)
        }
      }
  }

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      DSLoadingView(message: String(localized: "aw.loading"))
    case .failed:
      DSErrorView(message: String(localized: "aw.loadFailed")) {
        Task { await book.load() }
      }
    case .ready:
      ScrollView {
        VStack(spacing: DS.Spacing.lg) {
          Text(String(localized: "aw.title"))
            .font(.largeTitle.bold())
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
          hero
          if !book.newlyGranted.isEmpty {
            ForEach(book.newlyGranted, id: \.self) { key in
              Label(
                String(localized: "aw.granted \(AwardText.text(key, lang: lang)?.title ?? key)"),
                systemImage: "sparkles"
              )
              .font(DS.TextStyle.footnote.weight(.semibold))
              .foregroundStyle(DS.Color.readinessYellow.swiftUI)
              .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
          ForEach(Awards.Domain.allCases, id: \.self) { domain($0) }
        }
        .padding(DS.Spacing.md)
      }
    }
  }

  // MARK: - Đầu màn

  /// Đầu trang (thiết kế lại 15/10): MỘT vòng — số đã đạt lớn ở giữa, câu "Đã đạt
  /// N / 29" bên cạnh, trên một thẻ (trước: ô huy chương + câu + vòng % rời nhau).
  private var hero: some View {
    let earned = book.earnedCount
    let total = Awards.catalogue.count
    let pct = Awards.percent(earned: earned, total: total)
    return HStack(spacing: DS.Spacing.md) {
      ZStack {
        Circle().stroke(DS.Color.ringTrack.swiftUI.opacity(0.5), lineWidth: 8)
        Circle()
          .trim(from: 0, to: Double(pct) / 100)
          .stroke(
            LinearGradient(
              colors: [MedalDisc.metal(.gold).0, DS.Color.metricOrangeGraphic.swiftUI], startPoint: .topLeading,
              endPoint: .bottomTrailing),
            style: StrokeStyle(lineWidth: 8, lineCap: .round)
          )
          .rotationEffect(.degrees(-90))
        Image(systemName: "medal.fill")
          .font(.system(size: 26))
          .foregroundStyle(MedalDisc.metal(.gold).2)
      }
      .frame(width: 76, height: 76)
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: "\(pct)%")
          .font(.system(size: 30, weight: .bold).monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Text(Self.heroLine(String(localized: "aw.hero \(earned) \(total)"), earned: earned))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Spacer(minLength: 0)
    }
    .padding(DS.Spacing.md)
    .dsCard()
    .accessibilityElement(children: .combine)
  }

  /// "Đã đạt **N** / 29 huy chương" (`heroCountNum`: số đã đạt đậm, màu chữ
  /// chính). Số đã đạt đứng trước tổng trong cả ba ngôn ngữ nên lần xuất hiện
  /// đầu là nó.
  static func heroLine(_ line: String, earned: Int) -> AttributedString {
    var a = AttributedString(line)
    if let r = a.range(of: String(earned)) {
      a[r].font = DS.TextStyle.mono(.footnote).weight(.bold)
      a[r].foregroundColor = DS.Color.foreground.swiftUI
    }
    return a
  }

  // MARK: - Nhóm

  private func domain(_ d: Awards.Domain) -> some View {
    let list = d.awards
    let done = list.filter { book.earned[$0.key] != nil }.count
    // Mọi type trong một nhóm đọc cùng một nguồn — lấy type đầu là đủ.
    let current = Awards.current(d.types[0], book.sources)
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(spacing: DS.Spacing.sm) {
        Image(systemName: MedalDisc.symbol(list.first?.icon ?? "trophy"))
          .font(.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
        // `tierTitle`: 13 đậm, chữ hoa giãn 2, màu chữ chính
        Text(Self.domainName(d))
          .font(DS.TextStyle.footnote.weight(.bold))
          .textCase(.uppercase)
          .tracking(2)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .layoutPriority(1)  // vạch kẻ nhường chỗ: "RÉCORDS PERSONALES" nằm một dòng
        Rectangle().fill(DS.Color.border.swiftUI.opacity(0.4)).frame(height: 1)
        Text(verbatim: "\(done)/\(list.count)")
          .font(DS.TextStyle.mono(.caption2))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize()
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
      CollectionGrid(spacing: 12) {
        ForEach(list) { award in
          MedalCard(award: award, earned: book.earned[award.key], current: current, lang: lang, zoom: medalZoom) { held = $0 }
        }
      }
    }
  }

  static func domainName(_ d: Awards.Domain) -> String {
    switch d {
    case .streak: String(localized: "aw.domain.streak")
    case .workouts: String(localized: "aw.domain.workouts")
    case .pr: String(localized: "aw.domain.pr")
    case .steps: String(localized: "aw.domain.steps")
    case .nutrition: String(localized: "aw.domain.nutrition")
    case .water: String(localized: "aw.domain.water")
    case .sleep: String(localized: "aw.domain.sleep")
    case .body: String(localized: "aw.domain.body")
    }
  }
}

/// Một thẻ huy chương (`MedalCard`).
private struct MedalCard: View {
  let award: Awards.Def
  let earned: EarnedAward?
  let current: Double?
  let lang: AppPreferences.Lang
  let zoom: Namespace.ID
  let onOpen: (Medal3DView.Item) -> Void

  @Environment(\.colorScheme) private var scheme
  private static func day(_ at: EpochMillis) -> String {
    at.date.formatted(.dateTime.day().month(.abbreviated).year().locale(.app))
  }

  var body: some View {
    let text = AwardText.text(award.key, lang: lang)
    let title = text?.title ?? earned?.title ?? ""
    let desc = text?.desc ?? earned?.description ?? ""
    let progress = Awards.progress(award, earned: earned != nil, current: current)
    VStack(spacing: DS.Spacing.sm) {
      Button {
        onOpen(
          .init(
            key: award.key, tier: award.tier, title: title, desc: desc, day: earned?.earnedAt.map { Self.day($0) },
            earned: earned != nil))
      } label: {
        VStack(spacing: DS.Spacing.sm) {
          KoaMedal(award: award, earned: earned != nil)
            // Chiều cao cố định: ảnh có cỡ gốc lớn, để tự do thì nó kéo cả hàng thẻ cao lên mà hình lại bé đi.
            .frame(height: 144)
            .padding(.horizontal, -8)
            .matchedTransitionSource(id: award.key, in: zoom)
          Text(title)
            .font(DS.TextStyle.footnote.weight(.bold))
            .foregroundStyle(earned == nil ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
            .lineLimit(1)
          Text(desc)
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            // Phần dưới (tiến độ, ngày đạt) dồn về đáy thẻ, nên hai thẻ cạnh nhau thẳng hàng dù mô tả một hay hai dòng.
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .overlay(alignment: .topTrailing) {
        Image(systemName: "rotate.3d")
          .font(.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
      .accessibilityHint(Text(String(localized: "aw.3d.open")))
      .accessibilityIdentifier("award.\(award.key)")
      if let progress, let current, let need = award.requirement {
        VStack(spacing: 2) {
          ProgressView(value: Swift.max(0.02, progress))
            .tint(MedalDisc.onSurface(award.tier, dark: scheme == .dark))
          Text(
            verbatim:
              "\(current.formatted(.number.locale(.app))) / \(need.formatted(.number.locale(.app)))"
          )
          .font(DS.TextStyle.footnote.weight(.bold).monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      if let earned {
        HStack {
          if let at = earned.earnedAt {
            Text(verbatim: Self.day(at))
              .font(DS.TextStyle.mono(.caption2))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Spacer()
          let picture = AwardShareImage(
            award: award, title: title, desc: desc, day: earned.earnedAt.map { Self.day($0) })
          ShareLink(
            item: picture, message: Text(verbatim: "\(title) — \(desc)"),
            preview: SharePreview(Text(verbatim: title), image: picture)
          ) {
            Image(systemName: "square.and.arrow.up")
              .font(.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .frame(width: 44, height: 44, alignment: .trailing)
              .contentShape(Rectangle())
          }
          .accessibilityLabel(Text(String(localized: "aw.share.a11y")))
        }
        .padding(.bottom, -10)  // vùng chạm 44 lấn vào đệm đáy thẻ, không để trống thừa
      }
    }
    // `medalCard`: thẻ có mặt trên trang — nền thẻ, viền, bo `radius.lg`, đệm `md`
    .padding(DS.Spacing.md)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .dsCard(radius: 20)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(verbatim: "\(title). \(desc)"))
    .accessibilityValue(Text(a11yValue(progress: progress)))
  }

  private func a11yValue(progress: Double?) -> String {
    if let at = earned?.earnedAt {
      return String(localized: "aw.earnedOn \(at.date.formatted(.dateTime.day().month(.wide).year().locale(.app)))")
    }
    if progress != nil, let current, let need = award.requirement {
      return "\(String(localized: "aw.locked")), \(current.formatted(.number.locale(.app))) / \(need.formatted(.number.locale(.app)))"
    }
    return String(localized: "aw.locked")
  }
}

/// Huy chương thành ẢNH để chia sẻ (22/12; trước chỉ là một dòng chữ): huy chương, tên, ngày đạt, logo. Vẽ lúc bấm chia sẻ, không vẽ sẵn cho 29 thẻ. Luôn nền sáng, để ảnh gửi đi
/// như nhau dù máy đang ở chế độ nào.
struct AwardShareImage: Transferable {
  let award: Awards.Def
  let title: String
  let desc: String
  let day: String?

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .png) { item in try await item.png() }
  }

  @MainActor func png() throws -> Data {
    let renderer = ImageRenderer(
      content: AwardShareCard(picture: self).environment(\.colorScheme, .light).environment(\.locale, Locale.app))
    renderer.scale = 3
    guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
    return data
  }
}

/// 1080 × 1350 ở scale 3, cùng khuôn với `KoaMonthShareCard`. Cỡ chữ cố định có chủ đích: đây là ảnh.
struct AwardShareCard: View {
  let picture: AwardShareImage

  var body: some View {
    VStack(spacing: 10) {
      Spacer(minLength: 0)
      // Koa đứng ngay trên huy chương, nên ảnh chỉ có một Koa.
      KoaMedal(award: picture.award, earned: true)
        .frame(width: 236, height: 236)
        .padding(.bottom, 6)
      Text(verbatim: picture.title)
        .font(.system(size: 32, weight: .bold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .lineLimit(2)
        .minimumScaleFactor(0.7)
      Text(verbatim: picture.desc)
        .font(.system(size: 17))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .lineLimit(2)
      if let day = picture.day {
        Text(verbatim: day)
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Spacer(minLength: 0)
      ShareBrand()
    }
    .multilineTextAlignment(.center)
    .padding(28)
    .frame(width: 360, height: 450)
    .background(DS.Color.background.swiftUI)
  }
}

/// Logo ở chân ảnh chia sẻ. Chỉ logo, không viết tên app (Kiệt 23/12: tên có thể đổi, ảnh đã gửi đi thì không sửa được).
struct ShareBrand: View {
  var body: some View {
    Image("BrandMark").resizable().renderingMode(.template).scaledToFit().frame(height: 28)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .accessibilityHidden(true)
  }
}

/// Màu hạng và biểu tượng nhóm của huy chương. Hình huy chương là `KoaMedal` (22/12).
enum MedalDisc {
  /// `TIER_CONFIG` / `LOCKED`: (color, light, dark).
  static func metal(_ tier: Awards.Tier?) -> (Color, Color, Color) {
    switch tier {
    case .bronze?: (Color(hex: "#c47b3d"), Color(hex: "#e8a86a"), Color(hex: "#7d4a20"))
    case .silver?: (Color(hex: "#c7cad1"), Color(hex: "#f2f4f8"), Color(hex: "#7e828c"))
    case .gold?: (Color(hex: "#ffd93d"), Color(hex: "#fff3ab"), Color(hex: "#b0790a"))
    case .platinum?: (Color(hex: "#b45cff"), Color(hex: "#ddb0ff"), Color(hex: "#6b2fa0"))
    case nil: (Color(hex: "#4a4a55"), Color(hex: "#5c5c68"), Color(hex: "#2a2a31"))
    }
  }

  /// Màu hạng trên nền (`onLight` / `onDark`) — cho thanh tiến độ.
  static func onSurface(_ tier: Awards.Tier, dark: Bool) -> Color {
    switch tier {
    case .bronze: Color(hex: dark ? "#c47b3d" : "#8f4f1f")
    case .silver: Color(hex: dark ? "#c7cad1" : "#7f838d")
    case .gold: Color(hex: dark ? "#ffd93d" : "#a47a00")
    case .platinum: Color(hex: dark ? "#b45cff" : "#6f2da8")
    }
  }

  /// Biểu tượng lucide của danh mục → SF Symbol gần nghĩa nhất.
  static func symbol(_ icon: String) -> String {
    switch icon {
    case "flame": "flame.fill"
    case "calendar-days": "calendar"
    case "calendar-check": "calendar.badge.checkmark"
    case "calendar-range": "calendar.circle.fill"
    case "sunrise": "sunrise.fill"
    case "medal": "medal.fill"
    case "gem": "diamond.fill"
    case "crown": "crown.fill"
    case "dumbbell": "dumbbell.fill"
    case "activity": "waveform.path.ecg"
    case "zap": "bolt.fill"
    case "shield": "shield.fill"
    case "trending-up": "chart.line.uptrend.xyaxis"
    case "trophy": "trophy.fill"
    case "footprints": "figure.walk"
    case "route": "point.topleft.down.to.point.bottomright.curvepath"
    case "mountain": "mountain.2.fill"
    case "utensils": "fork.knife"
    case "salad": "leaf.fill"
    case "chef-hat": "frying.pan.fill"
    case "droplet": "drop.fill"
    case "droplets": "drop.circle.fill"
    case "glass-water": "waterbottle.fill"
    case "moon": "moon.fill"
    case "moon-star": "moon.stars.fill"
    case "bed-double": "bed.double.fill"
    case "scale": "scalemass.fill"
    case "chart-line": "chart.xyaxis.line"
    case "target": "target"
    default: "trophy.fill"
    }
  }
}

/// Tên + mô tả huy chương (`AWARD_TEXT`), chép máy vào `award-text.json`
/// (`apps/ios/tools/award-text/gen.mjs --check`). `nil` khi khoá lạ — màn dùng
/// chữ đã lưu trong hàng (`awardText(key, lang, fallback)`).
enum AwardText {
  struct Entry: Decodable, Sendable {
    let title: [String: String]
    let desc: [String: String]
  }

  private struct File: Decodable {
    let awards: [String: Entry]
  }

  static let all: [String: Entry] = {
    guard let url = Bundle.main.url(forResource: "award-text", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let file = try? JSONDecoder().decode(File.self, from: data)
    else { return [:] }
    return file.awards
  }()

  static func text(_ key: String, lang: AppPreferences.Lang) -> (title: String, desc: String)? {
    guard let e = all[key], let t = e.title[lang.rawValue], let d = e.desc[lang.rawValue] else { return nil }
    return (t, d)
  }

  /// Tiếng Anh — giá trị lịch sử ghi vào hàng `awards` (RN: `text.title.en`).
  static func english(_ key: String) -> (title: String, description: String) {
    (all[key]?.title["en"] ?? key, all[key]?.desc["en"] ?? "")
  }
}

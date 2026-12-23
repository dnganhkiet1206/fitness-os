import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Các khối của trang tổng kết, dùng chung cho tháng (`KoaMonthView`) và năm (`KoaYearView`). 23/12: trước đó hai
/// trang chép nhau từng khối, dòng "Bữa / Nước / Ngủ" nằm trơ ngoài thẻ.
@MainActor enum RecapParts {
  /// Màu của Tập luyện: buổi tập và mốc lớn.
  static let tint = DS.Color.metricRose.swiftUI

  struct Tile: Identifiable {
    let value: String
    let label: String
    var id: String { label }
  }

  /// Chỉ những gì có: ô "0 kỷ lục" đọc như chưa đạt (mock 13/11 chỉ hiện số khác 0).
  static func tiles(records: Int, fullWeeks: Int, rankUp: Int?, tierUp: Int?) -> [Tile] {
    let lang = AppPreferences.Lang(rawValue: AppServices.appLang) ?? .vi
    var tiles: [Tile] = []
    if records > 0 { tiles.append(Tile(value: "\(records)", label: String(localized: "month.stat.records"))) }
    if fullWeeks > 0 { tiles.append(Tile(value: "\(fullWeeks)", label: String(localized: "month.stat.fullweeks"))) }
    if let rankUp {
      let name = MascotRules.ranks[min(rankUp, MascotRules.ranks.count - 1)].name(lang)
      tiles.append(Tile(value: name, label: String(localized: "month.stat.rank")))
    } else if let tierUp {
      let t = KoaGains.tier(step: tierUp)
      tiles.append(Tile(value: KoaTierText.name(rank: t.rank, tier: t.tier, lang: lang), label: String(localized: "month.stat.tier")))
    }
    return tiles
  }
}

/// Lưới số của trang tổng kết: một ô thì rộng cả hàng, không để trống nửa bên.
struct RecapTiles: View {
  let tiles: [RecapParts.Tile]

  var body: some View {
    if !tiles.isEmpty {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.sm), count: tiles.count == 1 ? 1 : 2),
        spacing: DS.Spacing.sm
      ) {
        ForEach(tiles) { tile in
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: tile.value)
              .font(DS.TextStyle.title.monospacedDigit())
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .lineLimit(1)
              .minimumScaleFactor(0.6)
            Text(verbatim: tile.label)
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(DS.Spacing.md)
          .todayCard()
          .accessibilityElement(children: .combine)
        }
      }
    }
  }
}

/// Số ngày có ghi, kèm bữa / nước / giấc ngủ trong cùng thẻ.
struct RecapLogged: View {
  let logged: Int
  let meals: Int
  let water: Int
  let sleep: Int

  var body: some View {
    if logged > 0 {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: "\(logged)")
            .font(DS.TextStyle.title.monospacedDigit())
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Text("month.stat.logged")
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        // Chữ lớn: ba số không vừa một hàng thì xếp dọc, không cắt chữ.
        ViewThatFits(in: .horizontal) {
          HStack(spacing: DS.Spacing.md) { split }
          VStack(alignment: .leading, spacing: 4) { split }
        }
        .font(DS.TextStyle.footnote.monospacedDigit())
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(DS.Spacing.md)
      .todayCard()
      .accessibilityElement(children: .combine)
    }
  }

  @ViewBuilder private var split: some View {
    part(DS.Color.metricOrangeGraphic.swiftUI, String(localized: "logrhythm.meals \(meals)"))
    part(DS.Color.metricCyan.swiftUI, String(localized: "logrhythm.water \(water)"))
    part(DS.Color.metricPurple.swiftUI, String(localized: "logrhythm.sleep \(sleep)"))
  }

  private func part(_ color: Color, _ text: String) -> some View {
    HStack(spacing: 5) {
      Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
      Text(verbatim: text)
    }
  }
}

/// Bảy cột "ngày hay tập", ngày quen tô màu Tập luyện.
struct RecapWeekdays: View {
  let counts: [Int]
  let usual: Set<Int>

  var body: some View {
    let top = counts.max() ?? 0
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("month.weekdays")
        .font(DS.TextStyle.caption.weight(.semibold))
        .textCase(.uppercase)
        .tracking(0.8)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      HStack(alignment: .bottom, spacing: 6) {
        ForEach(0..<7, id: \.self) { i in
          VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 4)
              .fill(usual.contains(i) ? RecapParts.tint : DS.Color.mutedForeground.swiftUI.opacity(counts[i] > 0 ? 0.45 : 0.15))
              .frame(height: top > 0 ? max(4, CGFloat(counts[i]) / CGFloat(top) * 56) : 4)
            Text(verbatim: KoaMonthText.weekday(i, short: true))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .frame(maxWidth: .infinity)
        }
      }
      .frame(minHeight: 80, alignment: .bottom)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        Text(verbatim: (0..<7).filter { counts[$0] > 0 }.map { "\(KoaMonthText.weekday($0)) \(counts[$0])" }.joined(separator: ", ")))
    }
    .padding(DS.Spacing.md)
    .todayCard()
  }
}

/// Các mốc nổi bật. Lõi chọn mốc quan trọng nhất; bày ra theo ngày (22/12: ngày từng nhảy lộn 15, 9, 17).
struct RecapHighlights: View {
  let moments: [KoaJourney.Moment]
  /// Tên bài lập kỷ lục theo ngày; chưa có thì dùng câu chung.
  let recordName: (LocalDate) -> String?
  /// Khung icon co theo cỡ chữ cùng icon (KOA-T45: khung 22 pt cố định thì icon to đè chữ).
  @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 22

  var body: some View {
    let lang = AppPreferences.Lang(rawValue: AppServices.appLang) ?? .vi
    VStack(alignment: .leading, spacing: 0) {
      ForEach(moments.sorted { $0.date < $1.date }) { m in
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
          Image(systemName: KoaMomentsStore.symbol(m.kind))
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(m.major ? RecapParts.tint : DS.Color.mutedForeground.swiftUI)
            .frame(width: iconWidth)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: line(m, lang: lang))
              .font(DS.TextStyle.body)
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
            Text(m.date.calendarDate, format: .dateTime.day().month(.abbreviated).locale(.app))
              .font(DS.TextStyle.caption.monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
      }
    }
    .padding(.vertical, DS.Spacing.xs)
    .todayCard()
  }

  private func line(_ m: KoaJourney.Moment, lang: AppPreferences.Lang) -> String {
    if m.kind == .record, let name = recordName(m.date) { return String(localized: "month.record \(name)") }
    return KoaMomentsStore.line(m, lang: lang)
  }
}

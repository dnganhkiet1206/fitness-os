import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// The bar at the bottom of Koa's room: today's quests on top, four one-tap shortcuts below.
///
/// Thanh dưới phòng Koa (Kiệt 23/12: thiết kế lại phòng). Trước đây Phòng thay đồ và Huy chương nằm cuối một bảng phải
/// kéo lên rồi cuộn; nay cách một chạm.
struct KoaRoomDock<Shortcuts: View>: View {
  let segments: [(on: Bool, color: Color)]
  let done: Int
  let total: Int
  /// Việc kế tiếp và số xu của nó; `nil` khi đã xong hết.
  let next: (title: String, coins: Int)?
  let open: () -> Void
  @ViewBuilder let shortcuts: Shortcuts
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(spacing: 0) {
      Button(action: open) {
        HStack(spacing: 12) {
          EnergyRing(segments: segments, lineWidth: 5, gap: 22, track: DS.Color.foreground.swiftUI.opacity(0.2))
            .frame(width: 42, height: 42)
            .overlay {
              if total > 0, done >= total {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(DS.Color.readinessGreen.swiftUI)
              }
            }
          VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "mr.panel.open \(done) \(total)"))
              .font(DS.TextStyle.headline)
              .foregroundStyle(DS.Color.foreground.swiftUI)
            // cỡ chữ trợ năng: gợi ý một dòng bị cụt và thanh che mất chân Koa; tấm nhiệm vụ có đủ
            if !typeSize.isAccessibilitySize {
              detail
                .font(DS.TextStyle.footnote)
                .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.72))
                .lineLimit(1)
            }
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.up")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.72))
            .accessibilityHidden(true)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle(scale: 0.985))
      .accessibilityIdentifier("koa.room.panel")
      Rectangle()
        .fill(DS.Color.foreground.swiftUI.opacity(0.1))
        .frame(height: 0.5)
        .padding(.horizontal, DS.Spacing.md)
      HStack(alignment: .top, spacing: 0) { shortcuts }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
    }
    .modifier(KoaRoomGlass(radius: 30))
  }

  /// Tên việc dài thì cắt tên, không cắt số xu.
  @ViewBuilder private var detail: some View {
    if let next {
      HStack(spacing: 6) {
        Text(verbatim: next.title)
        Text(verbatim: "+\(next.coins)").foregroundStyle(DS.Color.readinessYellow.swiftUI).bold().fixedSize()
      }
    } else {
      Text("mr.dock.done")
    }
  }
}

/// One shortcut of the dock: symbol over a short name.
struct KoaRoomShortcut: View {
  let symbol: String
  let title: String
  var tint = DS.Color.foreground.swiftUI
  /// Chấm báo có gì mới để xem.
  var fresh = false

  var body: some View {
    VStack(spacing: 4) {
      Image(systemName: symbol)
        .font(.system(size: 19, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 44, height: 28)
        .overlay(alignment: .topTrailing) {
          if fresh { Circle().fill(DS.Color.primary.swiftUI).frame(width: 8, height: 8).offset(x: -4, y: 0) }
        }
      Text(verbatim: title)
        .font(.system(.caption2, weight: .semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.86))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
    .frame(maxWidth: .infinity, minHeight: 50)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    // Bốn tên cùng một cỡ và không tên nào bị cắt ("Huy chươ…"); cỡ chữ trợ năng thì chạm giữ để xem tên thật to.
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .accessibilityShowsLargeContentViewer {
      Image(systemName: symbol)
      Text(verbatim: title)
    }
  }
}

/// The folded bottom bar: quests done today, one tap (or a swipe up) brings the full bar back.
///
/// Thanh dưới lúc đã thu gọn, chừa chỗ cho căn phòng.
struct KoaRoomPill: View {
  let segments: [(on: Bool, color: Color)]
  let done: Int
  let total: Int
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(spacing: 10) {
        EnergyRing(segments: segments, lineWidth: 3.5, gap: 26, track: DS.Color.foreground.swiftUI.opacity(0.2))
          .frame(width: 26, height: 26)
        Text(String(localized: "mr.panel.open \(done) \(total)"))
          .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
        Image(systemName: "chevron.up")
          .font(.system(size: 12, weight: .bold))
          .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.72))
          .accessibilityHidden(true)
      }
      .padding(.horizontal, DS.Spacing.md)
      .frame(minHeight: 48)
      .contentShape(Capsule())
    }
    .buttonStyle(TodayPressStyle())
    .modifier(KoaRoomGlass(radius: 24))
    .accessibilityIdentifier("koa.room.pill")
  }
}

/// The room's own top row: back on the left, the page's items on the right, in the same glass as the bottom bar. It does
/// not depend on the system navigation bar, so the way out is always there.
///
/// Hàng nút trên cùng của phòng Koa và phòng thay đồ.
struct KoaRoomTopBar<Items: View>: View {
  @ViewBuilder let items: Items
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    HStack(spacing: 0) {
      Button { dismiss() } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 17, weight: .semibold))
          .frame(width: 44, height: 44)
          .contentShape(Circle())
      }
      .buttonStyle(TodayPressStyle())
      .modifier(KoaRoomGlass(radius: 22))
      .accessibilityLabel(Text("common.back"))
      .accessibilityIdentifier("koa.room.back")
      Spacer(minLength: DS.Spacing.sm)
      HStack(spacing: 2) { items }
        .frame(minHeight: 44)
        // thu gọn: biểu tượng trượt vào sau mép thanh, không bay ra ngoài nền
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .modifier(KoaRoomGlass(radius: 22))
    }
    .foregroundStyle(DS.Color.foreground.swiftUI)
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 5)
    // thanh điều hướng hệ thống cũng không lớn theo chữ trợ năng
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
  }
}

/// System glass over a base in the app's own light or dark colour, so words stay readable whatever the hour in the room.
///
/// Kính hệ thống trên một lớp nền theo giao diện app: phòng sáng hay tối thì chữ vẫn rõ (Kiệt 23/12).
struct KoaRoomGlass: ViewModifier {
  let radius: CGFloat

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    if #available(iOS 26, *) {
      // kính nằm SAU nội dung: kính nhỏ tự đổi mọi thứ bên trong nó sang tối khi cảnh phía sau tối, kính to thì không,
      // nên đêm mà app để sáng thì nút đen, thanh dưới trắng (Kiệt 24/12)
      content.background {
        shape.fill(DS.Color.background.swiftUI.opacity(0.92))
          .background { Color.clear.glassEffect(.regular, in: shape) }
      }
    } else {
      content.background(.regularMaterial, in: shape)
    }
  }
}

/// Koa needs a hand (something broke, the room is dusty): one short line above the dock that opens the quest sheet,
/// where the full card is.
///
/// `compact`: chỉ còn biểu tượng trong một nút tròn, đứng cạnh viên nhiệm vụ khi thanh dưới đã gập; VoiceOver vẫn đọc đủ câu.
struct KoaRoomAlert: View {
  let symbol: String
  let text: String
  var compact = false
  let open: () -> Void

  var body: some View {
    if compact {
      Button(action: open) {
        Image(systemName: symbol)
          .font(.system(size: 16, weight: .bold))
          .foregroundStyle(DS.Color.readinessYellowGraphic.swiftUI)
          .frame(width: 48, height: 48)
          .contentShape(Circle())
      }
      .buttonStyle(TodayPressStyle())
      .modifier(KoaRoomGlass(radius: 24))
      .accessibilityLabel(Text(verbatim: text))
      .accessibilityIdentifier("koa.room.alert")
    } else {
      full
    }
  }

  private var full: some View {
    Button(action: open) {
      HStack(spacing: 8) {
        Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(DS.Color.readinessYellowGraphic.swiftUI)
        Text(verbatim: text).font(DS.TextStyle.footnote.weight(.semibold)).foregroundStyle(DS.Color.foreground.swiftUI).lineLimit(1)
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .padding(.horizontal, DS.Spacing.md)
      .frame(minHeight: 44)
      .contentShape(Capsule())
    }
    .buttonStyle(TodayPressStyle())
    .modifier(KoaRoomGlass(radius: 22))
  }
}

/// A quest in the sheet: what it is, what it pays, and the way to do it right here.
struct KoaQuestRow: View {
  let row: MascotRoomView.QuestRow
  /// Mở chỗ làm việc này; `nil` = không có chỗ nào để mở.
  var act: (() -> Void)?

  var body: some View {
    if let act, !row.claimed, !row.done {
      Button(action: act) { label }
        .buttonStyle(TodayPressStyle(scale: 0.985))
        .accessibilityIdentifier("koa.quest.\(row.id)")
    } else {
      label
    }
  }

  private var label: some View {
    HStack(spacing: 12) {
      Image(systemName: row.symbol)
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(row.claimed ? DS.Color.mutedForeground.swiftUI : row.tint)
        .frame(width: 40, height: 40)
        .background(row.tint.opacity(row.claimed ? 0.06 : 0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: row.title)
          .font(DS.TextStyle.body.weight(.medium))
          .foregroundStyle(row.claimed ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        if let hint = row.hint, !row.claimed {
          Text(verbatim: hint)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        reward
      }
      Spacer(minLength: 0)
      trailing
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .frame(minHeight: 60)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  private var reward: some View {
    HStack(spacing: 4) {
      Image(systemName: "circle.circle.fill").font(.system(size: 11))
        .foregroundStyle(DS.Color.readinessYellowGraphic.swiftUI)
        .accessibilityHidden(true)
      Text(verbatim: "+\(row.coins)").foregroundStyle(DS.Color.readinessYellow.swiftUI)
      if let gains = row.gains {
        Text(String(localized: "mr.q.gains \(gains)")).foregroundStyle(DS.Color.readinessGreen.swiftUI)
      }
    }
    .font(DS.TextStyle.caption.weight(.bold).monospacedDigit())
    .opacity(row.claimed ? 0.55 : 1)
  }

  @ViewBuilder private var trailing: some View {
    if row.claimed {
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: 22))
        .foregroundStyle(DS.Color.readinessGreen.swiftUI)
        .accessibilityLabel(Text("mr.claimed"))
    } else if row.done {
      ProgressView().controlSize(.small).accessibilityLabel(Text("mr.quest.collecting"))
    } else if act != nil {
      Image(systemName: "chevron.right")
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityLabel(Text("mr.quest.notDone"))
    } else {
      Circle().strokeBorder(DS.Color.mutedForeground.swiftUI.opacity(0.45), lineWidth: 1.6).frame(width: 20, height: 20)
        .accessibilityLabel(Text("mr.quest.notDone"))
    }
  }
}

/// The piece the person is saving coins for, at the top of the quest list: quests pay coins, this is what they add up to.
///
/// Món đang để dành: hình, tên, thanh xu và còn thiếu bao nhiêu. Chạm thì mở phòng thay đồ, Koa thử sẵn món ấy.
struct KoaGoalCard: View {
  let goal: KoaCloset.Goal
  let lang: AppPreferences.Lang
  let open: () -> Void

  var body: some View {
    let left = goal.left.formatted(.number.locale(.app))
    Button(action: open) {
      HStack(spacing: DS.Spacing.md) {
        ShopThumb(item: goal.item)
          .frame(width: 60, height: 60)
          .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        VStack(alignment: .leading, spacing: 7) {
          Text(verbatim: goal.item.name(lang))
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(1)
          GeometryReader { g in
            ZStack(alignment: .leading) {
              Capsule().fill(DS.Color.foreground.swiftUI.opacity(0.12))
              Capsule().fill(DS.Color.readinessYellowGraphic.swiftUI).frame(width: max(6, g.size.width * goal.fraction))
            }
          }
          .frame(height: 6)
          Text(goal.reached ? String(localized: "wd.goal.ready") : String(localized: "wd.goal.left \(left)"))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        Image(systemName: "chevron.right")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
      .padding(DS.Spacing.md)
      .dsCard(radius: 20)
      .contentShape(RoundedRectangle(cornerRadius: 20))
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("koa.goal")
  }
}

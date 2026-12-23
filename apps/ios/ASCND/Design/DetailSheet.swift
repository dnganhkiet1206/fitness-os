import ASCNDDesignSystem
import SwiftUI

/// Bảng nổi chi tiết dùng chung (Kiệt 11/12: "thẻ pop up làm lại cho dễ nhìn dễ đọc dễ bấm, các thẻ
/// tương tự dùng chung kiểu"). Thẻ trên trang chỉ tóm tắt; chạm thì mở bảng này:
///
/// - Đầu bảng: biểu tượng, tên lớn, nhãn phụ, nút đóng 44pt.
/// - Tổng: một số lớn + đơn vị, dưới là các ô số phụ (vd. đạm / tinh bột / béo).
/// - Nội dung: danh sách hàng `DetailSheet.Row` (≥ 56pt, chạm cả hàng), có tiêu đề nhỏ.
/// - Hàng việc ghim ở đáy (luôn với tới bằng ngón cái), mỗi nút 50pt chia đều.
struct DetailSheet<Icon: View, Tag: View, Content: View>: View {
  typealias Stat = DetailSheetStat
  typealias Action = DetailSheetAction

  let title: String
  var subtitle: String? = nil
  /// Số tổng lớn (vd. "720") và đơn vị ("kcal"); `nil` = không có khối tổng.
  var total: (value: String, unit: String)? = nil
  var stats: [Stat] = []
  /// Tiêu đề nhỏ trên danh sách (vd. "Món").
  var sectionTitle: String? = nil
  var actions: [Action] = []
  let close: () -> Void
  @ViewBuilder let icon: Icon
  @ViewBuilder let tag: Tag
  @ViewBuilder let content: Content
  /// Chiều cao nội dung và hàng nút đã đo; 0 = chưa đo.
  @State private var tall: CGFloat = 0
  @State private var bar: CGFloat = 0
  @Environment(\.dynamicTypeSize) private var typeSize

  /// As tall as its content while that is under about two thirds of a phone; longer lists open half way and can be
  /// pulled up.
  ///
  /// Bữa một món mở tấm nửa màn thì trống nửa dưới (23/12): cao vừa nội dung, danh sách dài mới mở nửa màn rồi kéo.
  private var heights: Set<PresentationDetent> {
    let need = tall + bar
    guard tall > 0, need < 560, !typeSize.isAccessibilitySize else { return [.medium, .large] }
    return [.height(need)]
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.lg) {
        header
        if let total { summary(total) }
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
          if let sectionTitle {
            Text(verbatim: sectionTitle)
              .font(DS.TextStyle.footnote.weight(.semibold))
              .textCase(.uppercase)
              .tracking(0.6)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .padding(.horizontal, 4)
              .accessibilityAddTraits(.isHeader)
          }
          VStack(spacing: 0) { content }
            .background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
        }
      }
      .padding(.horizontal, DS.Spacing.lg)
      .padding(.top, DS.Spacing.lg)
      .padding(.bottom, DS.Spacing.md)
      .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { tall = $0 }
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if !actions.isEmpty { actionBar.onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { bar = $0 } }
    }
    .presentationDetents(heights)
    // Màn rộng: cao vừa nội dung (một bữa một món mà mở tấm 900 điểm thì trống hai phần ba).
    .shortSheet(width: SheetSize.full.width)
    .presentationDragIndicator(.visible)
    .presentationBackground(DS.Color.background.swiftUI)
  }

  private var header: some View {
    HStack(alignment: .center, spacing: 12) {
      icon
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(verbatim: title)
            .font(DS.TextStyle.title2)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
          tag
        }
        if let subtitle {
          Text(verbatim: subtitle)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      Spacer(minLength: 0)
      Button(action: close) {
        Image(systemName: "xmark")
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 32, height: 32)
          .background(DS.Color.foreground.swiftUI.opacity(0.08), in: Circle())
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "common.close")))
    }
  }

  private func summary(_ total: (value: String, unit: String)) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(verbatim: total.value)
          .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .contentTransition(.numericText())
        Text(verbatim: total.unit)
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .accessibilityElement(children: .combine)
      if !stats.isEmpty {
        HStack(spacing: DS.Spacing.sm) {
          ForEach(stats) { s in
            VStack(alignment: .leading, spacing: 4) {
              HStack(spacing: 5) {
                Circle().fill(s.tint).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(verbatim: s.label)
                  .font(DS.TextStyle.caption.weight(.semibold))
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                  .lineLimit(1)
                  .minimumScaleFactor(0.8)
              }
              Text(verbatim: s.value)
                .font(.system(size: 20, weight: .bold).monospacedDigit())
                .foregroundStyle(DS.Color.foreground.swiftUI)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
            .accessibilityElement(children: .combine)
          }
        }
      }
    }
  }

  private var actionBar: some View {
    HStack(spacing: DS.Spacing.sm) {
      ForEach(actions) { a in
        let tint = a.destructive ? DS.Color.destructive.swiftUI : DS.Color.primary.swiftUI
        Button(action: a.run) {
          Label(a.title, systemImage: a.symbol)
            .font(DS.TextStyle.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(TodayPressStyle(scale: 0.97))
        .disabled(a.disabled)
        .opacity(a.disabled ? 0.5 : 1)
        .accessibilityLabel(Text(verbatim: a.a11y ?? a.title))
      }
    }
    .padding(.horizontal, DS.Spacing.lg)
    .padding(.top, DS.Spacing.sm)
    .barBottomRoom()
    .background(DS.Color.background.swiftUI)
  }
}

extension DetailSheet where Tag == EmptyView {
  init(
    title: String, subtitle: String? = nil, total: (value: String, unit: String)? = nil, stats: [Stat] = [],
    sectionTitle: String? = nil, actions: [Action] = [], close: @escaping () -> Void,
    @ViewBuilder icon: () -> Icon, @ViewBuilder content: () -> Content
  ) {
    self.init(
      title: title, subtitle: subtitle, total: total, stats: stats, sectionTitle: sectionTitle, actions: actions,
      close: close, icon: icon, tag: { EmptyView() }, content: content)
  }
}

/// Một ô số phụ dưới tổng của `DetailSheet` (vd. "Đạm 30 g").
struct DetailSheetStat: Identifiable {
  let label: String
  let value: String
  let tint: Color
  var id: String { label }
}

/// Một nút của hàng việc ghim ở đáy `DetailSheet`.
struct DetailSheetAction: Identifiable {
  let title: String
  let symbol: String
  var destructive = false
  /// Tên đầy đủ cho VoiceOver khi nhãn hiện ngắn.
  var a11y: String? = nil
  var disabled = false
  let run: () -> Void
  var id: String { title + symbol }
}

/// Một hàng của danh sách trong `DetailSheet`: tên đậm, dòng phụ, số bên phải; chạm cả hàng để làm
/// việc chính (vd. sửa khẩu phần), nút phụ tròn bên phải (vd. xoá). Cao ≥ 56pt.
struct DetailSheetRow: View {
  let title: String
  var badge: String? = nil
  var subtitle: String? = nil
  var value: String? = nil
  /// Việc chính khi chạm hàng; `nil` = hàng chỉ để đọc.
  var tap: (() -> Void)? = nil
  var tapA11y: String? = nil
  /// Nút phụ tròn (biểu tượng, nhãn VoiceOver, việc).
  var trailing: (symbol: String, a11y: String, run: () -> Void)? = nil
  /// Hàng đang chờ đồng bộ: thay nút bằng dấu chờ, không chạm được.
  var pendingA11y: String? = nil
  var disabled = false

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      Button { tap?() } label: {
        HStack(spacing: DS.Spacing.sm) {
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text(verbatim: title)
                .font(DS.TextStyle.body.weight(.semibold))
                .foregroundStyle(DS.Color.foreground.swiftUI)
                .lineLimit(2)
              if let badge {
                Text(verbatim: badge)
                  .font(DS.TextStyle.caption.weight(.semibold).monospacedDigit())
                  .foregroundStyle(DS.Color.foreground.swiftUI)
                  .padding(.horizontal, 6).padding(.vertical, 1)
                  .background(DS.Color.foreground.swiftUI.opacity(0.08), in: Capsule())
              }
            }
            if let subtitle {
              Text(verbatim: subtitle)
                .font(DS.TextStyle.footnote.monospacedDigit())
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          if let value {
            Text(verbatim: value)
              .font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
              .foregroundStyle(DS.Color.foreground.swiftUI)
          }
          if tap != nil, pendingA11y == nil {
            Image(systemName: "chevron.right")
              .font(.footnote.weight(.semibold))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.7))
              .accessibilityHidden(true)
          }
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle(scale: 0.98))
      .disabled(tap == nil || pendingA11y != nil || disabled)
      .accessibilityElement(children: .combine)
      .accessibilityHint(tapA11y.map { Text(verbatim: $0) } ?? Text(verbatim: ""))
      if let pendingA11y {
        Image(systemName: "arrow.triangle.2.circlepath")
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 44, height: 44)
          .accessibilityLabel(Text(verbatim: pendingA11y))
      } else if let trailing {
        Button(action: trailing.run) {
          Image(systemName: trailing.symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(DS.Color.destructive.swiftUI)
            .frame(width: 36, height: 36)
            .background(DS.Color.destructive.swiftUI.opacity(0.1), in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(TodayPressStyle(scale: 0.9))
        .disabled(disabled)
        .accessibilityLabel(Text(verbatim: trailing.a11y))
      }
    }
    .padding(.leading, DS.Spacing.md)
    .padding(.trailing, DS.Spacing.sm)
  }
}

import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// MỘT dải ngày cho Tập luyện, Dinh dưỡng và Nhật ký bữa ăn (Kiệt duyệt mock "Thống nhất giao diện,
/// đợt 2", 13/11, https://claude.ai/artifact/6Lvitx1r1uzrKk75YNnDnc). Trước đây ba kiểu: vòng tròn
/// T2→CN (Tập luyện), ô số bảy ngày lùi (Dinh dưỡng), ô tô đậm nhạt theo calo (Nhật ký).
///
/// Luật chung: tuần Thứ Hai → Chủ nhật, có số ngày; ngày đang xem tô đặc màu của tab, hôm nay (khi
/// không đang xem) có vòng màu tab; chấm dưới số nói trạng thái ngày; ngày sau hôm nay mờ, không chạm.
struct WeekDay: Hashable, Identifiable {
  let date: LocalDate
  let mark: Mark
  var id: LocalDate { date }

  /// Chấm dưới số ngày.
  enum Mark: Hashable {
    /// Đã tập / đã ghi: chấm đặc màu tab.
    case done
    /// Có buổi chưa tập: vòng màu tab.
    case planned
    /// Có buổi mà đã qua: vòng nét đứt mờ.
    case missed
    /// Ngày nghỉ: gạch ngắn mờ.
    case rest
    case none
  }

  /// Dải nói về việc gì: cùng một bộ dấu, nhưng VoiceOver phải đọc "Đã tập" ở Tập luyện và "Đã ghi bữa" ở bữa ăn (23/12).
  enum Kind { case training, meals }

  /// Bảy ngày (T2 → CN) của tuần chứa `today`.
  static func week(of today: LocalDate) -> [LocalDate] { WeekPlanning.weekDates(today: today, offset: 0) }

  /// Cả tuần trong một câu cho VoiceOver, gộp theo trạng thái: "Đã xong: Thứ Hai. Có kế hoạch: Thứ Ba, Thứ Tư".
  /// Dùng khi cả dải là MỘT nút: gộp tự động đọc hết bảy ngày rồi mới tới bảy trạng thái (22/12).
  static func spoken(_ days: [WeekDay], of kind: Kind = .training) -> String {
    [Mark.done, .missed, .planned, .rest].compactMap { mark in
      let names = days.filter { $0.mark == mark }.map {
        $0.date.calendarDate.formatted(Date.FormatStyle().weekday(.wide).locale(.app))
      }
      return names.isEmpty ? nil : "\(mark.name(kind)): \(names.joined(separator: ", "))"
    }.joined(separator: ". ")
  }
}

extension WeekDay.Mark {
  func name(_ kind: WeekDay.Kind) -> String {
    switch (self, kind) {
    case (.done, .training): String(localized: "week.mark.done")
    case (.planned, .training): String(localized: "week.mark.planned")
    case (.missed, .training): String(localized: "week.mark.missed")
    case (.done, .meals): String(localized: "week.meal.done")
    case (.planned, .meals): String(localized: "week.meal.planned")
    case (.missed, .meals): String(localized: "week.meal.missed")
    case (.rest, _): String(localized: "week.mark.rest")
    case (.none, _): ""
    }
  }
}

struct WeekDayStrip<Cell: View>: View {
  typealias Day = WeekDay
  let days: [Day]
  let today: LocalDate
  /// Ngày đang xem (tô đặc). `nil` = không có ngày nào đang xem.
  let selected: LocalDate?
  let accent: Color
  /// Bọc mỗi ô (nút / liên kết). Ô sau hôm nay luôn không chạm.
  @ViewBuilder let wrap: (Day, WeekDayCell) -> Cell

  var body: some View {
    HStack(spacing: 2) {
      ForEach(days) { d in
        let cell = WeekDayCell(
          day: d, isToday: d.date == today, isSelected: d.date == selected, isFuture: d.date > today, accent: accent)
        Group {
          if d.date > today { cell } else { wrap(d, cell) }
        }
        .frame(maxWidth: .infinity)
      }
    }
  }
}

extension WeekDayStrip where Cell == WeekDayCell {
  /// Dải chỉ để xem (không chạm từng ô).
  init(days: [Day], today: LocalDate, selected: LocalDate?, accent: Color) {
    self.init(days: days, today: today, selected: selected, accent: accent) { _, cell in cell }
  }
}

/// Một ô: tên thứ, số ngày trong vòng tròn, chấm trạng thái.
struct WeekDayCell: View {
  let day: WeekDay
  let isToday: Bool
  let isSelected: Bool
  let isFuture: Bool
  let accent: Color
  @ScaledMetric(relativeTo: .body) private var scaledCircle: CGFloat = 32
  /// Vòng số ngày giãn theo cỡ chữ tới 44 pt: bảy vòng to hơn nữa (AX3 ~74 pt) rộng hơn màn hình và kéo cả
  /// trang tràn ngang, mép trái bị cắt (soát AX3 20/11). Số bên trong tự thu nhỏ (`minimumScaleFactor`).
  private var circle: CGFloat { min(scaledCircle, 44) }
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Dấu kiểu Kế hoạch tuần (`PlanDayMark`) thay cho chấm — trang Tập luyện (Kiệt 28/11:
  /// "sửa lại cho giống nhau", chọn bộ dấu của Kế hoạch tuần). Dinh dưỡng giữ chấm.
  @Environment(\.weekDayPlanMarks) private var planMarks
  @Environment(\.weekDayKind) private var kind

  var body: some View {
    VStack(spacing: 4) {
      Text(verbatim: weekday)
        .font(DS.TextStyle.caption.weight(isToday ? .semibold : .regular))
        .foregroundStyle(isToday ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
      Text(verbatim: "\(day.date.day)")
        .font(DS.TextStyle.number(15, .body).weight(.semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .padding(.horizontal, 2)
        .foregroundStyle(numberColor)
        .frame(width: circle, height: circle)
        .background {
          if isSelected {
            Circle().fill(accent)
          } else if isToday {
            Circle().strokeBorder(accent, lineWidth: 1.5)
          }
        }
      markView.frame(height: planMarks ? 13 : 6)
    }
    .padding(.vertical, 4)
    .frame(minHeight: 44)
    .contentShape(Rectangle())
    .opacity(isFuture ? 0.4 : 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: day.date.calendarDate.formatted(
      Date.FormatStyle().weekday(.wide).day().month(.wide).locale(.app))))
    .accessibilityValue(Text(verbatim: day.mark.name(kind)))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  /// "T2"…"CN", cùng chữ với Kế hoạch tuần và Tổng kết tuần (trước 23/12 là "Thứ 2").
  private var weekday: String {
    let style = Date.FormatStyle().weekday(typeSize.isAccessibilitySize ? .narrow : .short).locale(.app)
    return day.date.calendarDate.formatted(style)
  }

  private var numberColor: Color {
    if isSelected { return DS.Color.background.swiftUI }
    return isToday ? DS.Color.foreground.swiftUI : DS.Color.foreground.swiftUI.opacity(0.85)
  }

  @ViewBuilder private var markView: some View {
    if planMarks, let status = planStatus {
      PlanDayMark(status: status, tint: accent, muted: DS.Color.mutedForeground.swiftUI)
    } else {
      dotMark
    }
  }

  /// `WeekDay.Mark` → trạng thái của Kế hoạch tuần; `.none` không có dấu.
  private var planStatus: DayStatus? {
    switch day.mark {
    case .done: .done
    case .planned: .todo
    case .missed: .missed
    case .rest: .rest
    case .none: nil
    }
  }

  @ViewBuilder private var dotMark: some View {
    switch day.mark {
    case .done: Circle().fill(accent).frame(width: 6, height: 6)
    case .planned: Circle().strokeBorder(accent, lineWidth: 1.2).frame(width: 6, height: 6)
    case .missed:
      Circle().strokeBorder(accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [1.5, 1.5]))
        .frame(width: 6, height: 6)
    case .rest: Capsule().fill(DS.Color.mutedForeground.swiftUI.opacity(0.5)).frame(width: 7, height: 2)
    case .none: Color.clear.frame(width: 6, height: 6)
    }
  }
}

extension EnvironmentValues {
  /// `WeekDayCell` vẽ dấu kiểu Kế hoạch tuần (`PlanDayMark`) thay cho chấm.
  @Entry var weekDayPlanMarks = false
  /// Dải ngày nói về buổi tập hay bữa ăn, để VoiceOver đọc đúng chữ.
  @Entry var weekDayKind = WeekDay.Kind.training
}

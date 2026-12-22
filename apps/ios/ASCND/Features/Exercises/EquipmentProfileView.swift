import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Profile thiết bị (WRK-04): chip lọc một chạm + dòng giải thích bài bị ẩn +
/// sheet khai thiết bị, dùng chung ở thư viện, builder và sheet thêm bài.
///
/// Luật hiện trên màn, đúng core `EquipmentProfile`:
/// - chưa khai: chip mời khai, không lọc gì (người dùng cũ không đổi hành vi);
/// - đã khai: chạm chip là tắt / bật lọc ngay (một chạm xem tất cả), nút bút
///   chì mở sheet sửa; bài bị ẩn luôn có dòng giải thích gọi tên thiết bị thiếu;
/// - thích dùng (sao) chỉ xếp hạng — không ẩn bài, không cứu bài thiếu thiết bị;
/// - tạm thời (du lịch / khách sạn) có hạn, hết hạn tự về profile thường;
/// - kế hoạch / mẫu buổi đã có không bị đụng: chỉ màn CHỌN bài mới lọc.

/// Profile thiết bị lưu trên máy theo tài khoản (`eqp.profile.<uid>`).
struct DefaultsEquipmentProfileStore: EquipmentProfileStore {
  static func key(_ userId: String) -> String { "eqp.profile.\(userId.lowercased())" }
  func load(userId: String) -> Data? { UserDefaults.standard.data(forKey: Self.key(userId)) }
  func save(userId: String, _ data: Data) { UserDefaults.standard.set(data, forKey: Self.key(userId)) }
}

/// Một `EquipmentProfileBook` cho mỗi tài khoản — sửa ở thư viện, builder và
/// sheet thêm bài thấy ngay.
@MainActor
enum EquipmentProfileShared {
  private static var books: [String: EquipmentProfileBook] = [:]

  static func book(for userId: String) -> EquipmentProfileBook {
    let key = userId.lowercased()
    if let hit = books[key] { return hit }
    let book = EquipmentProfileBook(userId: key, store: DefaultsEquipmentProfileStore())
    books[key] = book
    return book
  }
}

/// Chip "Thiết bị của tôi" trong hàng chip của màn chọn bài. Chưa khai thì
/// chạm mở sheet khai; đã khai thì chạm tắt / bật lọc (một chạm xem tất cả).
struct EquipmentFilterChip: View {
  let book: EquipmentProfileBook
  let onEdit: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var profile: EquipmentProfile { book.profile }
  private var active: Bool { profile.isSetUp || profile.isTemporaryActive(now: book.now) }

  var body: some View {
    HStack(spacing: DS.Spacing.xs) {
      Button {
        if active {
          withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
            book.setFilterOn(!profile.filterOn)
          }
        } else {
          onEdit()
        }
      } label: {
        Label {
          Text(verbatim: label)
        } icon: {
          Image(systemName: profile.isTemporaryActive(now: book.now) ? "suitcase" : "dumbbell")
            .imageScale(.small)
        }
        .font(DS.TextStyle.footnote.weight(on ? .bold : .medium))
        .foregroundStyle(on ? Color.white : DS.Color.foreground.swiftUI)
        .padding(.horizontal, 14)
        .frame(minHeight: 34)
        .background(
          Capsule().fill(on ? AnyShapeStyle(MascotRoomView.signalColor(.workout)) : AnyShapeStyle(.regularMaterial)))
        .overlay(Capsule().strokeBorder(on ? Color.clear : DS.Color.border.swiftUI, lineWidth: 1))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
      .accessibilityHint(Text(String(localized: active ? "eqp.chip.hint" : "eqp.chip.setup.hint")))
      .accessibilityIdentifier("eqp.chip")

      if active {
        Button(action: onEdit) {
          Image(systemName: "pencil")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(width: 34, height: 34)
            .background(Capsule().fill(.regularMaterial))
            .overlay(Capsule().strokeBorder(DS.Color.border.swiftUI, lineWidth: 1))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "eqp.edit")))
        .accessibilityIdentifier("eqp.edit")
      }
    }
  }

  private var on: Bool { active && profile.filterOn }

  private var label: String {
    if !active { return String(localized: "eqp.chip.setup") }
    if profile.isTemporaryActive(now: book.now) { return String(localized: "eqp.chip.temporary") }
    return String(localized: "eqp.chip")
  }
}

/// Dòng giải thích khi có bài bị ẩn (hoặc đang xem tất cả gồm bài thiếu thiết
/// bị): gọi tên thiết bị thiếu, nói rõ chạm chip để đổi. Không có bài nào bị
/// ảnh hưởng thì không hiện — không thêm chữ thừa.
struct EquipmentHiddenBanner: View {
  let book: EquipmentProfileBook
  /// Danh sách ứng viên TRƯỚC lọc của màn hiện tại (đã qua tìm / nhóm cơ).
  let candidates: [LibraryExercise]
  let lang: MuscleGroup.Language

  var body: some View {
    if let text {
      Label {
        Text(verbatim: text)
      } icon: {
        Image(systemName: "eye.slash")
          .imageScale(.small)
      }
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .padding(.bottom, DS.Spacing.xs)
      .accessibilityIdentifier("eqp.hiddenBanner")
    }
  }

  private var text: String? {
    var forced = book.profile
    forced.filterOn = true
    let hidden = forced.hidden(candidates, now: book.now)
    guard !hidden.isEmpty else { return nil }
    let missing = forced.missingEquipment(in: candidates, now: book.now)
      .map { $0.label(lang) }.joined(separator: ", ")
    if book.profile.filterOn {
      if book.profile.isTemporaryActive(now: book.now), let until = book.profile.temporary?.until {
        return String(localized: "eqp.hidden.temporary \(hidden.count) \(missing) \(Self.day(until))")
      }
      return String(localized: "eqp.hidden \(hidden.count) \(missing)")
    }
    return String(localized: "eqp.showingAll \(hidden.count) \(missing)")
  }

  static func day(_ at: EpochMillis) -> String {
    at.date.formatted(Date.FormatStyle(calendar: LocalDate.gregorian).day().month(.abbreviated).year().locale(.app))
  }
}

/// Sheet khai thiết bị: có gì (lọc cứng), thích gì (chỉ xếp hạng), tạm thời
/// khi đi xa. Mọi chạm lưu ngay — không nút Lưu riêng để quên.
struct EquipmentProfileSheet: View {
  let book: EquipmentProfileBook
  let close: () -> Void

  @Environment(\.locale) private var locale
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Số ngày của chế độ tạm thời sắp bật.
  @State private var temporaryDays = 3

  private var lang: MuscleGroup.Language { MuscleGroup.Language(locale: locale) }
  private var profile: EquipmentProfile { book.profile }

  var body: some View {
    NavigationStack {
      List {
        Section {
          Text(String(localized: "eqp.subtitle"))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          if profile.isSetUp || profile.isTemporaryActive(now: book.now) {
            Toggle(String(localized: "eqp.filter"), isOn: Binding(
              get: { profile.filterOn }, set: { book.setFilterOn($0) }))
              .accessibilityIdentifier("eqp.filterToggle")
          }
          HStack(spacing: DS.Spacing.sm) {
            Button(String(localized: "eqp.preset.gym")) {
              book.setAvailable(Set(Equipment.allCases))
            }
            .buttonStyle(.bordered)
            Button(String(localized: "eqp.preset.bodyweight")) {
              book.setAvailable([.bodyweight])
            }
            .buttonStyle(.bordered)
          }
          .frame(minHeight: 44)
        }

        Section {
          ForEach(Equipment.allCases, id: \.self) { gear in
            gearRow(gear)
          }
        } header: {
          Text(String(localized: "eqp.available"))
        } footer: {
          Text(String(localized: "eqp.preferred.hint"))
        }

        temporarySection
      }
      .toggleStyle(InkAccentSwitch())
      .navigationTitle(Text("eqp.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(String(localized: "eqp.done")) { close() }
        }
      }
      .dsHaptic(.selection, trigger: profile)
    }
    .presentationDetents([.large])
  }

  private func gearRow(_ gear: Equipment) -> some View {
    let available = profile.available?.contains(gear) ?? (gear == .bodyweight)
    let preferred = profile.preferred.contains(gear)
    return HStack(spacing: DS.Spacing.sm) {
      Button {
        toggleAvailable(gear)
      } label: {
        HStack(spacing: DS.Spacing.sm) {
          Image(systemName: available ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(
              available ? MascotRoomView.signalColor(.workout) : DS.Color.mutedForeground.swiftUI)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: gear.label(lang))
              .foregroundStyle(DS.Color.foreground.swiftUI)
            if gear == .bodyweight {
              Text(String(localized: "eqp.bodyweight.always"))
                .font(DS.TextStyle.caption)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
          }
          Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(gear == .bodyweight)
      .accessibilityAddTraits(available ? [.isButton, .isSelected] : .isButton)
      .accessibilityIdentifier("eqp.gear.\(gear.rawValue)")

      Button {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
          book.setPreferred(gear, !preferred)
        }
      } label: {
        Image(systemName: preferred ? "star.fill" : "star")
          .foregroundStyle(preferred ? MascotRoomView.signalColor(.workout) : DS.Color.mutedForeground.swiftUI)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "eqp.prefer \(gear.label(lang))")))
      .accessibilityAddTraits(preferred ? [.isButton, .isSelected] : .isButton)
    }
  }

  private func toggleAvailable(_ gear: Equipment) {
    guard gear != .bodyweight else { return }
    var next = profile.available ?? [.bodyweight]
    if next.contains(gear) { next.remove(gear) } else { next.insert(gear) }
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      book.setAvailable(next)
    }
  }

  @ViewBuilder private var temporarySection: some View {
    Section {
      if profile.isTemporaryActive(now: book.now), let temporary = profile.temporary {
        Label(
          String(localized: "eqp.temporary.active \(EquipmentHiddenBanner.day(temporary.until))"),
          systemImage: "suitcase")
        Button(String(localized: "eqp.temporary.off"), role: .destructive) {
          book.clearTemporary()
        }
        .frame(minHeight: 44)
      } else {
        Picker(String(localized: "eqp.temporary.days"), selection: $temporaryDays) {
          Text(String(localized: "eqp.temporary.day1")).tag(1)
          Text(String(localized: "eqp.temporary.day3")).tag(3)
          Text(String(localized: "eqp.temporary.day7")).tag(7)
        }
        .pickerStyle(.segmented)
        temporaryButton("eqp.temporary.bodyweight", available: [.bodyweight])
        temporaryButton("eqp.temporary.dumbbell", available: [.dumbbell, .bodyweight])
        temporaryButton("eqp.temporary.band", available: [.band, .bodyweight])
      }
    } header: {
      Text(String(localized: "eqp.temporary"))
    } footer: {
      Text(String(localized: "eqp.temporary.hint"))
    }
  }

  private func temporaryButton(_ key: String.LocalizationValue, available: Set<Equipment>) -> some View {
    Button {
      let until = book.now + Int64(temporaryDays) * 86_400_000
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
        book.setTemporary(available: available, until: until)
      }
    } label: {
      Label(String(localized: key), systemImage: "suitcase")
        .frame(minHeight: 44)
    }
    .accessibilityIdentifier("eqp.temporary.preset")
  }
}

import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// "Koa lên lịch giúp bạn" (22/12): đúng bước chọn ngày của onboarding, đặt ở đầu Kế hoạch tuần khi tài
/// khoản chưa có buổi nào. Trước đó ai bỏ qua bước ấy lúc làm quen thì phải tự dựng từng buổi.
struct StarterWeekCard: View {
  let userId: String
  let flow: WorkoutFlow
  @Binding var building: Bool
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// `nil` = chưa chạm: theo kinh nghiệm trong hồ sơ và thiết bị đã khai.
  @State private var picked: StarterPrograms.Choice?
  @State private var failed = false
  @State private var built = 0

  private var choice: StarterPrograms.Choice {
    picked ?? .suggested(
      trainingLevel: profile?.profile?.trainingLevel,
      place: StarterPrograms.place(for: EquipmentProfileShared.book(for: userId).profile.available))
  }

  var body: some View {
    let c = choice
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      VStack(alignment: .leading, spacing: 4) {
        Text("wp.starter.title").font(DS.TextStyle.title.weight(.bold)).accessibilityAddTraits(.isHeader)
        Text("onb2.week.why").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      VStack(alignment: .leading, spacing: DS.Spacing.xs) {
        HStack(spacing: 4) {
          ForEach(0..<7, id: \.self) { d in dayButton(d, on: c.days.contains(d)) }
        }
        Text(c.isValid
          ? String(localized: "onb2.week.count \(c.days.count) \(7 - c.days.count)") : String(localized: "onb2.week.pick"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(c.isValid ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
      }
      FlowRows(spacing: DS.Spacing.xs, centered: false) {
        ForEach(StarterPrograms.Place.allCases, id: \.self) { p in placeButton(p, on: c.place == p) }
      }
      if c.isValid { preview(c) }
      DSButton(String(localized: "wp.starter.build"), style: .primary) { Task { await build(c) } }
        .disabled(!c.isValid || building)
        .opacity(c.isValid ? 1 : 0.4)
    }
    .padding(DS.Spacing.card)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
    .dsHaptic(.selection, trigger: picked)
    .dsHaptic(.goalCompleted, trigger: built)
    .alert(String(localized: "workout.finishError.generic"), isPresented: $failed) {
      Button(String(localized: "workout.ok")) {}
    }
  }

  private func dayButton(_ d: Int, on: Bool) -> some View {
    Button {
      edit { $0.toggle(day: d) }
    } label: {
      Text(verbatim: OnboardingStepsView.dayShort(d))
        .font(DS.TextStyle.footnote.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 4)
        // Bảy ô chia đều bề ngang: chữ to hơn nữa thì tràn mép ô; VoiceOver đọc tên đủ.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(on ? Color.white : DS.Color.foreground.swiftUI)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(
          on ? WorkoutsHomeView.accent : DS.Color.foreground.swiftUI.opacity(0.06),
          in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityLabel(Text(verbatim: Self.fullDay(d)))
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  private func placeButton(_ p: StarterPrograms.Place, on: Bool) -> some View {
    Button {
      edit { $0.place = p }
    } label: {
      Text(verbatim: OnboardingStepsView.placeShort(p))
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(on ? DS.Color.background.swiftUI : DS.Color.foreground.swiftUI)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(on ? DS.Color.foreground.swiftUI : DS.Color.foreground.swiftUI.opacity(0.06), in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityHint(Text(verbatim: OnboardingStepsView.placeDesc(p)))
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  private func preview(_ c: StarterPrograms.Choice) -> some View {
    VStack(spacing: 0) {
      ForEach(Array(StarterPrograms.schedule(c).enumerated()), id: \.element.day) { i, row in
        if i > 0 { Divider().opacity(0.5) }
        HStack {
          Text(verbatim: "\(OnboardingStepsView.dayShort(row.day)) · \(StarterPlan.sessionName(row.session))")
          Spacer()
          Text(String(localized: "today.minutes \(StarterPrograms.minutes(row.session, place: c.place, beginner: c.beginner))"))
            .font(DS.TextStyle.number(13, .footnote))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        .font(DS.TextStyle.body)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
      }
    }
  }

  private func edit(_ change: (inout StarterPrograms.Choice) -> Void) {
    guard !building else { return }
    var c = choice
    change(&c)
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { picked = c }
  }

  private func build(_ c: StarterPrograms.Choice) async {
    guard !building else { return }
    building = true
    do {
      if try await StarterPlan.buildNow(c, userId: userId, flow: flow) { built += 1 }
    } catch {
      failed = true
    }
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { building = false }
  }

  /// Tên đầy đủ của thứ (0 = thứ Hai) cho VoiceOver: "T2" đọc lên không ra nghĩa.
  private static func fullDay(_ d: Int) -> String {
    var cal = Calendar.current
    cal.locale = .app
    return cal.standaloneWeekdaySymbols[(d + 1) % 7]
  }
}

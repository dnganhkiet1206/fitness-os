import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Sửa hồ sơ (#527 Phase 8) — `app/edit-profile.tsx` @ fac9ac2, trên
/// `ProfileBook` / `ProfileForm` (#443) và `ProfileEntry` / `MacroTargets`.
/// Mở từ thẻ tài khoản của Cài đặt (`settings.tsx:350`).
///
/// Như RN:
/// - mở trên đúng hồ sơ đã lưu; cột trống là ô TRỐNG, không bao giờ là số bịa;
///   hồ sơ về sau khi đã mở thì chỉ điền lại khi CHƯA ai sửa gì (`useFormSeed`);
/// - cao / nặng / nước gõ theo đơn vị của người dùng, form giữ cm / kg / ml;
///   đổi đơn vị thì ô đổi ngay tại chỗ; số đo ngoài cận thì báo dưới ô và khoá Lưu;
/// - "Tính lại theo chỉ số": cùng chuỗi với onboarding; thiếu số đo nào thì từ
///   chối và nói đúng ô thiếu — không số dự phòng;
/// - bốn macro lệch mục tiêu calo quá biên làm tròn thì nói ra con số, KHÔNG chặn lưu;
/// - dị ứng: tám ô của onboarding + mọi giá trị lạ đã lưu (hiện để gỡ được);
/// - Lưu cần mạng; xong thì đóng. Đóng bằng X là không lưu (như RN).
///
/// Khác RN (có chủ đích): app chưa có toast — kết quả "Tính lại" hiện ngay
/// dưới nút và đọc bằng VoiceOver; lỗi lưu là một alert gọi đúng tên lỗi.
struct EditProfileView: View {
  let book: ProfileBook

  @Environment(AppServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize

  @State private var form = ProfileForm()
  @State private var heightText = ""
  @State private var weightText = ""
  @State private var waterText = ""
  /// Đã sửa gì chưa — chưa thì hồ sơ mới về được điền lại (`useFormSeed`).
  @State private var edited = false
  @State private var showDob = false
  @State private var recalcNote: RecalcNote?
  @State private var failure: ProfileSaveFailure?
  @State private var saved = false

  enum RecalcNote: Equatable {
    case done
    case missing([FitnessCalc.StatField])
  }

  var body: some View {
    NavigationStack {
      PaperForm {
        identity
        measurements
        choices
        targets
        sleep
        food
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(Text(String(localized: "ep.title")))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) { UnsavedInput.close(dirty: edited && !saved) { dismiss() } }
        }
      }
      .formBar {
        DSButton(String(localized: saved ? "ep.saved" : "common.save")) { Task { await save() } }
          .disabled(book.saving || saved || form.statsBad || !form.badTargets.isEmpty || dobTooYoung)
      }
      .alert(
        String(localized: "ep.error.title"),
        isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
      ) {
        Button(String(localized: "common.ok"), role: .cancel) {}
      } message: {
        Text(failure.map(Self.message) ?? "")
      }
    }
    .keepsUnsaved(edited && !saved)
    .onAppear { seed() }
    .onChange(of: book.profile) { _, _ in
      if !edited { seed() }
    }
  }

  // MARK: - Tên, ngày sinh, giới tính

  private var dobTooYoung: Bool {
    form.dobTooYoung(saved: book.profile?.dob, today: LocalDate(SystemWallClock().nowMillis(), in: .current))
  }

  private var identity: some View {
    Section {
      TextField(String(localized: "ep.name"), text: edit(\.name), prompt: Text(verbatim: "—"))
        .textContentType(.name)
        .rowTap()
        .accessibilityLabel(Text(String(localized: "ep.name")))
      Button {
        showDob.toggle()
      } label: {
        LabeledContent(String(localized: "ep.dob")) {
          // Ngày theo cách viết của ngôn ngữ app; trước hiện thẳng chuỗi lưu "1995-06-15" (22/12).
          Text(verbatim: LocalDate(form.dob)?.calendarDate.formatted(.dateTime.day().month(.wide).year().locale(.app)) ?? "—")
        }
      }
      .rowTap()
      .accessibilityHint(Text(String(localized: "ep.dob.hint")))
      if showDob {
        DatePicker(
          String(localized: "ep.dob"),
          selection: Binding(
            get: { (LocalDate(form.dob) ?? OnboardingDraft.defaultDob).calendarDate },
            set: { d in
              if let day = LocalDate(calendarDate: d) { update { $0.dob = day.description } }
            }),
          in: ...Date(),
          displayedComponents: .date
        )
        .datePickerStyle(.wheel)
        .labelsHidden()
        .frame(maxWidth: .infinity)
      }
      if dobTooYoung {
        Text(String(localized: "ep.dob.young \(AgeRules.minimum)"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
      Picker(String(localized: "ep.sex"), selection: edit(\.sex)) {
        Text(String(localized: "onboarding.sex.male")).tag("male")
        Text(String(localized: "onboarding.sex.female")).tag("female")
        Text(String(localized: "onboarding.sex.other")).tag("other")
      }
      .pickerStyle(.segmented)
      .accessibilityLabel(Text(String(localized: "ep.sex")))
    }
  }

  // MARK: - Chiều cao, cân nặng

  private var measurements: some View {
    Section {
      measure(
        .height, label: String(localized: "ep.heightName"), text: $heightText,
        unit: form.unitsHeight, invalid: form.height == .outOfRange, detail: feet
      ) {
        unitPicker(String(localized: "ep.heightUnit"), options: ["cm", "in"], selection: heightUnit)
      }
      measure(
        .weight, label: String(localized: "ep.weightName"), text: $weightText,
        unit: form.unitsWeight, invalid: form.weight == .outOfRange
      ) {
        unitPicker(String(localized: "ep.weightUnit"), options: ["kg", "lbs"], selection: weightUnit)
      }
    } header: {
      Text(String(localized: "ep.section.body"))
    } footer: {
      // Cận nói theo đơn vị đang gõ (22/12).
      if form.height == .outOfRange || form.weight == .outOfRange { VStack(alignment: .leading, spacing: 2) {
        if form.height == .outOfRange { rangeError(.height, unit: form.unitsHeight) }
        if form.weight == .outOfRange { rangeError(.weight, unit: form.unitsWeight) }
      } }
    }
  }

  private func measure(
    _ field: ProfileEntry.Field, label: String, text: Binding<String>, unit: String, invalid: Bool,
    detail: String? = nil, @ViewBuilder units: () -> some View
  ) -> some View {
    // Đơn vị nằm cùng hàng với con số nó nói tới (23/12: trước mỗi số đo chiếm hai hàng). Chữ rất lớn thì xuống dòng.
    let row = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Spacing.xs)) : AnyLayout(HStackLayout(spacing: DS.Spacing.sm))
    return row {
      // Ô đã mang nhãn này; để cả hai thì VoiceOver đọc hai lần.
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: label)
        if let detail {
          Text(verbatim: detail).font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .accessibilityHidden(true)
      TextField(
        label,
        text: Binding(
          get: { text.wrappedValue },
          set: { raw in
            let v = NumberInput.decimal(raw)
            text.wrappedValue = v
            update { f in
              let metric = ProfileEntry.metric(field, display: v, unit: unit)
              switch field {
              case .height: f.heightCm = metric
              case .weight: f.weightKg = metric
              case .water: f.waterTargetMl = metric
              }
            }
          })
      )
      .keyboardType(.decimalPad)
      .multilineTextAlignment(.trailing)
      .monospacedDigit()
      .foregroundStyle(invalid ? DS.Color.destructive.swiftUI : DS.Color.foreground.swiftUI)
      .accessibilityLabel(Text(verbatim: ["\(label) (\(unit))", detail].compactMap { $0 }.joined(separator: ", ")))
      units()
    }
  }

  /// Chiều cao inch kèm "5'11\"" (22/12): không ai nhớ mình cao 71 inch.
  private var feet: String? {
    guard form.unitsHeight == "in", form.height != .outOfRange, let cm = Double(form.heightCm), cm > 0 else { return nil }
    return OnboardingRuler.formatHeight(cm, unit: "in")
  }

  private func unitPicker(_ label: String, options: [String], selection: Binding<String>) -> some View {
    Picker(label, selection: selection) {
      ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
    }
    .pickerStyle(.segmented)
    .frame(width: 104)
    .accessibilityLabel(Text(verbatim: label))
  }

  private func rangeError(_ field: ProfileEntry.Field, unit: String) -> some View {
    Text(verbatim: Self.outOfRange(field, unit: unit))
      .foregroundStyle(DS.Color.destructive.swiftUI)
  }

  static func outOfRange(_ field: ProfileEntry.Field, unit: String) -> String {
    let b = ProfileEntry.boundsText(field, unit: unit)
    return String(localized: "onboarding.outOfRange \(b.min) \(b.max) \(b.unit)")
  }

  /// Đổi đơn vị: cột hệ mét giữ nguyên, ô đổi tại chỗ.
  private var heightUnit: Binding<String> {
    Binding(
      get: { form.unitsHeight },
      set: { u in
        update { $0.unitsHeight = u }
        heightText = ProfileEntry.flip(.height, metric: form.heightCm, unit: u)
      })
  }

  private var weightUnit: Binding<String> {
    Binding(
      get: { form.unitsWeight },
      set: { u in
        update { $0.unitsWeight = u }
        weightText = ProfileEntry.flip(.weight, metric: form.weightKg, unit: u)
      })
  }

  // MARK: - Hoạt động, mục tiêu, trình độ, chế độ ăn

  private var choices: some View {
    Section {
      Picker(String(localized: "ep.activity"), selection: edit(\.activityLevel)) {
        ForEach(Self.activities) { a in
          Text(verbatim: "\(String(localized: a.label)) · \(String(localized: a.detail ?? ""))").tag(a.id)
        }
      }
      Picker(String(localized: "ep.goal"), selection: edit(\.goal)) {
        ForEach(Self.goals) { Text(String(localized: $0.label)).tag($0.id) }
      }
      Picker(String(localized: "ep.level"), selection: edit(\.trainingLevel)) {
        ForEach(Self.levels) { Text(String(localized: $0.label)).tag($0.id) }
      }
      Picker(String(localized: "ep.diet"), selection: edit(\.dietaryPreference)) {
        ForEach(Self.diets) { Text(String(localized: $0.label)).tag($0.id) }
      }
    } header: {
      Text(String(localized: "ep.section.habits"))
    } footer: {
      Text(String(localized: "ep.activity.note")).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }

  // MARK: - Mục tiêu calo, macro, nước

  private var targets: some View {
    Section {
      Button {
        recalc()
      } label: {
        Label(String(localized: "ep.recalc"), systemImage: "arrow.clockwise")
      }
      .rowTap()
      if let recalcNote {
        Text(Self.recalcText(recalcNote))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(
            recalcNote == .done ? DS.Color.readinessGreen.swiftUI : DS.Color.destructive.swiftUI)
      }
      integer(String(localized: "ep.kcal"), \.tdeeTargetKcal, unit: "kcal")
      targetError(.kcal)
      // Dưới sàn an toàn: nhắc, vẫn cho lưu (Kiệt 18/12 — có thể đang theo chỉ dẫn của bác sĩ).
      if let floor = form.calorieBelowFloor {
        Text(String(localized: "ep.kcal.belowFloor \(floor.formatted(.number.locale(.app)))"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityIdentifier("ep.kcal.belowFloor")
      }
      integer(String(localized: "ep.protein"), \.macroProteinG)
      targetError(.protein)
      integer(String(localized: "ep.carbs"), \.macroCarbsG)
      targetError(.carbs)
      integer(String(localized: "ep.fat"), \.macroFatG)
      targetError(.fat)
      integer(String(localized: "ep.fiber"), \.macroFiberG)
      targetError(.fiber)
      measure(
        .water, label: String(localized: "ep.waterName"), text: $waterText,
        unit: volumeUnit.rawValue, invalid: form.badTargets.contains(.water)
      ) {
        unitPicker(
          String(localized: "ep.waterUnit"), options: AppPreferences.VolumeUnit.allCases.map(\.rawValue),
          selection: Binding(
            get: { volumeUnit.rawValue },
            set: { raw in
              guard let u = AppPreferences.VolumeUnit(rawValue: raw) else { return }
              services.preferences.setVolumeUnit(u)
              waterText = ProfileEntry.flip(.water, metric: form.waterTargetMl, unit: u.rawValue)
            }))
      }
      targetError(.water)
    } header: {
      Text(String(localized: "ep.section.targets"))
    } footer: {
      // Chỉ nói ra con số — một tỉ lệ macro khác là quyền của người dùng.
      if let d = form.macroDrift {
        Text(Self.driftText(d)).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
  }

  /// Số gõ nhầm (22.000 kcal): nói cận ngay dưới ô, theo đơn vị đang gõ.
  @ViewBuilder private func targetError(_ target: ProfileForm.Target) -> some View {
    if form.badTargets.contains(target) {
      let ounces = target == .water && volumeUnit == .oz
      let scale = ounces ? 1 / OnboardingRuler.mlPerFloz : 1
      let unit = switch target {
      case .kcal: "kcal"
      case .water: volumeUnit.rawValue
      case .sleep: "h"
      default: "g"
      }
      Text(
        "onboarding.outOfRange \(Int((target.bounds.lowerBound * scale).rounded(.up))) \(Int((target.bounds.upperBound * scale).rounded(.down))) \(unit)"
      )
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.destructive.swiftUI)
    }
  }

  private func integer(_ label: String, _ key: WritableKeyPath<ProfileForm, String>, unit: String = "g") -> some View {
    LabeledContent {
      HStack(spacing: 6) {
        TextField(
          label,
          text: Binding(
            get: { form[keyPath: key] },
            set: { raw in update { $0[keyPath: key] = NumberInput.integer(raw) } })
        )
        .keyboardType(.numberPad)
        .multilineTextAlignment(.trailing)
        .monospacedDigit()
        .accessibilityLabel(Text(verbatim: "\(label) (\(unit))"))
        unitText(unit)
      }
    } label: {
      Text(verbatim: label).accessibilityHidden(true)
    }
    .rowTap()
  }

  /// Đơn vị cuối hàng số: rộng bằng nhau để các con số thẳng cột.
  private func unitText(_ unit: String) -> some View {
    Text(verbatim: unit)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .frame(minWidth: 30, alignment: .leading)
      .accessibilityHidden(true)
  }

  private var volumeUnit: AppPreferences.VolumeUnit { services.preferences.volumeUnit }

  // MARK: - Giấc ngủ

  private var sleep: some View {
    Section {
      LabeledContent {
        TextField(
          String(localized: "ep.sleepHours"),
          text: Binding(
            get: { form.sleepTargetHours },
            set: { raw in update { $0.sleepTargetHours = NumberInput.decimal(raw) } })
        )
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.trailing)
        .monospacedDigit()
        .accessibilityLabel(Text(String(localized: "ep.sleepHours")))
      } label: {
        Text(String(localized: "ep.sleepHours")).accessibilityHidden(true)
      }
      .rowTap()
      targetError(.sleep)
      time(String(localized: "ep.bedtime"), \.sleepTargetBedtime)
      time(String(localized: "ep.waketime"), \.sleepTargetWaketime)
    } header: {
      Text(String(localized: "ep.sleep"))
    }
  }

  /// "HH:MM" ↔ bánh xe giờ (`timeToDate` / `dateToTime` của RN).
  private func time(_ label: String, _ key: WritableKeyPath<ProfileForm, String>) -> some View {
    DatePicker(
      label,
      selection: Binding(
        get: {
          let parts = form[keyPath: key].split(separator: ":").map { Int($0) ?? 0 }
          let c = DateComponents(year: 2000, month: 1, day: 1, hour: parts.first ?? 0, minute: parts.dropFirst().first ?? 0)
          return Calendar.current.date(from: c) ?? Date()
        },
        set: { d in
          let c = Calendar.current.dateComponents([.hour, .minute], from: d)
          update { $0[keyPath: key] = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0) }
        }),
      displayedComponents: .hourAndMinute
    )
    .rowTap()
  }

  // MARK: - Dị ứng, món không ăn

  @ViewBuilder private var food: some View {
    Section {
      // Chip như mọi chỗ chọn nhiều khác; trước là tám hàng dài (23/12).
      FlowRows(spacing: DS.Spacing.xs, centered: false) {
        ForEach(allergyRows, id: \.self) { value in
          let on = form.allergies.contains(value)
          ChoiceChip(
            title: FoodPreferences.allergyLabel(value, lang: services.preferences.lang), on: on,
            tint: MascotRoomView.signalColor(.meal)
          ) {
            update { f in
              if on { f.allergies.removeAll { $0 == value } } else { f.allergies.append(value) }
            }
          }
        }
      }
      .dsHaptic(.selection, trigger: form.allergies)
    } header: {
      Text(String(localized: "ep.allergies"))
    }
    Section {
      TextField(
        String(localized: "ep.dislikes"), text: edit(\.dislikes),
        prompt: Text(String(localized: "ep.dislikes.placeholder"))
      )
      .rowTap()
      .accessibilityLabel(Text(String(localized: "ep.dislikes")))
    } header: {
      Text(String(localized: "ep.dislikes"))
    }
  }

  /// Tám ô của onboarding, rồi mọi giá trị lạ đã lưu — hiện (đã chọn) để gỡ được.
  private var allergyRows: [String] {
    let common = FoodPreferences.commonAllergies
    return common + form.allergies.filter { !common.contains($0) }
  }

  // MARK: - Việc

  /// Một lần sửa: đánh dấu đã sửa để hồ sơ về sau không ghi đè thứ đang gõ.
  private func update(_ change: (inout ProfileForm) -> Void) {
    // Chạm vào ô mà không đổi gì thì không phải đã sửa: đóng màn không bị hỏi lại.
    var next = form
    change(&next)
    guard next != form else { return }
    edited = true
    form = next
  }

  private func edit(_ key: WritableKeyPath<ProfileForm, String>) -> Binding<String> {
    Binding(get: { form[keyPath: key] }, set: { v in update { $0[keyPath: key] = v } })
  }

  private func seed() {
    guard !edited else { return }
    form = book.makeForm()
    heightText = ProfileEntry.seed(.height, metric: form.heightCm, unit: form.unitsHeight)
    weightText = ProfileEntry.seed(.weight, metric: form.weightKg, unit: form.unitsWeight)
    waterText = ProfileEntry.seed(.water, metric: form.waterTargetMl, unit: volumeUnit.rawValue)
  }

  private func recalc() {
    edited = true
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    let missing = form.recalcTargets(today: today)
    let note: RecalcNote = missing.isEmpty ? .done : .missing(missing)
    if missing.isEmpty {
      waterText = ProfileEntry.seed(.water, metric: form.waterTargetMl, unit: volumeUnit.rawValue)
    }
    recalcNote = note
    AccessibilityNotification.Announcement(Self.recalcText(note)).post()
  }

  private func save() async {
    do throws(ProfileSaveFailure) {
      try await book.save(form)
      await syncCommunityName(form.name)
      saved = true
      AccessibilityNotification.Announcement(String(localized: "ep.saved")).post()
      dismiss()
    } catch {
      failure = error
    }
  }

  /// Một tên (15/10, gộp tên — chủ dự án: "gộp tên luôn"): đã có hồ sơ cộng đồng
  /// thì tên công khai theo tên vừa lưu (giữ handle / tiểu sử / linh vật). Lỗi ở
  /// bước này không làm hỏng lần lưu hồ sơ — hai tên khớp lại lần lưu sau.
  private func syncCommunityName(_ raw: String) async {
    let name = CommunityProfileForm.clamp(
      raw.trimmingCharacters(in: .whitespacesAndNewlines), max: CommunityProfileForm.nameMax)
    guard !name.isEmpty, let community = services.makeCommunityProfile(userId: book.userId) else { return }
    defer { community.close() }
    await community.load()
    guard let p = community.existing, p.displayName != name else { return }
    _ = await community.save(handle: p.handle, name: name, bio: p.bio, mascotId: p.mascotId)
  }

  // MARK: - Chữ

  static func recalcText(_ note: RecalcNote) -> String {
    switch note {
    case .done:
      return String(localized: "ep.recalc.done")
    case .missing(let fields):
      let names = fields.map { f in
        switch f {
        case .heightCm: String(localized: "ep.heightName")
        case .weightKg: String(localized: "ep.weightName")
        case .dob: String(localized: "ep.dob")
        }
      }
      return String(localized: "ep.recalc.missing \(names.formatted(.list(type: .and).locale(.app)))")
    }
  }

  static func driftText(_ d: MacroTargets.Drift) -> String {
    let sum = Int(d.sum).formatted(.number.locale(.app))
    let drift = "\(Int(abs(d.drift)).formatted(.number.locale(.app))) kcal"
    return d.drift > 0
      ? String(localized: "ep.drift.over \(sum) \(drift)") : String(localized: "ep.drift.under \(sum) \(drift)")
  }

  static func message(_ f: ProfileSaveFailure) -> String {
    switch f {
    case .invalidStats: String(localized: "ep.error.invalidStats")
    case .offline: String(localized: "auth.error.network")
    case .nothingWritten: String(localized: "ep.error.nothingWritten")
    case .server: String(localized: "auth.error.generic")
    }
  }

  /// Nhãn của một giá trị đã lưu; giá trị lạ hiện nguyên văn, trống là "—"
  /// (thẻ tài khoản của `settings.tsx`).
  static func label(_ choices: [Choice], _ value: String?) -> String {
    guard let value, !value.isEmpty else { return "—" }
    return choices.first { $0.id == value }.map { String(localized: $0.label) } ?? value
  }

  /// Một lựa chọn: giá trị lưu + nhãn (+ tần suất của mức hoạt động, như RN).
  struct Choice: Identifiable, Sendable {
    let id: String
    let label: String.LocalizationValue
    var detail: String.LocalizationValue?
  }

  /// Cùng hai vế với onboarding (`activityFreq*`): năm tính từ đứng một mình
  /// không nói là công việc hay việc tập.
  static let activities: [Choice] = [
    Choice(id: "sedentary", label: "onboarding.activity.sedentary", detail: "ep.freq.sedentary"),
    Choice(id: "light", label: "onboarding.activity.light", detail: "ep.freq.light"),
    Choice(id: "moderate", label: "onboarding.activity.moderate", detail: "ep.freq.moderate"),
    Choice(id: "high", label: "onboarding.activity.high", detail: "ep.freq.high"),
    Choice(id: "athlete", label: "onboarding.activity.athlete", detail: "ep.freq.athlete"),
  ]

  static let goals: [Choice] = [
    Choice(id: "bulk", label: "ep.goal.bulk"), Choice(id: "cut", label: "ep.goal.cut"),
    Choice(id: "maintain", label: "ep.goal.maintain"), Choice(id: "recomp", label: "ep.goal.recomp"),
    Choice(id: "strength", label: "ep.goal.strength"), Choice(id: "endurance", label: "ep.goal.endurance"),
  ]

  static let levels: [Choice] = [
    Choice(id: "beginner", label: "ep.level.beginner"), Choice(id: "intermediate", label: "ep.level.intermediate"),
    Choice(id: "advanced", label: "ep.level.advanced"),
  ]

  static let diets: [Choice] = [
    Choice(id: "omnivore", label: "ep.diet.omnivore"), Choice(id: "vegetarian", label: "ep.diet.vegetarian"),
    Choice(id: "halal", label: "ep.diet.halal"),
  ]
}

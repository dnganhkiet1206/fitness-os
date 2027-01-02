import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Trang Hồ sơ của mình: mục tiêu (chạm để sửa), tập luyện 30 ngày, huy chương; bánh răng mở Cài đặt.
/// Tách khỏi hồ sơ Cộng đồng khi gỡ Cộng đồng (Kiệt 02/01/2027).
struct MyProfileView: View {
  let userId: String
  @Environment(WorkoutFlow.self) private var flow
  @Environment(AppServices.self) private var services
  @Environment(ProfileBook.self) private var fitness: ProfileBook?
  @State private var awards: AwardsBook?
  @State private var showsAwards = false
  @State private var showsSettings = false
  @State private var editingGoals = false

  var body: some View {
    ScrollView {
      // Không dùng `LazyVStack` (23/12): trang chỉ vài thẻ cao thấp khác nhau, trên iPhone nhỏ cuộn xuống là danh sách
      // lười đoán lại chiều cao mãi không dừng, app đứng cứng.
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        Text("profile.title")
          .font(.largeTitle.bold())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .accessibilityAddTraits(.isHeader)
          .padding(.horizontal, 4)
        goals
        training
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(DS.Spacing.md)
    }
    .readableColumn()
    .background { TodayAmbient(accent: nil) }
    .navigationTitle(Text(verbatim: ""))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button { showsSettings = true } label: {
          Image(systemName: "gearshape")
            .barIcon()
        }
        .accessibilityLabel(Text("settings.title"))
        .accessibilityIdentifier("profile.settings")
      }
    }
    // Kéo để làm mới TRƯỚC mọi sheet: sheet khai báo bên trong `.refreshable` thừa hưởng nó (01/11).
    .refreshable { await load(force: true) }
    .card(isPresented: $showsSettings) { SettingsSheet() }
    .card(isPresented: $editingGoals) {
      if let fitness { EditProfileView(book: fitness) }
    }
    .navigationDestination(isPresented: $showsAwards) {
      if let awards { AwardsView(book: awards, lang: services.preferences.lang) }
    }
    .loadTask { await load() }
  }

  private func load(force: Bool = false) async {
    guard force || awards == nil else { return }
    if awards == nil { awards = services.makeAwardsBook(userId: userId) }
    async let a: Void = awards?.load() ?? ()
    async let h: Void = services.ensureKoaGainsHistory()
    _ = await (a, h)
  }

  /// Mục tiêu ngày · mục tiêu · trình độ (`settings.tsx:350`, trước ở Cài đặt) —
  /// chạm để sửa. Không công khai: chỉ hiện trên hồ sơ của mình.
  @ViewBuilder private var goals: some View {
    if let fitness {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        HStack(alignment: .firstTextBaseline) {
          sectionTitle(String(localized: "profile.goals"))
          Spacer(minLength: 0)
          Label("profile.goals.private", systemImage: "lock.fill")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        Button { editingGoals = true } label: {
          VStack(spacing: 10) {
            goalRow("ep.dailyTarget", fitness.profile?.tdeeTargetKcal.map {
              "\(Int(($0 + 0.5).rounded(.down)).formatted(.number.locale(.app))) kcal"
            } ?? "—")
            Divider()
            goalRow("ep.goal", EditProfileView.label(EditProfileView.goals, fitness.profile?.goal))
            Divider()
            goalRow("ep.level", EditProfileView.label(EditProfileView.levels, fitness.profile?.trainingLevel))
          }
          .padding(14)
          .dsCard()
          .contentShape(Rectangle())
        }
        .buttonStyle(TodayPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("ep.open.hint"))
      }
    }
  }

  private func goalRow(_ key: LocalizedStringKey, _ value: String) -> some View {
    HStack {
      Text(key).font(.system(size: 15)).foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Spacer(minLength: DS.Spacing.sm)
      Text(verbatim: value).font(.system(size: 15, weight: .semibold)).foregroundStyle(DS.Color.foreground.swiftUI)
    }
  }

  /// Nhịp 30 ngày (như thẻ Koa ở Hôm nay) · buổi tháng này · buổi có kỷ lục; nhịp tập 28 ngày;
  /// huy chương. Chỉ trên hồ sơ của mình — số của người khác cần server.
  ///
  /// 04/11 (#802, #797, Kiệt giao E quyết): ô "Chuỗi ngày" thay bằng Nhịp 30 ngày, như Hôm nay đã
  /// đổi (Kiệt duyệt gỡ chuỗi 02/11).
  @ViewBuilder private var training: some View {
    let s = ProfileTraining.summary(flow.history?.entries ?? [], now: EpochMillis(Date()), timeZone: .current)
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      sectionTitle(String(localized: "profile.training"))
      HStack(spacing: DS.Spacing.sm) {
        trainingTile(
          rhythmSessions.map { "\($0)" } ?? "—", label: String(localized: "profile.rhythm.tile"),
          span: String(localized: "profile.span.30d"), symbol: "circle.grid.3x3.fill", tint: DS.Color.metricOrange.swiftUI)
        trainingTile(
          "\(s.sessionsThisMonth)", label: String(localized: "profile.month"),
          span: String(localized: "profile.span.month"), symbol: "dumbbell.fill",
          tint: DS.Color.metricRose.swiftUI)
        trainingTile(
          "\(s.prSessions)", label: String(localized: "profile.prs"),
          span: String(localized: "profile.span.90d"), symbol: "trophy.fill",
          tint: DS.Color.readinessYellow.swiftUI)
      }
      .fixedSize(horizontal: false, vertical: true)
      RhythmCard(days: s.rhythm)
      if let awards {
        RecentAwardsCard(book: awards, lang: services.preferences.lang) { showsAwards = true }
      }
    }
  }

  /// Ba thẻ cùng nhịp hai dòng: nhãn ngắn, rồi khoảng thời gian ở dòng phụ (không còn "Buổi có kỷ lục ·"
  /// gãy dòng để lại dấu "·", audit UI 18/12, Kiệt duyệt mock).
  private func trainingTile(_ value: String, label: String, span: String, symbol: String, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      // Khung cao bằng nhau để ba con số thẳng hàng (mỗi biểu tượng một chiều cao).
      Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(tint).frame(height: 18)
      Text(verbatim: value)
        .font(.system(size: 26, weight: .heavy).monospacedDigit()).fontWidth(.condensed)
        .foregroundStyle(DS.Color.foreground.swiftUI)
      Text(verbatim: label)
        .font(DS.TextStyle.sized(11, .semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .lineLimit(2).minimumScaleFactor(0.8)
      Text(verbatim: span)
        .font(DS.TextStyle.sized(11))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.85))
        .lineLimit(1).minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(12)
    .dsCard()
    .accessibilityElement(children: .combine)
  }

  /// Số buổi trong Nhịp 30 ngày, cùng phép tính với thẻ Koa ở Hôm nay; `nil` khi lịch sử chưa tải.
  private var rhythmSessions: Int? {
    guard let h = services.koaGainsHistory else { return nil }
    let today = LocalDate(EpochMillis(Date()), in: .current)
    let pause = services.koaPause(userId: userId, today: today)
    return KoaRhythm.state(h.days, week: h.week, paused: { pause?.contains($0) == true }, today: today).sessions
  }

  private func sectionTitle(_ t: String) -> some View {
    SectionHeading(t).padding(.top, DS.Spacing.sm)
  }
}

/// Nhịp tập 28 ngày: 2 hàng × 14 ô, ngày có tập tô hồng, đậm dần về gần đây.
private struct RhythmCard: View {
  let days: [Bool]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("profile.rhythm").font(.system(size: 13, weight: .semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Spacer(minLength: 0)
        Text(verbatim: "\(days.filter { $0 }.count)/\(days.count)")
          .font(.system(size: 13, weight: .semibold).monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 14), spacing: 5) {
        ForEach(Array(days.enumerated()), id: \.offset) { i, on in
          RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(on ? DS.Color.metricRose.swiftUI.opacity(0.55 + 0.45 * Double(i) / Double(max(days.count - 1, 1))) : DS.Color.foreground.swiftUI.opacity(0.06))
            .aspectRatio(1, contentMode: .fit)
        }
      }
    }
    .padding(14)
    .dsCard()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("profile.rhythm"))
    .accessibilityValue(Text(verbatim: "\(days.filter { $0 }.count)/\(days.count)"))
  }
}

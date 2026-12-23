import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Chi tiết một buổi đã ghi (#527 Phase 2/8) — trên `HistoryBook.detail(id)` /
/// `SessionDetail` (#428). Mở từ hàng của lịch sử buổi tập.
///
/// RN @ fac9ac2 KHÔNG có màn này: hàng của `sessions.tsx` chỉ có nút xoá. Mọi
/// con số ở đây là luật ĐÃ CÓ của RN mà `SessionDetail` port lại (thẻ xem
/// trước khi đăng `payloadFromSession`, `volume_load`, `trainingMinutes`,
/// `findRecords`) — màn không tính gì mới:
/// - tên đã lưu ("Buổi tập" khi trống), ngày, phút ƯỚC LƯỢNG (dấu ~), volume
///   đã lưu theo đơn vị tạ, gắng sức của buổi, cờ kỷ lục;
/// - từng bài theo thứ tự: set đã làm, set nặng nhất, volume của bài, từng set
///   (khởi động đánh dấu, không bỏ; bài giữ tư thế theo giây);
/// - kỷ lục: so với các buổi TRƯỚC nó trong lịch sử đang có — và nói rõ cửa sổ;
/// - xoá: hỏi lại như hàng của lịch sử (`HistoryBook.delete`), xong thì đóng.
///
/// Trạng thái: chưa đọc lịch sử → đang tải; buổi không còn (xoá ở máy này hay
/// nơi khác, ra khỏi cửa sổ, không phải của người đang đăng nhập) → nói thẳng.
struct SessionDetailView: View {
  let book: HistoryBook
  let id: String

  @Environment(\.dismiss) private var dismiss
  @Environment(\.weightUnit) private var unit
  @Environment(\.locale) private var locale
  @State private var confirmingDelete = false
  @State private var correcting: SessionDetail?
  @State private var deleteFailed = false

  var body: some View {
    content
      .navigationTitle(Text(shortTitle))
      .ascndPage()
      .navigationBarTitleDisplayMode(.large)
      .toolbar {
        if case .ready(let d) = book.detail(id) {
          if book.canCorrect, !d.exercises.isEmpty {
            ToolbarItem(placement: .primaryAction) {
              Button(String(localized: "sd.correct")) { correcting = d }
            }
          }
          ToolbarItem(placement: .primaryAction) {
            Button(role: .destructive) {
              confirmingDelete = true
            } label: {
              Image(systemName: "trash")
            }
            .accessibilityLabel(Text(String(localized: "history.delete.confirm")))
          }
        }
      }
      .sheet(item: $correcting) { CorrectSessionSheet(book: book, detail: $0) }
      .alert(
        String(localized: "history.delete.title"), isPresented: $confirmingDelete
      ) {
        Button(String(localized: "history.delete.confirm"), role: .destructive) {
          Task { await delete() }
        }
        Button(String(localized: "common.cancel"), role: .cancel) {}
      } message: {
        Text(String(format: String(localized: "history.delete.message"), title))
      }
      .alert(String(localized: "async.error.generic"), isPresented: $deleteFailed) {
        Button(String(localized: "common.ok"), role: .cancel) {}
      }
  }

  private var title: String {
    if case .ready(let d) = book.detail(id), let t = d.title { return WorkoutHistoryView.fullName(t) }
    return String(localized: "sd.title.fallback")
  }

  /// Tên lớn trên trang chỉ một dòng nên lấy phần đầu ("Full Body B"), như ở danh sách; phần sau dấu gạch nằm trong thẻ (23/12).
  private var shortTitle: String {
    if case .ready(let d) = book.detail(id), let t = d.title { return WorkoutHistoryView.shortName(t) }
    return title
  }

  private var titleRest: String? {
    guard title.hasPrefix(shortTitle) else { return nil }
    let rest = title.dropFirst(shortTitle.count).trimmingCharacters(in: CharacterSet(charactersIn: " —"))
    return rest.isEmpty ? nil : rest
  }

  @ViewBuilder private var content: some View {
    switch book.detail(id) {
    case .loading:
      DSLoadingView(message: String(localized: "history.loading"))
    case .notFound:
      DSEmptyState(
        systemImage: "questionmark.folder", title: String(localized: "sd.notFound"),
        message: String(localized: "sd.notFound.hint"))
    case .ready(let d):
      PaperList {
        Section { summary(d) }
        ForEach(Array(d.exercises.enumerated()), id: \.offset) { _, e in
          Section {
            ForEach(Array(e.sets.enumerated()), id: \.offset) { _, s in
              setRow(s, sessionSource: d.sessionRpe == nil ? nil : d.sessionRpeSource)
            }
          } header: {
            exerciseHeader(e)
          }
        }
        if !d.records.isEmpty {
          Section {
            ForEach(Array(d.records.enumerated()), id: \.offset) { _, r in
              recordRow(r)
            }
          } header: {
            Text("sd.records")
          } footer: {
            // Cửa sổ so sánh phải được nói ra: lúc chốt RN so với 400 buổi.
            Text(String(localized: "sd.records.window \(d.comparedSessions) \(HistoryBook.windowDays)")).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
      }
    }
  }

  // MARK: - Đầu màn

  /// Thẻ tóm tắt (Kiệt 15/12: "làm lại cho đỡ loạn, dễ đọc, clean"): một số chính (khối lượng)
  /// với huy hiệu kỷ lục ở góc, ba số phụ chia cột đều, và MỘT dòng phụ cho gắng sức / nguồn
  /// RPE / set khởi động — trước đây là bốn số lệch cột cộng một hàng nhãn rời.
  private func summary(_ d: SessionDetail) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      if let rest = titleRest {
        Text(verbatim: rest).font(DS.TextStyle.headline).fixedSize(horizontal: false, vertical: true)
      }
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: Self.when(d.at.date))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Spacer(minLength: DS.Spacing.sm)
        if d.prDetected {
          Label(String(localized: "sd.pr.badge"), systemImage: "trophy.fill")
            .font(DS.TextStyle.caption.weight(.semibold))
            .foregroundStyle(DS.Color.readinessYellow.swiftUI)
            .padding(.horizontal, DS.Spacing.sm)
            .padding(.vertical, 3)
            .background(DS.Color.readinessYellow.swiftUI.opacity(0.14), in: Capsule())
            .accessibilityLabel(Text(String(localized: "history.pr")))
        }
      }

      if let v = d.volumeKg, v > 0 {
        VStack(alignment: .leading, spacing: 2) {
          HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: unit.volume(Double(v)).formatted(.number.locale(.app)))
              .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
              .lineLimit(1)
              .minimumScaleFactor(0.6)
            Text(verbatim: unit.label)
              .font(DS.TextStyle.headline)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Text(String(localized: "sd.volume.total"))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        .accessibilityElement(children: .combine)
      }

      HStack(spacing: 0) {
        stat(String(localized: "summary.sets"), "\(d.completedSets)")
        statDivider
        stat(String(localized: "summary.exercises"), "\(d.exercises.count)")
        if let m = d.estimatedMinutes {
          statDivider
          // Dấu ~: ƯỚC LƯỢNG từ set, không phải số đo.
          stat(String(localized: "sd.minutes.short"), "~\(m)", a11y: String(localized: "sd.minutes"))
        }
      }
      .padding(.vertical, DS.Spacing.sm)
      .background(DS.Color.secondary.swiftUI.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

      if let line = footnote(d) {
        Label {
          Text(verbatim: line)
        } icon: {
          Image(systemName: "gauge.with.dots.needle.50percent")
        }
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .padding(.vertical, DS.Spacing.xs)
  }

  /// "Gắng sức 7 · Chưa xác minh · + 2 set khởi động" — một dòng phụ, `nil` khi không có gì.
  private func footnote(_ d: SessionDetail) -> String? {
    var parts: [String] = []
    if let rpe = d.sessionRpe {
      parts.append(String(localized: "sd.effort \(rpe)"))
      parts.append(rpeSourceLabel(d.sessionRpeSource))
    }
    if d.warmupSets > 0 { parts.append(String(localized: "sd.warmupCount \(d.warmupSets)")) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// Buổi ghi bù đóng dấu đúng 12:00:00 trưa (`WorkoutSessionRecord.stamp`) vì không ai biết giờ thật: chỉ hiện
  /// ngày, không bịa ra "12:00" (22/12).
  static func when(_ date: Date, calendar: Calendar = LocalDate.gregorian) -> String {
    let c = calendar.dateComponents([.hour, .minute, .second], from: date)
    let day = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).locale(.app)
    return date.formatted(c.hour == 12 && c.minute == 0 && c.second == 0 ? day : day.hour().minute())
  }

  private var statDivider: some View {
    Rectangle()
      .fill(DS.Color.mutedForeground.swiftUI.opacity(0.25))
      .frame(width: 1, height: 28)
      .accessibilityHidden(true)
  }

  private func rpeSourceLabel(_ source: String) -> String {
    switch source {
    case "actual": String(localized: "rpe.source.actual")
    case "self_reported": String(localized: "rpe.source.self_reported")
    case "planned": String(localized: "rpe.source.planned")
    default: String(localized: "rpe.source.unknown")
    }
  }

  /// Một ô số trong hàng ba cột đều nhau.
  private func stat(_ label: String, _ value: String, a11y: String? = nil) -> some View {
    VStack(spacing: 2) {
      Text(verbatim: value)
        .font(DS.TextStyle.title2.monospacedDigit())
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(verbatim: label)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: "\(value) \(a11y ?? label)"))
  }

  // MARK: - Bài

  private func exerciseHeader(_ e: SessionDetail.Exercise) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: DS.Spacing.sm) {
        Text(verbatim: e.name).font(DS.TextStyle.headline).textCase(nil)
        // Kỹ thuật của bài (Kiệt 17/12): FST-7 ở đầu bài, drop set ở từng lần hạ.
        if e.usedFST7 { TechniqueBadge(text: "FST-7") }
      }
      Text(verbatim: exerciseMeta(e))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .textCase(nil)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  /// "3 set · nặng nhất 60 kg × 8 · 1.440 kg".
  private func exerciseMeta(_ e: SessionDetail.Exercise) -> String {
    var parts = [
      e.workingSets == 1 ? String(localized: "sd.sets.one") : String(localized: "sd.sets.other \(e.workingSets)"),
    ]
    if let w = e.topWeightKg, let r = e.topReps {
      // Bài tay không: "nặng nhất 0 kg × 10" đọc sai, nên nói số rep. Bài giữ tư thế (0 rep) thì từng hàng đã có giây.
      if w > 0 {
        parts.append(String(localized: "sd.top \(load(w)) \(r)"))
      } else if r > 0 {
        parts.append(String(localized: "sd.top.reps \(r)"))
      }
    }
    if e.volumeKg > 0 { parts.append("\(unit.volume(Double(e.volumeKg)).formatted(.number.locale(.app))) \(unit.label)") }
    return parts.joined(separator: " · ")
  }

  /// `sessionSource`: nguồn RPE đã ghi trong thẻ trên cùng. Set nào cùng nguồn thì không nhắc lại ở từng hàng (23/12).
  private func setRow(_ s: SessionDetail.SetLine, sessionSource: String?) -> some View {
    HStack {
      if s.technique == .drop {
        // Lần hạ tạ: thụt vào dưới set chính, mũi tên + "Drop 1".
        Image(systemName: "arrow.turn.down.right")
          .font(DS.TextStyle.caption.weight(.semibold))
          .foregroundStyle(WorkoutsHomeView.accent)
          .frame(minWidth: 24, alignment: .leading)
          .accessibilityHidden(true)
      } else if let n = s.number {
        Text(verbatim: "\(n)")
          .font(DS.TextStyle.caption.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(minWidth: 24, alignment: .leading)
      } else {
        // Khởi động: ngọn lửa như màn ghi buổi; chữ "Khởi động" ở cuối hàng nói phần còn lại.
        Image(systemName: "flame.fill")
          .font(DS.TextStyle.caption)
          .foregroundStyle(WorkoutsHomeView.accent)
          .frame(minWidth: 24, alignment: .leading)
          .accessibilityHidden(true)
      }
      Text(verbatim: setText(s)).font(DS.TextStyle.body.monospacedDigit())
      if s.technique == .drop {
        TechniqueBadge(text: String(localized: "ws.drop.n \(s.dropStep ?? 1)"))
      }
      Spacer()
      if s.warmup {
        Text("summary.warmup")
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      if let rpe = s.rpe {
        VStack(alignment: .trailing, spacing: 1) {
          Text(verbatim: "RPE \(rpe)")
            .font(DS.TextStyle.caption.monospacedDigit())
          if s.rpeSource != sessionSource {
            Text(rpeSourceLabel(s.rpeSource))
              .font(DS.TextStyle.caption)
          }
        }
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// Set giữ tư thế theo giây; tạ / rep không đọc được thì "—" ở ô ấy.
  private func setText(_ s: SessionDetail.SetLine) -> String {
    if let d = s.durationSec, (s.reps ?? 0) == 0 { return "\(d)s" }
    let reps = s.reps.map(String.init) ?? "—"
    guard let w = s.weightKg else { return "— × \(reps)" }
    return w > 0 ? "\(load(w)) × \(reps)" : reps
  }

  private func load(_ kg: Double) -> String { unit.localizedLoad(kg, locale: locale) ?? unit.load(kg) }

  // MARK: - Kỷ lục

  private func recordRow(_ r: PersonalRecord) -> some View {
    HStack {
      Image(systemName: "trophy.fill").foregroundStyle(DS.Color.readinessYellow.swiftUI).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: r.exercise).font(DS.TextStyle.body)
        Text(verbatim: recordText(r))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .accessibilityElement(children: .combine)
  }

  private func recordText(_ r: PersonalRecord) -> String {
    switch r.kind {
    case .weight:
      return String(localized: "sd.record.weight \(load(r.value)) \(load(r.previous))")
    case .reps:
      let at = r.atWeight.map { load($0) } ?? String(localized: "sd.bodyweight")
      return String(localized: "sd.record.reps \(Int(r.value)) \(at) \(Int(r.previous))")
    }
  }

  private func delete() async {
    do throws(HistoryBook.DeleteRefusal) {
      try await book.delete(id)
      dismiss()
    } catch {
      // `notFound`: buổi đã biến (xoá ở nơi khác) — không báo, như hàng của lịch sử.
      if case .storage = error { deleteFailed = true } else { dismiss() }
    }
  }
}

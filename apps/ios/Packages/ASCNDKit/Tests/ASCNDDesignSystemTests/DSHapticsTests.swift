import ASCNDDesignSystem
import Testing

/// Bảng rung ngữ nghĩa (MOTION_SYSTEM.md §3): đủ 14 sự kiện, mỗi sự kiện
/// đúng loại rung; trạng thái trung gian không bao giờ rung `.success`;
/// hai mốc hoàn thành cùng lúc chỉ rung một lần. Chỉ test bảng (thuần) —
/// hardware không test được (rung không phát trên simulator).
struct DSHapticsTests {
  @Test func allFourteenEventsMapToExpectedFeedback() {
    let expected: [(DSHapticEvent, DSHapticFeedback)] = [
      (.button, .impact(weight: .light, intensity: 0.5)),
      (.selection, .selection),
      (.tab, .selection),
      (.toggle, .impact(weight: .light, intensity: 0.6)),
      (.snap, .alignment),
      (.workoutStarted, .impact(weight: .heavy, intensity: 0.9)),
      (.setCompleted, .impact(weight: .medium, intensity: 0.7)),
      (.restCompleted, .impact(weight: .medium, intensity: 0.8)),
      (.workoutCompleted, .success),
      (.goalCompleted, .success),
      (.xpCoin, .impact(weight: .light, intensity: 0.4)),
      (.achievement, .success),
      (.validationError, .error),
      (.destructive, .warning),
    ]
    #expect(DSHapticEvent.allCases.count == 14, "đủ 14 sự kiện §3, không thừa không thiếu")
    #expect(expected.count == 14)
    for (event, feedback) in expected {
      #expect(DSHaptics.feedback(for: event) == feedback, "\(event)")
    }
  }

  @Test func intermediateStatesNeverGetSuccess() {
    #expect(DSHaptics.feedback(for: .setCompleted) != .success, "xong set chưa phải xong buổi")
    #expect(DSHaptics.feedback(for: .xpCoin) != .success, "nhận XP không phải hoàn thành")
    #expect(DSHaptics.feedback(for: .restCompleted) != .success, "hết giờ nghỉ chỉ là tín hiệu đi")
  }

  @Test func restCompletedAutoStartExtraIsSuccessOnlyOnDemand() {
    #expect(DSHaptics.restCompletedAutoStartExtra == .success)
    #expect(DSHaptics.feedback(for: .restCompleted) == .impact(weight: .medium, intensity: 0.8))
  }

  @Test func peekFeedbackSplitsMilestoneFromRoutineCoin() {
    #expect(
      DSHaptics.peekFeedback(allDone: true) == .success,
      "xong hết việc của ngày là mốc mục tiêu")
    #expect(
      DSHaptics.peekFeedback(allDone: true) == DSHaptics.feedback(for: .goalCompleted))
    #expect(
      DSHaptics.peekFeedback(allDone: false) == .impact(weight: .light, intensity: 0.4),
      "xu về thường chỉ tick nhẹ, không rung .success")
    #expect(
      DSHaptics.peekFeedback(allDone: false) == DSHaptics.feedback(for: .xpCoin))
  }

  @Test func simultaneousCompletionsFireSuccessOnce() {
    #expect(
      DSHaptics.coalescedFeedbacks(for: [.goalCompleted, .workoutCompleted]) == [.success],
      "mục tiêu xong trong buổi tập: một rung success, không hai")
    #expect(DSHaptics.coalescedFeedbacks(for: [.button, .button]) == [.impact(weight: .light, intensity: 0.5)])
  }

  @Test func distinctFeedbacksAreAllKeptInOrder() {
    #expect(
      DSHaptics.coalescedFeedbacks(for: [.button, .selection]) ==
        [.impact(weight: .light, intensity: 0.5), .selection])
    #expect(
      DSHaptics.coalescedFeedbacks(for: [.setCompleted, .restCompleted]) ==
        [.impact(weight: .medium, intensity: 0.7), .impact(weight: .medium, intensity: 0.8)],
      "hai impact khác cường độ là hai rung khác nhau")
  }

  /// Quét Phase 3 (Task 6): `.success` chỉ ở mốc hoàn thành thật — mọi sự
  /// kiện còn lại đều không map tới `.success`, kể cả các sự kiện hay bị
  /// nhầm (xong set, hết giờ nghỉ, nhận XP/xu, nhấn nút, chọn, kéo tới
  /// điểm dừng). Ai thêm sự kiện mới vào bảng mà map nhầm sang `.success`
  /// thì test này đỏ.
  @Test func onlyRealCompletionsMapToSuccess() {
    let successEvents = DSHapticEvent.allCases.filter { DSHaptics.feedback(for: $0) == .success }
    #expect(
      Set(successEvents) == [.workoutCompleted, .goalCompleted, .achievement],
      "chỉ ba mốc hoàn thành thật được rung .success, còn: \(successEvents)")
    #expect(
      DSHaptics.feedback(for: .setCompleted) != .success
        && DSHaptics.feedback(for: .restCompleted) != .success
        && DSHaptics.feedback(for: .xpCoin) != .success
        && DSHaptics.feedback(for: .button) != .success
        && DSHaptics.feedback(for: .selection) != .success
        && DSHaptics.feedback(for: .snap) != .success)
  }
}

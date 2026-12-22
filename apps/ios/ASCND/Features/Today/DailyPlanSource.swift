import ASCNDCore
import Foundation
import Observation

/// Việc chính của hôm nay cho MỘT phiên (#527 GĐ1): dựng đầu vào từ kế hoạch
/// thật (`WorkoutFlow`), Gains, phục hồi và đạm; chạy `DailyPlan.decide`; đẩy kết
/// quả lên `AppServices.dailyPlan` để widget và lời nhắc đọc CÙNG kết quả với
/// Today — không có ba cách chọn hành động riêng.
@MainActor @Observable
final class DailyPlanSource {
  let userId: String
  private(set) var result = DailyPlan.Result(action: .loading, reason: .none)
  private(set) var input: DailyPlan.Input?

  @ObservationIgnored private var recovery: DailyPlan.Recovery?
  @ObservationIgnored private var proteinLeftG: Int?
  @ObservationIgnored private var ill = false
  @ObservationIgnored private var dataDate: LocalDate?
  /// Đêm qua ngủ ít (Hôm nay đặt, cùng số với Koa): mời thêm bản nhẹ hơn (2.1, 22/12).
  @ObservationIgnored var sleptShort = false

  init(userId: String) {
    self.userId = userId
  }

  /// "Giữ lịch như cũ": không hỏi lại buổi bù trong ngày ấy (máy này).
  static func declineReflow(userId: String, on date: LocalDate) {
    UserDefaults.standard.set(date.description, forKey: "ascnd_reflow_declined.\(userId)")
  }

  static func declinedReflow(userId: String) -> LocalDate? {
    UserDefaults.standard.string(forKey: "ascnd_reflow_declined.\(userId)").flatMap(LocalDate.init)
  }

  /// Đọc lại phục hồi + đạm (mở Today, kéo làm mới, ghi bữa / ngủ xong).
  func reloadData(services: AppServices, profile: Profile?, flow: WorkoutFlow) async {
    let date = flow.today.today
    let data = await services.loadDailyPlanData(userId: userId, date: date, profile: profile)
    recovery = data.recovery
    proteinLeftG = data.proteinLeftG
    ill = data.ill
    dataDate = date
    recompute(services: services, flow: flow)
  }

  /// Dựng lại kết quả từ thứ đang có (kế hoạch / buổi / Gains vừa đổi).
  func recompute(services: AppServices, flow: WorkoutFlow) {
    let today = flow.today
    let date = today.today
    let library = today.plan == nil ? nil : today.library
    // Buổi đang dở: đã tick, chưa chốt, của hôm nay.
    let active: WorkoutTemplate? = flow.session.flatMap { s in
      guard s.phase == .active, s.plan.date == date, let id = s.plan.templateId else { return nil }
      return library?.templates.first { $0.id == id }
    }
    // Buổi đã ghi hôm nay; buổi vừa chốt ở máy này mà server chưa trả về cũng tính.
    var done = today.templatesDoneToday
    if let s = flow.session, s.plan.date == date, case .finished = s.phase, let local = s.plan.templateId?.lowercased(),
      !done.contains(local)
    {
      // Server chưa trả buổi nào hôm nay: `templatesDoneToday` chỉ là giả định — thay
      // bằng buổi thật vừa chốt. Server đã có buổi khác, hay chính buổi này nhưng ghi tay nên không mang mẫu: cộng thêm,
      // để Hôm nay thôi mời "Bắt đầu" buổi mà tab Tập luyện đã ghi là xong (22/12).
      done = today.sessionIdsToday.isEmpty ? [local] : done + [local]
    }
    let gains = services.koaGainsNow.flatMap { $0.userId == userId ? $0 : nil }
    // "Quay lại" chỉ tính các ngày TRƯỚC hôm nay — một định nghĩa chung (`daysOffBeforeToday`, D3).
    let daysOff = gains.map {
      $0.state.daysOffBeforeToday(
        trainedToday: !done.isEmpty, restToday: library.map { KoaGains.Week($0).isRest(date) } ?? false)
    }
    let illToday = dataDate == date && ill
    let pause = services.koaPause(userId: flow.today.userId, today: date)
    // Dời lịch thông minh (29/11): buổi lỡ hôm qua → hôm nay, nếu hôm nay trống và chưa "Giữ lịch như cũ".
    let reflow = Reflow.proposal(
      today: date, snapshot: library, trained: today.trained, pause: pause,
      declinedToday: Self.declinedReflow(userId: userId) == date,
      caution: illToday ? .rest(.ill) : nil)
    let input = DailyPlan.input(
      date: date, library: library, active: active, doneToday: done, daysOff: daysOff,
      recovery: dataDate == date ? recovery : nil, proteinLeftG: dataDate == date ? proteinLeftG : nil,
      pause: pause, lastSession: gains?.state.lastSession, reflow: reflow, ill: illToday, sleptShort: sleptShort)
    self.input = input
    services.trainingCaution = (userId, date, input.caution)
    var result = DailyPlan.decide(input)
    #if DEBUG
      // Kiểm giao diện của từng trạng thái trên simulator: mở app với
      // `SIMCTL_CHILD_ASCND_DEBUG_DAILYPLAN=<tên>`. Chỉ bản Debug.
      if let name = ProcessInfo.processInfo.environment["ASCND_DEBUG_DAILYPLAN"],
        let fixture = Self.debugFixture(name, date: date, sleptShort: sleptShort)
      {
        result = fixture
      }
    #endif
    let changed = result != self.result || services.dailyPlan?.date != date
    if result != self.result { self.result = result }
    services.dailyPlan = (userId, date, result)
    if changed { services.dailyPlanChanged() }
  }

  #if DEBUG
    static func debugFixture(_ name: String, date: LocalDate, sleptShort: Bool = false) -> DailyPlan.Result? {
      let chest = DailyPlan.Session(templateId: "debug-chest", name: "Chest day", minutes: 35)
      let back = DailyPlan.Session(templateId: "debug-back", name: "Back day", minutes: 35)
      let tomorrow = date.adding(days: 1)
      switch name {
      case "planned":
        return .init(
          action: .start(chest), reason: .planned,
          alternatives: (sleptShort ? [.lighter] : []) + [.postpone(to: tomorrow), .makeRest])
      case "low":
        let signals: [DailyPlan.Signal] = [.shortSleep(minutes: 310, target: 480), .lowHRV(percentBelow: 18)]
        return .init(action: .start(chest), reason: .lowRecovery(signals), alternatives: [.lighter, .postpone(to: tomorrow)])
      case "rest": return .init(action: .recovery, reason: .restDay, alternatives: [.logFree])
      case "ill": return .init(action: .recovery, reason: .ill, alternatives: [.postpone(to: tomorrow), .makeRest])
      case "missed":
        return .init(action: .start(chest), reason: .missedOnce, alternatives: [.postpone(to: tomorrow), .makeRest])
      case "makeup":
        return .init(action: .start(chest), reason: .makeUp(from: date.adding(days: -1)), alternatives: [.keepPlan])
      case "fresh":
        return .init(action: .comeback(back), reason: .freshStart(.weekStart, daysOff: 10), alternatives: [.fullSession, .viewPlan])
      case "comeback":
        return .init(action: .comeback(back), reason: .returning(daysOff: 5), alternatives: [.lighter, .viewPlan])
      case "comeback-week":
        return .init(action: .comeback(back), reason: .returning(daysOff: 10), alternatives: [.fullSession, .viewPlan])
      case "comeback-long":
        return .init(action: .comeback(back), reason: .returning(daysOff: 30), alternatives: [.fullSession, .viewPlan])
      case "done": return .init(action: .postWorkoutMeal, reason: .proteinLeft(grams: 86), alternatives: [.viewSession])
      case "none": return .init(action: .setUpWeek, reason: .noSchedule, alternatives: [.logFree])
      case "next":
        return .init(action: .nextSession(date: date.adding(days: 2), session: back), reason: .nextOn(date.adding(days: 2)))
      default: return nil
      }
    }
  #endif
}

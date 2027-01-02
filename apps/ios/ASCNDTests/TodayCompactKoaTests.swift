import ASCNDCore
import Foundation
import Testing

@testable import ASCND

/// Koa nhỏ ở đầu Hôm nay không cau có (#802, 04/11) — trừ mệt / lo, Kiệt chọn hiện (20/11, KOA-T14).
@MainActor
@Suite struct TodayCompactKoaTests {
  @Test func compactKoaShowsNoFrown() {
    // `curl` (cầm tạ gồng sức, đợi tập): trước là `warmup`, gộp ở KOA-T29
    for e: KoaEmotion.Emotion in [.sad, .oops, .curl] {
      #expect(TodayDayBlock.compactEmotion(e) == .idle, "\(e)")
    }
  }

  @Test func compactKoaKeepsHappyFaces() {
    for e: KoaEmotion.Emotion in [.idle, .happy, .celebrate, .proud, .rested, .sleep, .hat, .tired, .worry, .recover, .drowsy] {
      #expect(TodayDayBlock.compactEmotion(e) == e, "\(e)")
    }
  }

  /// KOA-T48: chỉ đổi nét mặt (vui → mừng khi xu về, lịch "bơm" → tự hào) thì GIỮ hình — mặt có tween;
  /// đổi dáng / đồ thì đổi hình (mờ chéo), vì dáng chưa có tween.
  @Test func faceOnlyChangesKeepTheFigure() {
    #expect(TodayDayBlock.look(.idle) == TodayDayBlock.look(.celebrate))
    #expect(TodayDayBlock.look(.happy) == TodayDayBlock.look(.proud))
    #expect(TodayDayBlock.look(.idle) == TodayDayBlock.look(.worry))
  }

  @Test func poseOrOutfitChangesSwapTheFigure() {
    #expect(TodayDayBlock.look(.idle) != TodayDayBlock.look(.curl))
    #expect(TodayDayBlock.look(.idle) != TodayDayBlock.look(.tired))
    #expect(TodayDayBlock.look(.idle) == TodayDayBlock.look(.rested), "ngủ đủ không còn tự đội mũ len (21/12)")
  }

  /// Kiệt 21/12: mặt khác thường ở Hôm nay luôn kèm một câu — cả câu cho người dùng đọc lẫn chỗ hiện nó.
  @Test func everyUnusualFaceShowsALine() {
    for r: KoaMood.Reason in [
      .shortSleep, .rested, .recovery, .welcomeBack, .allDone, .night, .windDown, .birthday, .pump, .ill,
      .midSession, .walked,
    ] {
      #expect(TodayDayBlock.showsStateLine(.init(emotion: .idle, reason: r), record: false), "\(r)")
    }
    #expect(!TodayDayBlock.showsStateLine(.init(emotion: .idle, reason: .calm), record: false))
    // Tạm nghỉ: thẻ nghỉ ngay dưới nói ngày tập lại.
    #expect(!TodayDayBlock.showsStateLine(.init(emotion: .recover, reason: .paused), record: false))
    #expect(!TodayDayBlock.showsStateLine(.init(emotion: .happy, reason: .doneEarlier), record: false))
  }

  /// 22/12: ba kiểu nghỉ là ba câu; "hồi phục cũng là tập" không nói với người ốm.
  @Test func threeKindsOfRestThreeLines() throws {
    func say(_ r: KoaMood.Reason, _ plan: DailyPlan.Result? = nil, _ q: QuestDay = .training) -> String? {
      KoaToday.line(.init(emotion: .recover, reason: r), signals: nil, plan: plan, questDay: q)
    }
    let back = LocalDate("2026-12-25")!
    let paused = DailyPlan.Result(action: .recovery, reason: .paused(until: back))
    let dated = try #require(say(.paused, paused))
    #expect(dated.contains(TodayPlanHero.day(back)), "có ngày hẹn: \(dated)")
    #expect(Set([say(.recovery), say(.ill), dated, say(.paused)]).count == 4)
    #expect(say(.allDone) != say(.allDone, nil, .rest), "ngày nghỉ xong hết thì mừng vì đã nghỉ")
    for r: KoaMood.Reason in [.midSession, .walked, .doneEarlier] { #expect(say(r)?.isEmpty == false, "\(r)") }
  }

  /// 22/12: widget không bao giờ trống câu vào ngày yên, và không mang câu "ghi bên dưới" của Hôm nay.
  @Test func theWidgetAlwaysHasALine() {
    for l: MascotLine.Line in [.silent, .praise, .ask(.meal), .notice(win: .sleep, gap: .water)] {
      #expect(!TodayDayBlock.widgetLine(l).isEmpty, "\(l)")
    }
    #expect(TodayDayBlock.widgetLine(.silent) != String(localized: "today.koa.greet"))
  }

  /// 22/12: mắt sao một giờ tính từ lúc xong LẦN ĐẦU trong ngày; số liệu chớp mất không làm ăn mừng lại.
  @Test func theDoneMarkIsSetOncePerDay() {
    let user = "done-mark-test"
    defer { UserDefaults.standard.removeObject(forKey: KoaDoneMark.key(user)) }
    UserDefaults.standard.removeObject(forKey: KoaDoneMark.key(user))
    let day = LocalDate("2026-12-22")!
    let at = EpochMillis(1_800_000_000_000)
    let later = EpochMillis(at.millis + 90 * 60_000)
    #expect(KoaDoneMark.minutes(userId: user, today: day, now: at) == nil)
    KoaDoneMark.note(userId: user, today: day, now: at)
    KoaDoneMark.note(userId: user, today: day, now: later)
    #expect(KoaDoneMark.minutes(userId: user, today: day, now: later) == 90)
    #expect(KoaDoneMark.minutes(userId: user, today: day.adding(days: 1), now: later) == nil)
  }

  /// 22/12: mỗi loại thưởng một câu; "đã vào chuỗi" không còn.
  @Test func everyRewardSaysWhatItIsFor() {
    func line(_ source: String) -> String {
      KoaPeekHost.line(.init(id: 1, userId: "u", amount: 10, seen: true, quest: nil, source: source))
    }
    #expect(Set([line("overload"), line("explore"), line(KoaWeek.key), line("streak")]).count == 4)
  }
}

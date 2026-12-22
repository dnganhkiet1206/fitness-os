import ASCNDCore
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
    for r: KoaMood.Reason in [.shortSleep, .rested, .recovery, .welcomeBack, .allDone, .night, .windDown, .birthday, .pump] {
      #expect(TodayDayBlock.showsStateLine(.init(emotion: .idle, reason: r), record: false), "\(r)")
    }
    #expect(!TodayDayBlock.showsStateLine(.init(emotion: .idle, reason: .calm), record: false))
  }
}

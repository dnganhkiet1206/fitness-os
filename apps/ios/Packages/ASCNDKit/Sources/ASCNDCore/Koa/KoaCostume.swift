import Foundation

/// Clothes Koa wears on one kind of page only. They are drawn by `tools/koa-wardrobe/costume.py`, are never sold, and never
/// appear in Koa's room. Koa is dressed for what the page is about, always in a complete outfit.
///
/// Đồ theo trang (Kiệt 24/12). Trang nói về một việc (ngủ, ăn, giáo án): đồ của việc ấy. Trang nói về thành quả: đồ lên bục
/// nhận huy chương. Luôn đủ bộ: Koa để trần chỉ đeo huy chương hay khăn trông như vẽ dở, Kiệt không duyệt.
public enum KoaCostume: String, Sendable, CaseIterable {
  case bedtime, doctor, lab, cook, chef, grocer, coach, tailor, model, lifter
  case podium, champion, gala, training, cosy

  public var pieces: KoaFlags.Worn {
    switch self {
    case .bedtime: [.head: "nightcap", .top: "pajama", .bottom: "pajama", .shoes: "slipper"]
    case .doctor: [.top: "coat", .bottom: "jogger", .shoes: "sneaker", .back: "steth"]
    case .lab: [.head: "goggles", .top: "coat", .bottom: "jogger", .shoes: "sneaker"]
    case .cook: [.top: "tee", .bottom: "jogger", .shoes: "sneaker", .back: "apron"]
    case .chef: [.head: "chef", .top: "chef", .bottom: "jogger", .shoes: "sneaker", .back: "apron"]
    case .grocer: [.top: "polo", .bottom: "jogger", .shoes: "sneaker", .back: "grocer"]
    case .coach: [.head: "coach", .top: "polo", .bottom: "coach", .shoes: "runner", .back: "whistle"]
    case .tailor: [.top: "polo", .bottom: "coach", .shoes: "sneaker", .back: "tape"]
    case .model: [.head: "shades", .top: "jersey", .bottom: "split", .shoes: "runner"]
    case .lifter: [.head: "band", .top: "lifter", .bottom: "lifter", .shoes: "lifter", .hand: "wrap"]
    case .podium: [.top: "track", .bottom: "track", .shoes: "sneaker", .back: "medal"]
    case .champion: [.top: "podium", .bottom: "podium", .shoes: "runner", .back: "medal"]
    case .gala: [.top: "suit", .bottom: "suit", .shoes: "oxford", .back: "bow"]
    case .training: [.top: "train", .bottom: "short", .shoes: "runner", .back: "towel"]
    case .cosy: [.top: "knit", .bottom: "jogger", .shoes: "slipper"]
    }
  }
}

extension KoaSpot {
  /// What Koa wears here.
  public var costume: KoaCostume {
    switch self {
    case .sleep: .bedtime
    case .biometrics: .doctor
    case .supplements: .lab
    case .nutrition: .cook
    case .mealPlans: .chef
    case .grocery: .grocer
    case .measurements: .tailor
    case .photos: .model
    case .history, .templates, .weekFresh, .firstSession, .swapExercise, .welcome, .planReady, .comeback: .coach
    case .journey, .record: .lifter
    case .weekSome, .summary, .progress: .training
    case .weekDone, .rankUp, .summaryRankUp: .podium
    case .monthDone, .rank: .champion
    case .yearDone: .gala
    case .monthQuiet, .yearQuiet: .cosy
    }
  }
}

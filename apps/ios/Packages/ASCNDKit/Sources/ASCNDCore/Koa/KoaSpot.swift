import Foundation

/// Every place in the app where Koa appears, and how Koa looks there. One Koa per screen, and no two places share the
/// same face, pose and gesture: the look says what the place is for. The side Koa stands on also changes from day to day
/// where the pose allows it, and stays put for a whole day so the page never shuffles under the finger.
///
/// Mỗi nơi một Koa (Kiệt 22/12): một màn chỉ có một Koa; mỗi chỗ một nét mặt, một dáng riêng, một đồ vật đúng việc của
/// chỗ ấy; bên đứng đổi theo ngày. Kiểm bằng `KoaSpotTests`.
public enum KoaSpot: String, Sendable, Hashable, CaseIterable {
  // trang chưa có gì
  case measurements, photos, sleep, biometrics, nutrition, grocery, mealPlans, supplements, history, templates
  // tuần của Koa
  case weekDone, weekSome, weekFresh
  // tiến bộ
  case journey, monthDone, monthQuiet, yearDone, yearQuiet, progress, rank
  // buổi tập
  case summary, summaryRankUp, record, firstSession, swapExercise
  // gặp gỡ
  case welcome, planReady, comeback, rankUp

  /// How Koa looks: face, body pose, and arm gesture. The gesture never replaces the face here.
  ///
  /// Nét mặt, tư thế, cử chỉ tay. Cử chỉ không thay nét mặt.
  public struct Look: Sendable, Hashable {
    public let expression: KoaFlags.Expression
    public let pose: KoaFlags.Pose
    public let gesture: KoaGesture?

    init(_ expression: KoaFlags.Expression, _ pose: KoaFlags.Pose = .idle, _ gesture: KoaGesture? = nil) {
      self.expression = expression
      self.pose = pose
      self.gesture = gesture
    }
  }

  /// Which side of the scene Koa stands on; the speech bubble and the thing the page is about take the other side.
  /// Koa is always drawn whole, standing on the ground. A head sticking out from behind a card was removed from the app
  /// (Kiệt 23/12/2026).
  ///
  /// Koa đứng bên nào của cảnh; bóng thoại và đồ vật ở bên kia. Koa luôn đủ người, đứng trên sàn.
  public enum Layout: String, Sendable, Hashable, CaseIterable {
    case left, right
  }

  public var look: Look {
    switch self {
    // Chống hông, chăm chú đọc vạch thước.
    case .measurements: Look(.focus, .idle, .hips)
    // Chống hông, nhướng mày tạo dáng trước ống kính.
    case .photos: Look(.smug, .idle, .hips)
    // Buồn ngủ, ngồi thụp.
    case .sleep: Look(.sleepy, .relaxing)
    // Ngồi yên, hít thở: nhịp tim đo lúc nghỉ.
    case .biometrics: Look(.meditate, .relaxing)
    // Nghiêng đầu ngẫm số.
    case .nutrition: Look(.content, .idle, .curious)
    // Đang đọc danh sách, chìa tay về phía nó.
    case .grocery: Look(.say1, .idle, .show)
    // Mắt sao trước bữa ngon.
    case .mealPlans: Look(.delighted, .idle, .cheer)
    // Điềm nhiên giới thiệu lọ của mình.
    case .supplements: Look(.content, .idle, .show)
    // Buổi đầu tiên sẽ nằm ở đây.
    case .history: Look(.happy, .lifting)
    // Nói chuyện với người dùng: cùng soạn bài nào.
    case .templates: Look(.happy, .idle, .hips)
    case .weekDone: Look(.roar, .idle, .taDa)
    case .weekSome: Look(.grin, .idle, .hips)
    case .weekFresh: Look(.surprised, .idle, .curious)
    // Gánh đòn tạ: hành trình là sức nâng lên theo thời gian.
    case .journey: Look(.roar, .idle, .rack)
    case .monthDone: Look(.happy, .idle, .cheer)
    case .monthQuiet: Look(.content, .idle, .hips)
    case .yearDone: Look(.delighted, .idle, .taDa)
    case .yearQuiet: Look(.warm, .relaxing)
    case .progress: Look(.warm, .idle, .hips)
    case .rank: Look(.confident, .idle, .taDa)
    // Vừa xong buổi: chống hông thở.
    case .summary: Look(.pant, .idle, .hips)
    case .summaryRankUp: Look(.roar, .idle, .cheer)
    // Gánh đúng mức tạ vừa lập kỷ lục.
    case .record: Look(.grin, .idle, .rack)
    case .firstSession: Look(.say2, .idle, .hey)
    case .swapExercise: Look(.say1, .idle, .curious)
    case .welcome: Look(.happy, .idle, .hey)
    // Không dùng mặt gồng sức ở đây: cỡ 60 điểm trông như cau mày (#802, 04/11).
    case .planReady: Look(.grin, .idle, .taDa)
    case .comeback: Look(.warm, .idle, .hey)
    case .rankUp: Look(.smug, .idle, .taDa)
    }
  }

  /// Sides that make sense: an arm held out must point at the page's thing, so those poses keep one side.
  ///
  /// Các bên hợp nghĩa. Dáng chìa tay phải chỉ vào đồ vật nên chỉ đứng một bên.
  public var layouts: [Layout] {
    switch look.gesture {
    // tay chìa về bên phải màn hình
    case .show: [.left]
    // giơ tay trái màn hình: tay ở phía ngoài, không đụng bóng thoại
    case .hey: [.left]
    default: [.left, .right]
    }
  }

  /// The layout for one day: steady all day, different places move on different days.
  ///
  /// Bố cục của một ngày. Cùng ngày thì giữ nguyên; mỗi nơi đổi vào ngày khác nhau.
  public func layout(on day: LocalDate) -> Layout {
    let all = layouts
    // băm có số cố định: `hashValue` của Swift đổi sau mỗi lần mở app
    let seed = "\(rawValue)\(day)".utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    // trộn thêm: hai ngày liền nhau chỉ khác chữ số cuối, băm trần cho cùng một kết quả cả tháng
    let mixed = (seed ^ (seed >> 33)) &* 0xff51_afd7_ed55_8ccd
    return all[Int((mixed ^ (mixed >> 33)) % UInt64(all.count))]
  }
}

import Foundation

extension BodyCheck {
  /// Why a photo gets no body-fat estimate. The app explains each one in its own words, so the person knows what to
  /// change. A refusal is better than a guess: a number for a cartoon or for a body under a coat would make every other
  /// number in the app look made up.
  ///
  /// Vì sao một ảnh không được ước tính % mỡ (Kiệt 23/12: chỉ nhận cơ thể thật; ảnh hoạt hình, dáng người không đủ hay
  /// bị quần áo che nhiều thì chỉ là đoán, làm mất niềm tin).
  public enum Rejection: String, Sendable, Hashable, CaseIterable {
    /// Hoạt hình, tranh vẽ, hình dựng máy tính, tượng, búp bê.
    case notReal = "not_real"
    case noPerson = "no_person"
    case manyPeople = "many_people"
    /// Chỉ thấy mặt, một tay, nửa người…: không thấy trọn thân từ vai tới hông.
    case partial
    /// Quần áo rộng hay nhiều lớp che mất dáng người.
    case covered
    /// Tối, mờ, xa, góc lạ, hoặc AI không đủ chắc.
    case unclear

    /// Lý do từ máy chủ; máy chủ cũ không gửi lý do thì coi là không rõ.
    public init(serverReason: String?) { self = serverReason.flatMap(Rejection.init(rawValue:)) ?? .unclear }
  }

  /// What the phone's own image recognition reports about a photo, before anything is sent. Scores are 0…1.
  ///
  /// Những gì bộ nhận diện có sẵn trên máy thấy trong ảnh, trước khi gửi đi.
  public struct PhotoSignals: Sendable, Hashable {
    /// Một dáng người tìm thấy: độ chắc của khớp vai, khớp hông, và chiều cao so với ảnh.
    public struct Figure: Sendable, Hashable {
      public var shoulders: Double
      public var hips: Double
      public var height: Double

      public init(shoulders: Double, hips: Double, height: Double) {
        self.shoulders = shoulders
        self.hips = hips
        self.height = height
      }
    }

    /// `nil` = máy không dò được dáng người (thiếu mô hình), khác với "đã dò và không thấy ai".
    public var figures: [Figure]?
    /// Chiều cao của khuôn mặt lớn nhất so với ảnh; 0 = không có mặt.
    public var face: Double
    /// Người thật, theo bộ phân loại ảnh.
    public var person: Double
    /// Tranh minh hoạ, tranh vẽ.
    public var drawn: Double
    /// Tượng, búp bê, mô hình.
    public var model: Double
    /// Áo khoác, áo hoodie.
    public var jacket: Double

    public init(figures: [Figure]? = [], face: Double = 0, person: Double = 0, drawn: Double = 0, model: Double = 0, jacket: Double = 0) {
      self.figures = figures
      self.face = face
      self.person = person
      self.drawn = drawn
      self.model = model
      self.jacket = jacket
    }
  }

  /// The first of two checks, run on the phone: it refuses only what is plainly wrong, so nobody waits for the network or
  /// spends an AI turn to hear "this is a drawing". `nil` means "worth sending"; the server then asks the stricter
  /// questions. The limits come from sample photos measured on 23 Dec 2026: drawings scored 0.83–0.92 as drawings,
  /// statues 0.61–0.83 as statues, 3D figures at most 0.16 as people, photographed people at least 0.46.
  ///
  /// Lớp chặn thứ nhất, ngay trên máy: chỉ từ chối cái sai rõ ràng, để không ai phải chờ mạng hay mất một lượt AI chỉ để
  /// nghe "đây là tranh vẽ". `nil` = đáng gửi đi, máy chủ hỏi kỹ hơn. Ngưỡng lấy từ ảnh mẫu đo ngày 23/12.
  public static func screen(_ s: PhotoSignals) -> Rejection? {
    // Người thật trong ảnh mẫu không bao giờ quá 0,06 ở hai điểm này; tượng bán thân thì 0,21 mà điểm "người" tới 0,47.
    if s.drawn >= 0.3 || s.model >= 0.2, max(s.drawn, s.model) > s.person || s.person < 0.6 { return .notReal }
    // Có dáng người mà không giống người thật: hình dựng 3D, ma-nơ-canh.
    if s.person < 0.25 { return s.figures?.isEmpty == false ? .notReal : .noPerson }
    if s.jacket >= 0.15 { return .covered }
    guard let figures = s.figures else { return nil }
    let tallest = figures.map(\.height).max() ?? 0
    if figures.filter({ $0.height >= 0.35 && $0.height >= tallest * 0.6 }).count > 1 { return .manyPeople }
    if let main = figures.max(by: { $0.height < $1.height }) {
      if main.shoulders >= 0.3, main.hips < 0.15 { return .partial }
    } else if s.face >= 0.35 {
      return .partial
    }
    return nil
  }
}

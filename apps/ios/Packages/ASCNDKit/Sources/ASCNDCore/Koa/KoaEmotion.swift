/// Mascot emotion → Koa's pose.
///
/// Cảm xúc của linh vật → dáng của Koa (#527, K4) — `koaStateFor`
/// (`lib/koa-emotion.ts`) và `wornFrom` (`mascot-figure.tsx`) @ fac9ac2.
public enum KoaEmotion {
  /// `MascotEmotion`.
  public enum Emotion: String, Sendable, Hashable, CaseIterable {
    /// `curl`: cầm tạ, mặt gồng sức — đợi tới buổi tập theo lịch (KOA-T29: trước có thêm `warmup` y hệt; gộp về
    /// đây). `coat`: áo ấm sáng sớm mùa lạnh (KOA-T29). `worry`: còn trong dữ liệu gốc, KHÔNG dùng (KOA-T13 —
    /// Koa không lo vì chuỗi).
    case idle, happy, sad, tired, sleep, celebrate, curl, worry, proud, rested, oops, hat, coat
    /// Mặt tập gym (05/11, Kiệt: "khi ghi set / xong bài"): nghỉ thở dốc sau một set, hét chiến thắng khi
    /// phá kỷ lục / tiến bộ, tập trung chờ set sau, tự hào khi xong buổi.
    case breather, victory, ready, pumped
    /// `recover`: a rest day, Koa rests with the user. `drowsy`: the hour before the user's bedtime.
    ///
    /// Theo nhịp ngày (21/12): nghỉ cùng người dùng, và buồn ngủ dần trong giờ cuối trước giờ ngủ.
    case recover, drowsy
  }

  /// Emotions kept only because RN data names them; the app never picks them (tested).
  ///
  /// Không bao giờ dùng: lo / ối (không trách người dùng), áo ấm theo tháng (Sài Gòn tháng 12 vẫn nóng — Koa mặc
  /// áo mà không ai hiểu vì sao; 21/12).
  public static let retired: Set<Emotion> = [.worry, .oops, .coat]

  /// `DEV_EMOTIONS`: các cảm xúc thanh DEV của phòng linh vật cho ép, đúng thứ tự.
  /// Đã bỏ `wave` và `run` của RN (19/10, Kiệt): `turn34` không vẫy tay và
  /// `running` đứng yên trên sân khấu nên không đọc ra được; tên thô cũ rơi về `idle`.
  public static let devEmotions: [Emotion] = [.idle, .happy, .sad, .tired, .sleep, .celebrate, .curl]

  public struct State: Sendable, Hashable {
    public let expression: KoaFlags.Expression
    public let pose: KoaFlags.Pose
    /// Đồ mặc kèm cảm xúc. Từ 21/12 mọi cảm xúc để trống: Koa chỉ mặc đồ người dùng chọn, không tự đội mũ
    /// len (ngủ đủ), mũ Noel (sinh nhật) hay khoác áo mà không ai hiểu vì sao.
    public let outfit: KoaFlags.Worn

    init(_ expression: KoaFlags.Expression, _ pose: KoaFlags.Pose, _ outfit: KoaFlags.Worn = [:]) {
      self.expression = expression
      self.pose = pose
      self.outfit = outfit
    }
  }

  static let states: [Emotion: State] = [
    .idle: State(.happy, .idle),
    // ngày tốt → cười tít mắt
    .happy: State(.grin, .idle),
    .sad: State(.sad, .idle),
    // mệt → ngồi xuống thở; ngủ (sau 22h) → cũng ngồi. Cả hai ngồi thiền, mắt khép
    // (20/10, Kiệt chọn mock B; RN: mắt mệt mí nặng).
    .tired: State(.meditate, .relaxing),
    .sleep: State(.meditate, .relaxing),
    .celebrate: State(.delighted, .idle),
    // đợi buổi tập theo lịch → cầm tạ khởi động, cười tươi (21/12; trong phòng `KoaTalk.Rest` cho mặt lắng về mỉm
    // nhẹ). Trước là gồng sức: mày chau, nghiến răng, giữ hàng giờ — đọc ra Koa đang bực với người dùng.
    .curl: State(.grin, .lifting),
    // nhắc nhẹ, không van nài cũng không làm người dùng thấy có lỗi (31/10)
    .worry: State(.surprised, .idle),
    // mí nửa khép của `.confident` đọc ra "chán", không phải tự hào
    .proud: State(.grin, .idle),
    // ăn quá: no căng, không phải giật mình trách móc
    .oops: State(.happytired, .idle),
    // ngủ đủ → cười tươi (21/12; trước: mặt no căng dính vụn thức ăn + mũ len)
    .rested: State(.grin, .idle),
    // sinh nhật → mắt sao (21/12; trước: mũ Noel)
    .hat: State(.delighted, .idle),
    .coat: State(.happy, .idle),
    .recover: State(.content, .idle),
    .drowsy: State(.sleepy, .idle),
    // vừa ghi set: ngồi xuống thở dốc (thay mặt thiền khép mắt — đọc ra "ngủ" giữa buổi tập)
    .breather: State(.gymPant, .relaxing),
    .victory: State(.roar, .idle),
    .ready: State(.gymFocus, .idle),
    .pumped: State(.smug, .idle),
  ]

  /// Nét mặt KHÔNG bao giờ dùng cho người dùng (luật tính cách: Koa không giận, không trách người dùng). Bản vẽ
  /// giữ lại; test chặn mọi cảm xúc / câu thoại dẫn tới chúng (KOA-T29).
  public static let neverForUser: Set<KoaFlags.Expression> = [.angry]

  /// `koaStateFor`: cảm xúc lạ → như `idle`.
  public static func state(_ emotion: Emotion) -> State { states[emotion] ?? states[.idle]! }

  /// Cùng hàm, nhận tên cảm xúc thô (từ server / engine).
  public static func state(_ raw: String) -> State { state(Emotion(rawValue: raw) ?? .idle) }

  /// `wornFrom`: các khoá đang mặc (theo thứ tự hàng) → món của từng ô; món
  /// sau cùng ô thắng món trước, như vòng lặp của RN.
  public static func worn(_ equipped: some Sequence<String>) -> KoaFlags.Worn {
    var w: KoaFlags.Worn = [:]
    for key in equipped {
      guard let item = MascotShop.item(key), item.kind == .outfit, let s = item.slot, let id = item.koaId,
        !s.isEmpty, !id.isEmpty, let slot = KoaFlags.Slot(rawValue: s)
      else { continue }
      w[slot] = id
    }
    return w
  }
}

// MARK: - What Koa actually wears in the app (21/12/2026)

extension KoaEmotion {
  /// Moments in which Koa uses a hand item: the water bottle while catching breath after a set.
  /// Outside these moments the hand stays empty — an item
  /// Koa only holds without using reads as clutter (Kiệt 21/12).
  ///
  /// Đồ cầm tay chỉ hiện khi Koa dùng tới: bình nước lúc thở dốc sau set.
  public static let handMoments: [String: Set<Emotion>] = [
    "bottle": [.breather],
  ]

  /// `worn(_:)` for the app: drops retired items, then keeps the hand item only in its moment. `dress` (the
  /// wardrobe preview) always shows the hand item so it can be tried on; `gesture` hides it, because the item
  /// stays at the hip while a gesture raises the arm. Asleep, Koa keeps only the clothes one sleeps in (top and
  /// bottom); `awake` keeps the full outfit while Koa is still walking to bed.
  ///
  /// Đi ngủ thì cởi mũ, kính, tai nghe, giày, ba lô (21/12: trước Koa đội mũ lưỡi trai nằm trong chăn).
  public static func worn(
    _ equipped: some Sequence<String>, emotion: Emotion, dress: Bool = false, gesture: Bool = false,
    awake: Bool = false
  ) -> KoaFlags.Worn {
    var w = worn(equipped.filter { !MascotShop.retired.contains($0) })
    if emotion == .sleep, !awake { w = w.filter { $0.key == .top || $0.key == .bottom } }
    if let hand = w[.hand], !dress, gesture || !(handMoments[hand]?.contains(emotion) ?? false) {
      w[.hand] = nil
    }
    return w
  }
}

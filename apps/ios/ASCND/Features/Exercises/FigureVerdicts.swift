#if DEBUG
/// What the agent concluded after watching every 3D exercise frame by frame, and what it repaired. Shown to the
/// owner on the review screen; `round` goes up when an exercise is repaired again, which reopens its review.
///
/// Kết quả rà bằng mắt từng bài 3D (29/12/2026): đạt vì sao, hoặc lỗi ở đâu và đã sửa gì. Sửa lại một bài thì
/// tăng `round`, bài đó quay về mục chờ duyệt.
struct FigureVerdict {
  var good: String?
  var wrong: String?
  var fixed: String?
  var round = 1

  static let all: [String: FigureVerdict] = [
    "dumbbell_curl": .init(wrong: "Đáy động tác: khuỷu còn cong nhiều (160°), chưa hạ hết tầm.", fixed: "Đưa bắp tay ra trước 7° để tạ không vướng đùi, khuỷu mở 166°, gần thẳng."),
    "barbell_deadlift": .init(wrong: "Lúc bắt đầu, thanh nằm phía trên mũi chân và gối đổ quá ra trước, nên khi lên thanh phải vòng ra ngoài để tránh gối.", fixed: "Hông ngồi ra sau hơn, ống chân dựng hơn. Thanh nằm gần giữa bàn chân và đi lên gần như thẳng đứng, sát chân.", round: 3),
    "upright_barbell_row": .init(wrong: "Đỉnh động tác: thanh chỉ lên tới ngực dưới, khuỷu thấp hơn vai.", fixed: "Kéo thanh lên tới ngực trên, khuỷu vừa ngang vai rồi dừng, cổ tay thấp hơn khuỷu. Sửa luôn lời hướng dẫn cho khớp."),
    "reverse_barbell_curl": .init(wrong: "Đáy động tác: khuỷu còn cong nhiều (154°), chưa hạ hết tầm.", fixed: "Đưa bắp tay ra trước 7° để thanh không vướng đùi, khuỷu mở 164°, gần thẳng."),
    "dips_triceps_version": .init(wrong: "Đáy động tác: thân đổ ra trước 29°, nghiêng về kiểu dip cho ngực, trong khi đây là bản tay sau.", fixed: "Thân dựng hơn, còn 21°. Khuỷu vẫn đi thẳng ra sau, bắp tay dừng ngang sàn."),
    "butterfly": .init(wrong: "Chồng tạ sau máy đứng yên khi tay khép.", fixed: "Chồng tạ tách ra và đi lên theo tay, hạ xuống khi mở tay. Động tác của người không đổi."),
    "machine_bench_press": .init(wrong: "Điểm bắt đầu nông, ngực chưa căng.", fixed: "Tay cầm bắt đầu gần ngực hơn 5 cm, khuỷu ra sau thân khoảng 30°.", round: 2),
    "machine_shoulder_military_press": .init(wrong: "Chồng tạ sau máy đứng yên khi đẩy.", fixed: "Chồng tạ đi lên theo tay đẩy. Động tác của người không đổi."),
    "back_squat": .init(good: "Đùi xuống ngang sàn, thanh trên giữa bàn chân, gối theo mũi chân, lưng thẳng."),
    "bench_press": .init(good: "Thanh chạm ngực dưới, cẳng tay dựng đứng ở đáy, khuỷu không bè ngang vai."),
    "push_up": .init(wrong: "Bàn tay đặt hơi cao so với ngực, cẳng tay ngả 16° ở đáy.", fixed: "Bàn tay lùi về ngang ngực, cẳng tay dựng hơn (13°).", round: 2),
    "band_pull_apart": .init(good: "Tay ngang ngực, khuỷu gần thẳng, hai bả vai khép lại."),
    "hammer_curl": .init(good: "Hai lòng bàn tay nhìn nhau, khuỷu đứng yên, đáy duỗi gần hết."),
    "side_lateral_raise": .init(wrong: "Tay đưa ra trước hơi nhiều (22°), nhìn lai với Front Raise.", fixed: "Tay mở sang hai bên nhiều hơn, chỉ còn chếch ra trước 13°.", round: 2),
    "stiff_leg_dumbbell_deadlift": .init(good: "Gập ở hông, gối gần như không đổi, lưng thẳng, tạ sát chân."),
    "bent_over_two_dumbbell_row": .init(wrong: "Hông hơi ít ra sau, trọng tâm dồn về mũi chân.", fixed: "Hông ra sau thêm vài cm, trọng tâm về giữa bàn chân. Đường kéo giữ nguyên.", round: 3),
    "dumbbell_shoulder_press": .init(good: "Cẳng tay dựng đứng cả đường, khuỷu hơi ra trước, đỉnh nằm trên vai."),
    "dumbbell_bench_press": .init(wrong: "Bạn báo đúng: khuỷu khép quá, tạ rơi về phía bụng.", fixed: "Khuỷu mở rộng hơn, thêm 11°. Tạ dừng ngang ngực, cẳng tay thẳng đứng.", round: 3),
    "romanian_deadlift": .init(wrong: "Động tác đúng, nhưng thanh giật nhẹ khi qua gối.", fixed: "Chuyển động giờ liền mạch từ đầu tới cuối. Tư thế không đổi.", round: 2),
    "bent_over_barbell_row": .init(good: "Thân đứng yên khi kéo, thanh tới bụng trên, bả vai khép."),
    "standing_military_press": .init(wrong: "Động tác đúng, nhưng khuỷu giật khi thanh qua đầu.", fixed: "Chuyển động giờ liền mạch từ đầu tới cuối. Tư thế không đổi.", round: 2),
    "pullups": .init(wrong: "Lúc treo thẳng tay, bàn tay tụt khỏi tâm xà gần 1 cm.", fixed: "Tay giữ đúng một chỗ trên xà suốt rep. Đường kéo giữ nguyên.", round: 3),
    "barbell_curl": .init(good: "Khuỷu ở yên bên sườn, thân đứng yên, đáy duỗi gần hết."),
    "lying_triceps_press": .init(wrong: "Bắp tay đổ dần về phía chân khi hạ, thanh dừng ngay trên trán, tay sau ít căng.", fixed: "Bắp tay đứng yên cả rep, hơi ngả về phía đầu. Thanh xuống ngang chân tóc, tay sau căng hết. Hướng dẫn viết lại cho khớp.", round: 2),
    "barbell_shrug": .init(good: "Không bắt buộc, nhưng nên nghiêng nhẹ khoảng 7° vì thanh nằm trước đùi. Bài đang đúng như vậy.", round: 3),
    "dumbbell_flyes": .init(good: "Khuỷu gập nhẹ và giữ nguyên, dừng khi tay ngang ghế."),
    "incline_dumbbell_press": .init(wrong: "Bạn nghi đúng: đáy động tác dừng cao, tạ ngang mặt.", fixed: "Hạ sâu thêm 16°, khuỷu thấp hơn vai, tạ xuống sát cạnh ngực trên. Chỉ tô sáng ngực trên là cơ chính.", round: 2),
    "close_grip_barbell_bench_press": .init(wrong: "Cẳng tay ngả về phía đầu tới 23° ở nửa đường, chưa dựng đứng.", fixed: "Đưa điểm chạm và tay nắm lại gần nhau, cẳng tay dựng hơn (ngả tối đa 18°). Khuỷu vẫn sát thân.", round: 2),
    "dumbbell_shrug": .init(wrong: "Bản cũ đứng thẳng hẳn. Nghiêng nhẹ như bạn thấy trên YouTube cũng là cách tập phổ biến.", fixed: "Người nghiêng về trước 6°, gối hơi cong, giữ yên cả bài. Vai vẫn nhún thẳng lên.", round: 3),
    "incline_dumbbell_flyes": .init(good: "Khuỷu giữ nguyên độ gập, khép ngay trên vai, lưng chạm ghế."),
    "front_two_dumbbell_raise": .init(good: "Nâng tới ngang vai rồi dừng, thân không ngả."),
    "dumbbell_squat": .init(wrong: "Giữa đường xuống, thân ngả hơi muộn so với hông, trọng tâm lệch về gót.", fixed: "Thân ngả cùng lúc hông ra sau, trọng tâm ở trong bàn chân cả rep. Đáy giữ nguyên.", round: 2),
    "barbell_hip_thrust": .init(good: "Bả vai trên mép ghế, đỉnh thân và đùi thẳng hàng, cẳng chân dựng đứng."),
    "chin_up": .init(wrong: "Động tác đúng, nhưng khuỷu bật ra đột ngột lúc bắt đầu kéo.", fixed: "Chuyển động giờ liền mạch từ đầu tới cuối. Tư thế không đổi.", round: 2),
    "good_morning": .init(good: "Gập ở hông, gối gần như đứng yên, lưng thẳng, thanh nằm trên cơ cầu vai."),
    "barbell_incline_bench_press": .init(wrong: "Bạn nói đúng: bài này chủ yếu vào ngực trên, bản cũ tô cả ngực.", fixed: "Cơ chính là ngực trên. Phần ngực còn lại, vai trước, tay sau là cơ phụ. Động tác không đổi.", round: 2),
    "barbell_glute_bridge": .init(good: "Vai tựa sàn, đỉnh vai, hông, gối thẳng hàng, không ưỡn lưng."),
    "sumo_deadlift": .init(wrong: "Gối lùi rồi lại đưa ra trước khi thanh đi qua, thanh vòng ra ngoài gần 5 cm.", fixed: "Gối mở trước, thân giữ góc, thanh qua gối rồi hông mới đẩy tới. Thanh đi gần như thẳng đứng.", round: 3),
    "standing_dumbbell_press": .init(good: "Khuỷu hơi ra trước, đỉnh nằm trên vai, thân không ngả."),
    "arnold_dumbbell_press": .init(good: "Bắt đầu lòng bàn tay quay vào mặt, vừa mở khuỷu vừa xoay, đỉnh trên vai."),
    "reverse_flyes": .init(wrong: "Hông chưa đẩy ra sau, người đổ về mũi chân, đứng thật sẽ chúi về trước.", fixed: "Đẩy hông ra sau thêm khoảng 10 cm, gối hơi cong hơn. Góc cúi giữ nguyên. Cầm dọc hay ngang đều được: cầm dọc (lòng bàn tay quay vào nhau) vào vai sau nhiều hơn nên bài giữ cách này.", round: 3),
    "standing_dumbbell_calf_raise": .init(wrong: "Lúc gót xuống thấp, trọng tâm nằm sau mép bục, nên khi nhón người trôi ra trước.", fixed: "Trọng tâm nằm trên mũi chân suốt rep, người đi lên gần như thẳng đứng.", round: 2),
    "standing_barbell_calf_raise": .init(wrong: "Lúc gót xuống thấp, trọng tâm nằm sau mép bục, nên khi nhón cả người và thanh trôi ra trước 8 cm.", fixed: "Trọng tâm nằm gần mũi chân suốt rep, thanh trôi ít hơn hẳn.", round: 2),
    "incline_dumbbell_curl": .init(good: "Tay buông thẳng sau thân, chỉ cẳng tay di chuyển."),
    "seated_barbell_military_press": .init(wrong: "Động tác đúng, nhưng khuỷu giật khi thanh qua mặt.", fixed: "Chuyển động giờ liền mạch từ đầu tới cuối. Tư thế không đổi.", round: 2),
    "goblet_squat": .init(wrong: "Giữa đường xuống, thân ngả hơi muộn so với hông, trọng tâm lệch về gót.", fixed: "Thân ngả cùng lúc hông ra sau. Đáy và cách ôm tạ giữ nguyên.", round: 3),
    "lat_pulldown": .init(wrong: "Động tác đúng, nhưng khuỷu bật ra đột ngột lúc bắt đầu kéo.", fixed: "Chuyển động giờ liền mạch từ đầu tới cuối. Tư thế không đổi.", round: 2),
    "triceps_pushdown": .init(good: "Khuỷu ghim sát sườn, đáy tay duỗi thẳng trước đùi."),
    "seated_cable_rows": .init(good: "Thân thẳng, khuỷu sát sườn, tay cầm tới bụng."),
    "leg_extensions": .init(good: "Gối ngang trục máy, con lăn trên cổ chân, đỉnh gần thẳng."),
    "leg_press": .init(good: "Gối gập khoảng 90°, mông dính ghế, đỉnh không khoá gối."),
    "lying_leg_curls": .init(wrong: "Đỉnh dừng hơi sớm, gót còn xa mông.", fixed: "Kéo thêm 10°, gót về gần mông hơn.", round: 2),
    "straight_arm_pulldown": .init(wrong: "Người đứng yên là đúng. Nhưng bản cũ đứng hơi thẳng, xô ít căng ở trên.", fixed: "Cúi người 25° từ hông (trước là 13°), giữ yên cả bài, chỉ tay di chuyển.", round: 2),
    "underhand_cable_pulldowns": .init(wrong: "Động tác đúng, nhưng khuỷu bật ra đột ngột lúc bắt đầu kéo.", fixed: "Chuyển động giờ liền mạch từ đầu tới cuối. Tư thế không đổi.", round: 2),
    "smith_machine_squat": .init(good: "Chân nhích trước thanh, thân gần đứng, đùi ngang sàn, thanh đi thẳng."),
    "seated_leg_curl": .init(good: "Đệm ghim đùi, gối ngang trục máy, kéo quá góc vuông."),
    "close_grip_front_lat_pulldown": .init(wrong: "Động tác đúng, nhưng khuỷu bật ra đột ngột lúc bắt đầu kéo.", fixed: "Chuyển động giờ liền mạch từ đầu tới cuối. Tư thế không đổi.", round: 2),
    "triceps_pushdown_v_bar_attachment": .init(good: "Khuỷu ghim sát sườn, cổ tay thẳng, đáy tay duỗi thẳng."),
    "standing_biceps_cable_curl": .init(good: "Khuỷu ở yên, thân đứng yên, đáy duỗi gần hết."),
    "smith_machine_bench_press": .init(wrong: "Động tác đúng, nhưng khuỷu giật lúc tay gần thẳng.", fixed: "Chuyển động giờ liền mạch từ đầu tới cuối. Tư thế không đổi.", round: 2),
  ]
}
#endif

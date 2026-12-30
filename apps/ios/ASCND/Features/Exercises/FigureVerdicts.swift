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
    "barbell_deadlift": .init(wrong: "Lúc bắt đầu, thanh còn ở sàn: hông quá cao, lưng gần nằm ngang (19° so với sàn). Nhìn giống Stiff-leg hơn Deadlift.", fixed: "Gập gối thêm, hông hạ 6 cm, thân dựng lên 28°. Vai nhỉnh trước thanh, thanh vẫn sát cẳng chân."),
    "upright_barbell_row": .init(wrong: "Đỉnh động tác: thanh chỉ lên tới ngực dưới, khuỷu thấp hơn vai.", fixed: "Kéo thanh lên tới ngực trên, khuỷu vừa ngang vai rồi dừng, cổ tay thấp hơn khuỷu. Sửa luôn lời hướng dẫn cho khớp."),
    "reverse_barbell_curl": .init(wrong: "Đáy động tác: khuỷu còn cong nhiều (154°), chưa hạ hết tầm.", fixed: "Đưa bắp tay ra trước 7° để thanh không vướng đùi, khuỷu mở 164°, gần thẳng."),
    "dips_triceps_version": .init(wrong: "Đáy động tác: thân đổ ra trước 29°, nghiêng về kiểu dip cho ngực, trong khi đây là bản tay sau.", fixed: "Thân dựng hơn, còn 21°. Khuỷu vẫn đi thẳng ra sau, bắp tay dừng ngang sàn."),
    "butterfly": .init(wrong: "Chồng tạ sau máy đứng yên khi tay khép.", fixed: "Chồng tạ tách ra và đi lên theo tay, hạ xuống khi mở tay. Động tác của người không đổi."),
    "machine_bench_press": .init(wrong: "Chồng tạ sau máy đứng yên khi đẩy.", fixed: "Chồng tạ đi lên theo tay đẩy. Động tác của người không đổi."),
    "machine_shoulder_military_press": .init(wrong: "Chồng tạ sau máy đứng yên khi đẩy.", fixed: "Chồng tạ đi lên theo tay đẩy. Động tác của người không đổi."),
    "back_squat": .init(good: "Đùi xuống ngang sàn, thanh trên giữa bàn chân, gối theo mũi chân, lưng thẳng."),
    "bench_press": .init(good: "Thanh chạm ngực dưới, cẳng tay dựng đứng ở đáy, khuỷu không bè ngang vai."),
    "push_up": .init(good: "Đầu tới gót một đường thẳng, khuỷu chếch về sau, ngực xuống gần sàn."),
    "band_pull_apart": .init(good: "Tay ngang ngực, khuỷu gần thẳng, hai bả vai khép lại."),
    "hammer_curl": .init(good: "Hai lòng bàn tay nhìn nhau, khuỷu đứng yên, đáy duỗi gần hết."),
    "side_lateral_raise": .init(good: "Dừng ngang vai, khuỷu cong nhẹ, tay hơi chếch ra trước."),
    "stiff_leg_dumbbell_deadlift": .init(good: "Gập ở hông, gối gần như không đổi, lưng thẳng, tạ sát chân."),
    "bent_over_two_dumbbell_row": .init(wrong: "Bạn hỏi có nên kéo sâu hơn: có. Khuỷu chỉ vừa ngang lưng.", fixed: "Kéo thêm 16°, khuỷu cao hơn lưng một chút, tạ tới cạnh eo. Người vẫn giữ yên.", round: 2),
    "dumbbell_shoulder_press": .init(good: "Cẳng tay dựng đứng cả đường, khuỷu hơi ra trước, đỉnh nằm trên vai."),
    "dumbbell_bench_press": .init(wrong: "Kiểm lại: hạ hơi nông, tạ còn cao hơn ngực.", fixed: "Khuỷu xuống thấp hơn thân thêm 12°, tạ tới cạnh ngực. Đường đẩy giữ nguyên.", round: 2),
    "romanian_deadlift": .init(good: "Hông ra sau, gối hơi cong, thanh trượt sát chân, dừng dưới gối."),
    "bent_over_barbell_row": .init(good: "Thân đứng yên khi kéo, thanh tới bụng trên, bả vai khép."),
    "standing_military_press": .init(good: "Thanh đi sát mặt, đỉnh nằm trên vai và giữa bàn chân, chân thẳng."),
    "pullups": .init(good: "Treo tay thẳng, kéo tới cằm qua xà, khuỷu xuống sườn."),
    "barbell_curl": .init(good: "Khuỷu ở yên bên sườn, thân đứng yên, đáy duỗi gần hết."),
    "lying_triceps_press": .init(good: "Đỉnh tay thẳng (176°), khuỷu không bè, thanh xuống ngay trên trán."),
    "barbell_shrug": .init(wrong: "Bạn hỏi có cần nghiêng người: nên nghiêng nhẹ. Bản cũ đứng thẳng hẳn.", fixed: "Người nghiêng về trước 7°, lưng thẳng, gối hơi cong, giữ yên cả bài. Vai vẫn nhún thẳng lên.", round: 2),
    "dumbbell_flyes": .init(good: "Khuỷu gập nhẹ và giữ nguyên, dừng khi tay ngang ghế."),
    "incline_dumbbell_press": .init(wrong: "Bạn nghi đúng: đáy động tác dừng cao, tạ ngang mặt.", fixed: "Hạ sâu thêm 16°, khuỷu thấp hơn vai, tạ xuống sát cạnh ngực trên. Chỉ tô sáng ngực trên là cơ chính.", round: 2),
    "close_grip_barbell_bench_press": .init(good: "Tay rộng bằng vai, khuỷu sát thân, thanh chạm ngực dưới."),
    "dumbbell_shrug": .init(good: "Đã kiểm lại: tạ ở hai bên người nên đứng thẳng là đúng, không cần nghiêng như bản thanh đòn.", round: 2),
    "incline_dumbbell_flyes": .init(good: "Khuỷu giữ nguyên độ gập, khép ngay trên vai, lưng chạm ghế."),
    "front_two_dumbbell_raise": .init(good: "Nâng tới ngang vai rồi dừng, thân không ngả."),
    "dumbbell_squat": .init(good: "Tạ treo thẳng dưới vai, đùi ngang sàn, lưng thẳng."),
    "barbell_hip_thrust": .init(good: "Bả vai trên mép ghế, đỉnh thân và đùi thẳng hàng, cẳng chân dựng đứng."),
    "chin_up": .init(good: "Lòng bàn tay hướng vào mặt, khuỷu đi trước người, cằm qua xà."),
    "good_morning": .init(good: "Gập ở hông, gối gần như đứng yên, lưng thẳng, thanh nằm trên cơ cầu vai."),
    "barbell_incline_bench_press": .init(wrong: "Bạn nói đúng: bài này chủ yếu vào ngực trên, bản cũ tô cả ngực.", fixed: "Cơ chính là ngực trên. Phần ngực còn lại, vai trước, tay sau là cơ phụ. Động tác không đổi.", round: 2),
    "barbell_glute_bridge": .init(good: "Vai tựa sàn, đỉnh vai, hông, gối thẳng hàng, không ưỡn lưng."),
    "sumo_deadlift": .init(good: "Chân rộng, tay nắm trong gối, thân dựng hơn Deadlift thường, thanh sát chân."),
    "standing_dumbbell_press": .init(good: "Khuỷu hơi ra trước, đỉnh nằm trên vai, thân không ngả."),
    "arnold_dumbbell_press": .init(good: "Bắt đầu lòng bàn tay quay vào mặt, vừa mở khuỷu vừa xoay, đỉnh trên vai."),
    "reverse_flyes": .init(good: "Đã kiểm lại: cầm đúng. Hai lòng bàn tay quay vào nhau, ngón cái hướng ra trước, kiểu này vào vai sau nhiều. Hướng dẫn đã ghi rõ cách cầm.", round: 2),
    "standing_dumbbell_calf_raise": .init(good: "Gót hạ dưới mặt bục rồi nhón hết cỡ, gối gần thẳng."),
    "standing_barbell_calf_raise": .init(good: "Gót hạ dưới mặt bục rồi nhón hết cỡ, người đi thẳng lên."),
    "incline_dumbbell_curl": .init(good: "Tay buông thẳng sau thân, chỉ cẳng tay di chuyển."),
    "seated_barbell_military_press": .init(good: "Thanh xuống ngang cằm, cẳng tay dựng đứng, đỉnh ngay trên vai."),
    "goblet_squat": .init(good: "Tạ dựng trước ngực, đùi ngang sàn, thân thẳng. Tạ cách ngực một chút, lỗi nhỏ."),
    "lat_pulldown": .init(good: "Bả vai hạ trước, khuỷu xuống sườn, thanh tới ngực trên, thân ngả ít."),
    "triceps_pushdown": .init(good: "Khuỷu ghim sát sườn, đáy tay duỗi thẳng trước đùi."),
    "seated_cable_rows": .init(good: "Thân thẳng, khuỷu sát sườn, tay cầm tới bụng."),
    "leg_extensions": .init(good: "Gối ngang trục máy, con lăn trên cổ chân, đỉnh gần thẳng."),
    "leg_press": .init(good: "Gối gập khoảng 90°, mông dính ghế, đỉnh không khoá gối."),
    "lying_leg_curls": .init(good: "Gối ngang trục máy, hông ép ghế, cẳng chân qua phương đứng."),
    "straight_arm_pulldown": .init(wrong: "Người đứng yên là đúng. Nhưng bản cũ đứng hơi thẳng, xô ít căng ở trên.", fixed: "Cúi người 25° từ hông (trước là 13°), giữ yên cả bài, chỉ tay di chuyển.", round: 2),
    "underhand_cable_pulldowns": .init(good: "Nắm ngửa rộng bằng vai, khuỷu về sát sườn, thanh tới ngực trên."),
    "smith_machine_squat": .init(good: "Chân nhích trước thanh, thân gần đứng, đùi ngang sàn, thanh đi thẳng."),
    "seated_leg_curl": .init(good: "Đệm ghim đùi, gối ngang trục máy, kéo quá góc vuông."),
    "close_grip_front_lat_pulldown": .init(good: "Nắm sấp cỡ vai, khuỷu gần sườn, thanh tới ngực trên."),
    "triceps_pushdown_v_bar_attachment": .init(good: "Khuỷu ghim sát sườn, cổ tay thẳng, đáy tay duỗi thẳng."),
    "standing_biceps_cable_curl": .init(good: "Khuỷu ở yên, thân đứng yên, đáy duỗi gần hết."),
    "smith_machine_bench_press": .init(good: "Thanh đi thẳng đứng xuống giữa ngực, cẳng tay dựng đứng."),
  ]
}
#endif

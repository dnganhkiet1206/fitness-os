#!/usr/bin/env python3
"""Phép thử ngược của bộ lõi (#148): phá từng luật, đòi đúng kịch bản của nó đỏ.

Mọi nhãn M1–M22 có ít nhất một ca, trừ M7 ("B thấy tin nhắn không thuộc hội
thoại của mình"): mọi đột biến làm nó đỏ đều làm M6 — cùng bảng, cùng vai,
hẹp hơn — đỏ trước. M7 giữ lại vì nó bắt cả tin nhắn của một người thứ ba.

Bộ bảng lõi (owner_rls.test.sql, #132) chạy CÙNG một vòng cho mọi bảng, nên
một ca cho mỗi NHÃN là đủ để chứng minh nhãn ấy biết đỏ; các ca chọn bảng có
policy viết khác nhau (FOR ALL một dòng, FOR ALL nhiều dòng, policy tách lệnh,
storage). Không ca nào nhắm T2 (kiểm chính bảng xếp loại, không kiểm migration)
và O5 (xoá dòng của mình kéo theo dòng của A — cần một trigger mà không
migration nào có; nhãn ở đó để một trigger như thế không lọt).

  python3 supabase/tests/core/reverse.py

Mỗi ca: chép thư mục migration, thay ĐÚNG một chỗ (hoặc chỗ thứ `nth`) trong
một tệp, chạy `run.sh` với `CORE_MIG_DIR` trỏ vào bản chép, và đọc nhãn của
câu ASSERT đỏ ĐẦU TIÊN. Chuỗi cần thay không khớp đúng số chỗ đã nói thì là
"CA SAI" — một đột biến không áp được không bao giờ được tính là xanh.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
MIG = os.path.abspath(os.path.join(HERE, '..', '..', 'migrations'))
AI = '20260212060013_6726b054-a435-4559-9b7d-fd7eec6f8f41.sql'
CM = '20260811120000_coach_memory.sql'
OWN_PARENT = '\n    AND ai_conversations.user_id = auth.uid()'

# (tên, tệp, chuỗi cũ, chuỗi mới, lần xuất hiện thứ mấy (None = phải duy nhất),
#  nhãn phải đỏ — None = cả bộ phải XANH: còn một lớp bảo vệ khác)
CASES = [
    # Điều #148 hỏi thẳng: policy ai_messages quên kiểm chủ của hội thoại cha.
    # Điều #148 hỏi thẳng: policy ai_messages quên kiểm chủ của hội thoại cha.
    # Đo ra là nó VẪN KÍN: truy vấn con `EXISTS (SELECT … FROM ai_conversations
    # WHERE id = conversation_id)` chạy bằng quyền người gọi, nên chính RLS của
    # ai_conversations giấu hội thoại của A khỏi B. Hai ca phải-XANH này giữ cho
    # lớp thứ hai ấy còn đó; bỏ CẢ HAI lớp thì M5 đỏ (ca 'ai_conversations USING mở').
    ('ai_messages USING bỏ vế chủ hội thoại (lớp 2 giữ)', AI, OWN_PARENT, '', 1, None),
    ('ai_messages WITH CHECK bỏ vế chủ hội thoại (lớp 2 giữ)', AI, OWN_PARENT, '', 2, None),
    ('ai_messages USING mở hẳn', AI, '''  USING (EXISTS (
    SELECT 1 FROM public.ai_conversations''', '''  USING (true OR EXISTS (
    SELECT 1 FROM public.ai_conversations''', None, 'M6'),
    ('ai_messages WITH CHECK mở hẳn', AI, '''  WITH CHECK (EXISTS (''', '''  WITH CHECK (true OR EXISTS (''', None, 'M8'),
    ('ai_messages tắt RLS', AI, 'ALTER TABLE public.ai_messages ENABLE ROW LEVEL SECURITY;', '', None, 'M6'),
    # Một policy UPDATE mở cho B chuyển tin nhắn của mình sang hội thoại của A
    # trước khi kịp sửa tin của A: M10 là chỗ đầu tiên nói ra.
    ('ai_messages thêm policy UPDATE mở', AI, '-- Create table for custom grocery items',
     'CREATE POLICY mut ON public.ai_messages FOR UPDATE USING (true);\n-- Create table for custom grocery items', None, 'M10'),
    ('ai_messages thêm policy DELETE mở', AI, '-- Create table for custom grocery items',
     'CREATE POLICY mut ON public.ai_messages FOR DELETE USING (true);\n-- Create table for custom grocery items', None, 'M12'),
    ('ai_conversations USING mở', AI, '''ON public.ai_conversations FOR ALL
  USING (auth.uid() = user_id)''', '''ON public.ai_conversations FOR ALL
  USING (true)''', None, 'M5'),
    ('ai_conversations WITH CHECK mở', AI, '''USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Create table for AI coach messages''', '''USING (auth.uid() = user_id)
  WITH CHECK (true);

-- Create table for AI coach messages''', None, 'M9'),
    ('ai_conversations thêm policy DELETE mở', AI, '-- Create table for AI coach messages',
     'CREATE POLICY mut ON public.ai_conversations FOR DELETE USING (true);\n-- Create table for AI coach messages', None, 'M13'),
    ('ai_conversations lọt anon', AI, '''ON public.ai_conversations FOR ALL
  USING (auth.uid() = user_id)''', '''ON public.ai_conversations FOR ALL
  USING (auth.uid() = user_id OR auth.role() = 'anon')''', None, 'M20'),
    ('coach_memory SELECT mở', CM, 'FOR SELECT USING (auth.uid() = user_id);', 'FOR SELECT USING (true);', None, 'M4'),
    ('coach_memory DELETE mở', CM, 'FOR DELETE USING (auth.uid() = user_id);', 'FOR DELETE USING (true);', None, 'M14'),
    ('coach_memory bỏ policy DELETE', CM, 'FOR DELETE USING (auth.uid() = user_id);', 'FOR DELETE USING (false);', None, 'M15'),
    ('coach_memory thêm UPDATE mở', CM, '-- deliberately no INSERT or UPDATE policy',
     'CREATE POLICY mut ON public.coach_memory FOR UPDATE USING (true);\n-- deliberately no INSERT or UPDATE policy', None, 'M14'),
    ('coach_memory cho tự chèn', CM, '-- deliberately no INSERT or UPDATE policy',
     'CREATE POLICY mut ON public.coach_memory FOR INSERT WITH CHECK (auth.uid() = user_id);\n-- deliberately no INSERT or UPDATE policy', None, 'M17'),
    ('coach_memory cho tự sửa', CM, '-- deliberately no INSERT or UPDATE policy',
     'CREATE POLICY mut ON public.coach_memory FOR UPDATE USING (auth.uid() = user_id);\n-- deliberately no INSERT or UPDATE policy', None, 'M18'),
    ('ai_messages lọt anon khi chèn', AI, '''  WITH CHECK (EXISTS (''', '''  WITH CHECK (auth.role() = 'anon' OR EXISTS (''', None, 'M22'),
    ('coach_memory lọt anon', CM, 'FOR SELECT USING (auth.uid() = user_id);', "FOR SELECT USING (auth.uid() = user_id OR auth.role() = 'anon');", None, 'M19'),
    ('ai_messages lọt anon khi đọc', AI, '''  USING (EXISTS (''', '''  USING (auth.role() = 'anon' OR EXISTS (''', None, 'M21'),
    # Kịch bản kiểm soát: một policy đóng chặt đến mức chặn luôn chủ thì phải đỏ,
    # nếu không các kịch bản "B không thấy" xanh nhờ một bảng không ai đọc được.
    ('coach_memory SELECT đóng cả chủ', CM, 'FOR SELECT USING (auth.uid() = user_id);', 'FOR SELECT USING (false);', None, 'M1'),
    ('ai_conversations đóng cả chủ', AI, '''ON public.ai_conversations FOR ALL
  USING (auth.uid() = user_id)''', '''ON public.ai_conversations FOR ALL
  USING (false)''', None, 'M2'),
    ('ai_messages đóng cả chủ', AI, '''  USING (EXISTS (''', '''  USING (false AND EXISTS (''', None, 'M3'),
    ('ai_conversations chủ không xoá được', AI, '-- Create table for AI coach messages',
     'CREATE POLICY mut ON public.ai_conversations AS RESTRICTIVE FOR DELETE USING (false);\n-- Create table for AI coach messages', None, 'M16'),
    ('ai_conversations thêm policy UPDATE mở', AI, '-- Create table for AI coach messages',
     'CREATE POLICY mut ON public.ai_conversations FOR UPDATE USING (true);\n-- Create table for AI coach messages', None, 'M11'),
]

# ── bảng lõi (#132): owner_rls.test.sql ──
LORE = '20260212040248_'
WATER = '20260212050120_'
PHOTOS = '20260212045102_'
AWARDS = '20260212052623_'
PLANS = '20260212044110_'
ECON = '20260810120000_economy_server_authority'
REWARD = '20260819120000_reward_amount_authority'
GUIDE = '20260921120000_exercise_guide_content'
MEDIA = '20260923120000_exercise_media.sql'
W_ALL = '''  FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);'''
MEI = 'CREATE POLICY "Users can CRUD own meal items" ON public.meal_entry_items FOR ALL \n'
CASES += [
    ('T0 bảng mới chưa xếp loại', WATER, '-- Enable RLS\n', '-- Enable RLS\nCREATE TABLE public.zz_moi (id int);\nALTER TABLE public.zz_moi ENABLE ROW LEVEL SECURITY;\n', None, 'T0'),
    ('T1 water_logs tắt RLS', WATER, 'ALTER TABLE public.water_logs ENABLE ROW LEVEL SECURITY;', '', None, 'T1 water_logs'),
    ('O1 water_logs USING mở', WATER, W_ALL, W_ALL.replace('USING (auth.uid() = user_id)', 'USING (true)'), None, 'O1 water_logs'),
    ('O4 water_logs WITH CHECK mở', WATER, W_ALL, W_ALL.replace('WITH CHECK (auth.uid() = user_id)', 'WITH CHECK (true)'), None, 'O4 water_logs'),
    ('C2 water_logs chặn luôn chủ đọc', WATER, W_ALL, W_ALL.replace('USING (auth.uid() = user_id)', 'USING (false)'), None, 'C2 water_logs'),
    ('N2 water_logs anon chèn được', WATER, W_ALL, W_ALL.replace('WITH CHECK (auth.uid() = user_id)', "WITH CHECK (auth.uid() = user_id OR auth.role() = 'anon')"), None, 'N2 water_logs'),
    ('O4 supplement_intake_logs WITH CHECK mở', LORE, 'ON public.supplement_intake_logs FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);',
     # Từ #149 lớp thứ hai: policy RESTRICTIVE đòi supplement cha là của NGƯỜI GHI,
     # nên chèn mang user_id của A mà trỏ vào supplement của A vẫn 42501. Phải xanh.
     'ON public.supplement_intake_logs FOR ALL USING (auth.uid() = user_id) WITH CHECK (true);', None, None),
    ('O2 profiles UPDATE mở', LORE, 'ON public.profiles FOR UPDATE USING (auth.uid() = user_id);', 'ON public.profiles FOR UPDATE USING (true);', None, 'O2 profiles'),
    ('O3 grocery_items thêm DELETE mở', '20260212060013_', '-- Create table for custom grocery items',
     "-- Create table for custom grocery items", None, None),  # thay bằng ca dưới — xem ghi chú
    ('O1 exercises SELECT mở', LORE, 'ON public.exercises FOR SELECT USING (user_id IS NULL OR auth.uid() = user_id);', 'ON public.exercises FOR SELECT USING (true);', None, 'O1 exercises'),
    ('X1 exercises bỏ thư viện chung', LORE, 'ON public.exercises FOR SELECT USING (user_id IS NULL OR auth.uid() = user_id);', 'ON public.exercises FOR SELECT USING (auth.uid() = user_id);', None, 'X1 exercises'),
    ('X4 exercises tạo được bài chung', LORE, 'ON public.exercises FOR INSERT WITH CHECK (auth.uid() = user_id);', 'ON public.exercises FOR INSERT WITH CHECK (auth.uid() = user_id OR user_id IS NULL);', None, 'X4 exercises'),
    ('X2 food_items sửa được thực phẩm chung', LORE, 'ON public.food_items FOR UPDATE USING (auth.uid() = user_id);', 'ON public.food_items FOR UPDATE USING (auth.uid() = user_id OR user_id IS NULL);', None, 'X2 food_items'),
    ('X3 food_items xoá được thực phẩm chung', LORE, 'ON public.food_items FOR DELETE USING (auth.uid() = user_id);', 'ON public.food_items FOR DELETE USING (auth.uid() = user_id OR user_id IS NULL);', None, 'X3 food_items'),
    ('N1 exercises anon đọc dòng riêng', LORE, 'ON public.exercises FOR SELECT USING (user_id IS NULL OR auth.uid() = user_id);', "ON public.exercises FOR SELECT USING (user_id IS NULL OR auth.uid() = user_id OR auth.role() = 'anon');", None, 'N1 exercises'),
    # Như ai_messages (#148): bỏ vế "cha là của mình" vẫn KÍN, vì truy vấn con vào
    # meal_entries chịu RLS của nó. Mở hẳn thì K1 đỏ.
    ('meal_entry_items bỏ vế chủ cha (lớp 2 giữ)', LORE, 'meal_entries WHERE id = meal_entry_id AND user_id = auth.uid()))\n  WITH', 'meal_entries WHERE id = meal_entry_id))\n  WITH', None, None),
    ('K1 meal_entry_items USING mở', LORE, MEI + '  USING (EXISTS', MEI + '  USING (true OR EXISTS', None, 'K1 meal_entry_items'),
    ('K4 meal_plan_items WITH CHECK mở', PLANS, '  WITH CHECK (EXISTS (SELECT 1 FROM meal_plans', '  WITH CHECK (true OR EXISTS (SELECT 1 FROM meal_plans', None, 'K4 meal_plan_items'),
    ('K2 meal_plan_items thêm UPDATE mở', PLANS, 'CREATE POLICY "Users can CRUD own meal plan items"', 'CREATE POLICY mut ON public.meal_plan_items FOR UPDATE USING (true);\nCREATE POLICY "Users can CRUD own meal plan items"', None, 'K2 meal_plan_items'),
    ('K3 meal_entry_items thêm DELETE mở', LORE, MEI, 'CREATE POLICY mut ON public.meal_entry_items FOR DELETE USING (true);\n' + MEI, None, 'K3 meal_entry_items'),
    ('C5 meal_entry_items chặn luôn chủ chèn', LORE, '  WITH CHECK (EXISTS (SELECT 1 FROM public.meal_entries', '  WITH CHECK (false AND EXISTS (SELECT 1 FROM public.meal_entries', None, 'C5 meal_entry_items'),
    ('C6 meal_entry_items chủ không xoá được', LORE, MEI, 'CREATE POLICY mut ON public.meal_entry_items AS RESTRICTIVE FOR DELETE USING (false);\n' + MEI, None, 'C6 meal_entry_items'),
    ('C1 entitlements tự cấp gói', ECON, '-- deliberately no INSERT/UPDATE/DELETE policy for any user role',
     'CREATE POLICY mut ON public.entitlements FOR INSERT WITH CHECK (auth.uid() = user_id);\n-- deliberately no INSERT/UPDATE/DELETE policy for any user role', None, 'C1 entitlements'),
    ('C3 awards sửa được', AWARDS, 'CREATE POLICY "Users can delete own awards"', 'CREATE POLICY mut ON public.awards FOR UPDATE USING (auth.uid() = user_id);\nCREATE POLICY "Users can delete own awards"', None, 'C3 awards'),
    ('C4 awards chủ không xoá được', AWARDS, 'CREATE POLICY "Users can delete own awards"', 'CREATE POLICY mut ON public.awards AS RESTRICTIVE FOR DELETE USING (false);\nCREATE POLICY "Users can delete own awards"', None, 'C4 awards'),
    # UPDATE mở trên kho linh vật: trigger `mascot_inventory_item_is_fixed` ném lỗi
    # khi B đổi user_id của dòng A — lỗi ấy chính là "với tới" (O2 đòi 'ok').
    ('O2 mascot_inventory UPDATE mở', '20260718120000_mascot_economy', 'FOR UPDATE USING (auth.uid() = user_id);', 'FOR UPDATE USING (true);', None, 'O2 mascot_inventory'),
    ('N3 reward_prices anon đọc được', REWARD, 'FOR SELECT USING (auth.uid() IS NOT NULL);', 'FOR SELECT USING (true);', None, 'N3 reward_prices'),
    ('N3 shop_prices anon đọc được', ECON, 'FOR SELECT TO authenticated USING (true);', 'FOR SELECT TO authenticated, anon USING (true);', None, 'N3 shop_prices'),
    ('X8 shop_prices đóng cả người đăng nhập', ECON, 'FOR SELECT TO authenticated USING (true);', 'FOR SELECT TO authenticated USING (false);', None, 'X8 shop_prices'),
    ('X5 guide bỏ bài chung', GUIDE, '       AND (e.user_id IS NULL OR e.user_id = auth.uid())\n  ));', '       AND (e.user_id = auth.uid())\n  ));', None, 'X5 exercise_guide_content'),
    # Lớp thứ hai lần nữa: bỏ vế "bài của mình" khỏi policy hướng dẫn vẫn KÍN, vì
    # truy vấn con vào `exercises` chịu RLS của exercises. Mở hẳn thì X6 đỏ.
    ('guide bỏ vế chủ bài (lớp 2 giữ)', GUIDE, '       AND (e.user_id IS NULL OR e.user_id = auth.uid())\n  ));', '       AND (e.user_id IS NULL OR e.user_id IS NOT NULL)\n  ));', None, None),
    ('X6 guide USING mở', GUIDE, '  ON public.exercise_guide_content FOR SELECT\n  USING (EXISTS (', '  ON public.exercise_guide_content FOR SELECT\n  USING (true OR EXISTS (', None, 'X6 exercise_guide_content'),
    ('X7 exercise_media ghi được', MEDIA, 'CREATE POLICY "Users can view media for visible exercises"', 'CREATE POLICY mut ON public.exercise_media FOR INSERT WITH CHECK (true);\nCREATE POLICY "Users can view media for visible exercises"', None, 'X7 exercise_media'),
    ('P1 ảnh: SELECT bỏ thư mục', PHOTOS, "  ON storage.objects FOR SELECT\n  USING (bucket_id = 'progress-photos' AND auth.uid()::text = (storage.foldername(name))[1]);",
     "  ON storage.objects FOR SELECT\n  USING (bucket_id = 'progress-photos');", None, 'P1'),
    ('P2 ảnh: INSERT bỏ thư mục', PHOTOS, "  ON storage.objects FOR INSERT\n  WITH CHECK (bucket_id = 'progress-photos' AND auth.uid()::text = (storage.foldername(name))[1]);",
     "  ON storage.objects FOR INSERT\n  WITH CHECK (bucket_id = 'progress-photos');", None, 'P2'),
    ('P3 ảnh: DELETE bỏ thư mục', PHOTOS, "  ON storage.objects FOR DELETE\n  USING (bucket_id = 'progress-photos' AND auth.uid()::text = (storage.foldername(name))[1]);",
     "  ON storage.objects FOR DELETE\n  USING (bucket_id = 'progress-photos');", None, 'P3'),
    ('P4 ảnh: chủ không tải được', PHOTOS, "  ON storage.objects FOR INSERT\n  WITH CHECK (bucket_id = 'progress-photos' AND", "  ON storage.objects FOR INSERT\n  WITH CHECK (bucket_id = 'khac' AND", None, 'P4'),
    ('N4 ảnh: anon đọc được', PHOTOS, "  ON storage.objects FOR SELECT\n  USING (bucket_id = 'progress-photos' AND auth.uid()::text = (storage.foldername(name))[1]);",
     "  ON storage.objects FOR SELECT\n  USING (bucket_id = 'progress-photos' AND (auth.role() = 'anon' OR auth.uid()::text = (storage.foldername(name))[1]));", None, 'N4'),
]
CASES = [c for c in CASES if not c[0].startswith('O3 grocery_items thêm DELETE mở')]

# ── dòng cha phải là của mình (#149): parent_fk.test.sql ──
PFK = '20261001180000_parent_owner_checks'
def _open(policy_head, check_head):
    return (policy_head + check_head, policy_head + check_head.replace('WITH CHECK (', 'WITH CHECK (true OR ', 1))
CASES += [
    ('F2 intake INSERT mở', PFK, *_open('AS RESTRICTIVE FOR INSERT\n', '  WITH CHECK (EXISTS (SELECT 1 FROM public.supplements'), None, 'F2'),
    ('F3 intake UPDATE mở', PFK, *_open('  USING (true)\n', '  WITH CHECK (EXISTS (SELECT 1 FROM public.supplements'), None, 'F3'),
    ('F5 buổi tập INSERT mở', PFK, "WITH CHECK (template_id IS NULL OR EXISTS (SELECT 1 FROM public.workout_templates t WHERE t.id = template_id AND t.user_id = auth.uid()));\nCREATE POLICY \"Session update", "WITH CHECK (true);\nCREATE POLICY \"Session update", None, 'F5'),
    ('F7 lịch tuần INSERT mở', PFK, "WITH CHECK (template_id IS NULL OR EXISTS (SELECT 1 FROM public.workout_templates t WHERE t.id = template_id AND t.user_id = auth.uid()));\nCREATE POLICY \"Routine day update", "WITH CHECK (true);\nCREATE POLICY \"Routine day update", None, 'F7'),
    ('F9 món trong bữa INSERT mở', PFK, "WITH CHECK (food_item_id IS NULL OR EXISTS (SELECT 1 FROM public.food_items f WHERE f.id = food_item_id AND (f.user_id IS NULL OR f.user_id = auth.uid())));\nCREATE POLICY \"Meal item update", "WITH CHECK (true);\nCREATE POLICY \"Meal item update", None, 'F9'),
    ('F11 món trong kế hoạch INSERT mở', PFK, "WITH CHECK (food_item_id IS NULL OR EXISTS (SELECT 1 FROM public.food_items f WHERE f.id = food_item_id AND (f.user_id IS NULL OR f.user_id = auth.uid())));\nCREATE POLICY \"Plan item update", "WITH CHECK (true);\nCREATE POLICY \"Plan item update", None, 'F11'),
    # Đối chứng: chặt quá thì thư viện chung / không mẫu cũng bị chặn.
    ('F8 món trong bữa chặn cả thực phẩm chung', PFK, "(f.user_id IS NULL OR f.user_id = auth.uid())));\nCREATE POLICY \"Meal item update", "(f.user_id = auth.uid())));\nCREATE POLICY \"Meal item update", None, 'F8'),
    # Chặt quá thì bộ RLS tổng quát (owner_rls, chạy trước) đỏ ở C1 — chủ không tự
    # chèn được dòng của mình. Đúng lỗi, ở bộ khác; F1/F4 là đối chứng tại chỗ.
    ('F4 buổi tập chặn cả khi không mẫu', PFK, "WITH CHECK (template_id IS NULL OR EXISTS (SELECT 1 FROM public.workout_templates t WHERE t.id = template_id AND t.user_id = auth.uid()));\nCREATE POLICY \"Session update", "WITH CHECK (EXISTS (SELECT 1 FROM public.workout_templates t WHERE t.id = template_id AND t.user_id = auth.uid()));\nCREATE POLICY \"Session update", None, 'C1 workout_sessions'),
    ('F1 intake chặn cả của mình', PFK, *_open('AS RESTRICTIVE FOR INSERT\n', '  WITH CHECK (EXISTS (SELECT 1 FROM public.supplements'), None, 'F1'),
]
CASES[-1] = ('F1 intake chặn cả của mình', PFK, 'AS RESTRICTIVE FOR INSERT\n  WITH CHECK (EXISTS (SELECT 1 FROM public.supplements', 'AS RESTRICTIVE FOR INSERT\n  WITH CHECK (false AND EXISTS (SELECT 1 FROM public.supplements', None, 'C1 supplement_intake_logs')
CASES += [
    ('O3 grocery_items thêm DELETE mở', '20260212060013_', '-- Triggers for updated_at', 'CREATE POLICY mut ON public.grocery_items FOR DELETE USING (true);\n-- Triggers for updated_at', None, 'O3 grocery_items'),
]


# ── hàm SECURITY DEFINER lõi (#154): rpc_authority.test.sql ──
NOANON = '20261001190000_core_rpc_no_anon'
RAA = '20260819120000_reward_amount_authority'
LOCK = '20260815120000_economy_balance_lock'
# Định nghĩa CUỐI của buy_mascot_item từ 20/11 (KOA-T18).
SA = '20261120120000_shop_atomic_wear'
KQ = '20261029130000_koa_quests_v2'
# Định nghĩa CUỐI của claim_quest_reward: 19/11 (KOA-T01), rồi 02/01/2027 (trần 24 giờ + tạo lại tài khoản).
KD = '20270102120000_reward_window_and_reentry'
# Chuyển gói sau khi xoá tài khoản (02/01/2027).
AD = '20270102130000_apple_chain_adoption'
KC = '20261029140000_koa_room_clean'
CASES += [
    # Định nghĩa CUỐI của claim_quest_reward nằm ở claim_duplicate_marker (19/11): phá ở bản
    # cũ thì bản mới ghi đè và kịch bản xanh oan — phá đúng bản đang chạy.
    ('E1 bản mới nhất mở quyền anon của claim_quest_reward', KD, 'REVOKE ALL ON FUNCTION public.claim_quest_reward(TEXT, TEXT) FROM PUBLIC, anon;\n', 'GRANT EXECUTE ON FUNCTION public.claim_quest_reward(TEXT, TEXT) TO anon;\n', None, 'E1 anon gọi được public.claim_quest_reward'),
    ('E2 nhận thưởng ghi lệch giá', KD, '    VALUES (v_uid, v_amount, p_reason, p_ref_key)\n    ON CONFLICT (user_id, ref_key) DO NOTHING;', '    VALUES (v_uid, v_amount + 1, p_reason, p_ref_key)\n    ON CONFLICT (user_id, ref_key) DO NOTHING;', None, 'E2'),
    ('C1 dọn phòng mở cho anon', KC, 'REVOKE ALL ON FUNCTION public.clean_koa_room(DATE) FROM PUBLIC, anon;\n', 'GRANT EXECUTE ON FUNCTION public.clean_koa_room(DATE) TO anon;\n', None, 'C1 anon gọi được clean_koa_room'),
    ('C2 dọn phòng trừ hai lần', KC, "  IF EXISTS (SELECT 1 FROM public.mascot_transactions WHERE user_id = v_uid AND ref_key = v_ref) THEN\n    RETURN v_balance;", "  IF false THEN\n    RETURN v_balance;", None, 'C2'),
    ('C3 dọn phòng không cần xu', KC, "  IF v_balance < PRICE THEN", "  IF false THEN", None, 'C3'),
    ('Q3 khám phá bị trần ngày chặn', KD, "  IF p_ref_key NOT LIKE 'x:%' THEN", '  IF true THEN', None, 'Q3'),
    ('D1 nhận trùng lại trả đủ giá', KD, "  IF EXISTS (SELECT 1 FROM public.mascot_transactions WHERE user_id = v_uid AND ref_key = p_ref_key) THEN\n    RETURN 0;", "  IF EXISTS (SELECT 1 FROM public.mascot_transactions WHERE user_id = v_uid AND ref_key = p_ref_key) THEN\n    RETURN v_amount;", None, 'D1'),
    ('D2 khoá đã nhận vẫn bị trần ngày từ chối', KD, "  IF EXISTS (SELECT 1 FROM public.mascot_transactions WHERE user_id = v_uid AND ref_key = p_ref_key) THEN\n    RETURN 0;\n  END IF;", "", None, 'D2'),
    ('R1 trần reset lúc nửa đêm UTC', KD, "       AND created_at > now() - interval '24 hours';", "       AND created_at >= date_trunc('day', now());", None, 'R1'),
    ('R2 tài khoản tạo lại nhận quà chào mừng lần hai', KD, "  IF p_ref_key = 'welcome' AND EXISTS", "  IF false AND EXISTS", None, 'R2'),
    ('R2 lượt AI không mang sang', KD, "      IF v_row.ai_day = (now() AT TIME ZONE 'UTC')::date THEN", "      IF false THEN", None, 'R2'),
    ('R4 dấu băm quá 30 ngày vẫn chặn', KD, "       AND deleted_at >= now() - interval '30 days';", ";", None, 'R4'),
    ('A1 email được gắn vào sổ giao dịch', AD, "WHERE i.user_id = p_user AND i.provider = 'apple') s;", "WHERE i.user_id = p_user) s;", None, 'A1'),
    # Chuỗi còn chủ không bao giờ mang dấu băm (chỉ gắn lúc xoá, bỏ khi chuyển): lớp kiểm dấu băm vẫn chặn.
    ('A4 bỏ kiểm chủ còn sống', AD, "  IF ledger.user_id IS NOT NULL THEN RETURN 'refused'; END IF;\n", "", None, None),
    ('A2 Apple ID khác lấy được gói', AD, "     OR NOT (ledger.deleted_owner_hashes && public.apple_identity_hashes(p_user_id)) THEN", "     OR false THEN", None, 'A2'),
    ('A5 mã là tài khoản còn sống mà vẫn chuyển', AD, "  IF EXISTS (SELECT 1 FROM auth.users WHERE id = p_token) THEN", "  IF false THEN", None, 'A5'),
    ('E5 earn_mascot_coins tin số tiền client', RAA, 'BEGIN\n  RETURN public.claim_quest_reward(p_ref_key, p_reason);\nEND;',
     "BEGIN\n  INSERT INTO public.mascot_transactions (user_id, amount, reason, ref_key) VALUES (auth.uid(), p_amount, p_reason, p_ref_key) ON CONFLICT DO NOTHING;\n  RETURN p_amount;\nEND;", None, 'E5'),
    ('E8 mua bỏ chốt đủ xu', SA, '  IF v_balance < v_price THEN\n    RAISE EXCEPTION \'insufficient coins\';', '  IF false THEN\n    RAISE EXCEPTION \'insufficient coins\';', 1, 'E8'),
    ('S1 mua trùng ra lỗi thô', SA, "  EXCEPTION WHEN unique_violation THEN\n    RAISE EXCEPTION 'already owned';", "  EXCEPTION WHEN unique_violation THEN\n    RAISE;", None, 'S1'),
    ('S2 mua không cởi món cùng chỗ', SA, "     SET equipped = false\n   WHERE user_id = v_uid\n     AND item_key = ANY(COALESCE(p_unequip, '{}'))", "     SET equipped = equipped\n   WHERE user_id = v_uid\n     AND item_key = ANY(COALESCE(p_unequip, '{}'))", None, 'S2'),
    ('S4 mặc chạm tủ người khác', SA, "   WHERE user_id = v_uid\n     AND item_key = ANY(COALESCE(p_off, '{}'))", "   WHERE item_key = ANY(COALESCE(p_off, '{}'))", None, 'S4'),
    ('E8b mua món không có giá', SA, "  IF v_price IS NULL THEN\n    RAISE EXCEPTION 'unknown item %', p_item_key;", "  IF v_price IS NULL THEN\n    v_price := 0;", 1, 'E8b'),
]

# ── hình dạng khoá thưởng (round 3, AUD-02): rpc_reward_keys.test.sql ──
RK = '20261112120000_reward_key_shapes'
CASES += [
    ('K1 trả lại khoá w: đuôi tự do', RK, "  -- `w:` (thưởng tuần kiểu RN) đã bỏ: đuôi tự do = nhận lại vô hạn. Rơi xuống NULL.",
     "  IF p_ref_key LIKE 'w:%' THEN RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = 'weekly'); END IF;", None, 'K1'),
    ('K3 client tự chọn hạng', RK, "    IF v_parts[2] <> v_tier THEN RETURN NULL; END IF;\n    RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = 'challenge:' || v_tier);",
     "    RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = 'challenge:' || v_parts[2]);", None, 'K3'),
    ('K3b nhận thử thách không thuộc tuần', RK, "      IF v_tier IS NULL THEN RETURN NULL; END IF;", "      IF v_tier IS NULL THEN v_tier := v_parts[2]; END IF;", None, 'K3'),
    ('K3c bỏ kiểm thứ Hai', RK, "    IF extract(isodow FROM v_date) <> 1 THEN RETURN NULL; END IF;", "", None, 'K3'),
    ('E1c mở lại bán băng chuỗi', '20261112140000_streak_freeze_sale_closed', "GRANT EXECUTE ON FUNCTION public.buy_streak_freeze(UUID) TO service_role;",
     "GRANT EXECUTE ON FUNCTION public.buy_streak_freeze(UUID) TO service_role, authenticated;", None, 'E1c'),
    ('FK1 bỏ index user_id của workout_templates', '20261112130000_fk_indexes', 'CREATE INDEX IF NOT EXISTS idx_workout_templates_user_id ON public.workout_templates (user_id);\n', '', None, 'FK1'),
    ('W2 ví đếm sai số dòng XP', '20261120130000_wallet_claimed_keys', "(SELECT k, count(*) AS n FROM cls", "(SELECT k, 1 AS n FROM cls", None, 'W2'),
    ('W5 ví đọc sổ mọi người', '20261120130000_wallet_claimed_keys', "FROM public.mascot_transactions WHERE user_id = auth.uid()", "FROM public.mascot_transactions WHERE true", None, 'W1'),
    # KOA-T54 (1): tập `claimed` lại nhận mọi khoá (clean:/buy:/freeze:…) → W6 phải đỏ
    ('W6 ví trả cả khoá không ai hỏi', '20261120130000_wallet_claimed_keys', "ref_key = 'welcome' OR ref_key LIKE 'x:%' OR ref_key LIKE 'set:%'", "true", None, 'W3'),
    # Lưu kết quả AI cho lượt gửi trùng (20261212130000)
    ('R1 lưu khi chưa có câu trả lời', '20261212130000_ai_operation_results', "  IF v_r.status NOT IN ('settled', 'uncertain') THEN RETURN 'not_answered'; END IF;\n", "", None, 'R1'),
    ('R3 đọc kết quả của người khác', '20261212130000_ai_operation_results', "WHERE o.reservation_id = p_reservation_id AND o.user_id = p_user_id", "WHERE o.reservation_id = p_reservation_id", None, 'R3'),
    # R4 (lưu cả ai-coach) không có ca: bỏ nhánh excluded_kind thì CHECK kind của bảng vẫn chặn — hai lớp.
    ('R6 dọn cả dòng chưa hết hạn', '20261212130000_ai_operation_results', "      WHERE expires_at <= now()\n", "      WHERE true\n", None, 'R6'),
    ('R7 client gọi thẳng fetch', '20261212130000_ai_operation_results', "GRANT EXECUTE ON FUNCTION public.fetch_ai_operation_result(UUID, UUID) TO service_role;",
     "GRANT EXECUTE ON FUNCTION public.fetch_ai_operation_result(UUID, UUID) TO service_role, authenticated;", None, 'R7'),
]

def mutate(src, old, new, nth):
    n = src.count(old)
    if nth is None:
        if n != 1:
            return None, f'chuỗi khớp {n} chỗ, cần đúng 1'
        return src.replace(old, new), None
    if n < nth:
        return None, f'chuỗi khớp {n} chỗ, cần ít nhất {nth}'
    i = -1
    for _ in range(nth):
        i = src.index(old, i + 1)
    return src[:i] + new + src[i + len(old):], None


def first_red(out):
    """Câu lỗi ĐẦU TIÊN của psql — một nhãn ASSERT ('M6 …', 'O1 water_logs: …') hay một lỗi thật."""
    m = re.search(r'ERROR:\s+(.*)', out)
    return m.group(1).strip() if m else None


def is_label(msg, want):
    return msg is not None and re.match(re.escape(want) + r'(?![\w])', msg) is not None


# ── #156: hàm trong policy / cột sinh / DEFAULT / CHECK (../shared/fn_privilege.sql) ──
# current_tier đóng với anon từ #154; mọi policy water_logs áp cho public.
RPC_NO_ANON = '20261001190000_core_rpc_no_anon'
TIER_GRANT = 'GRANT EXECUTE ON FUNCTION public.current_tier() TO authenticated;'
CASES += [
    ('FP1 policy water_logs lọc theo hạng (anon không gọi được current_tier)', RPC_NO_ANON, TIER_GRANT,
     TIER_GRANT + '\nCREATE POLICY mut ON public.water_logs AS RESTRICTIVE FOR SELECT USING (public.current_tier() IS NOT NULL);', None, 'FP1'),
    ('FP2 cột water_logs mặc định theo hạng', RPC_NO_ANON, TIER_GRANT,
     TIER_GRANT + '\nALTER TABLE public.water_logs ADD COLUMN zz_tier text DEFAULT public.current_tier();', None, 'FP2'),
    ('FP2 CHECK water_logs gọi hàm đóng với anon', RPC_NO_ANON, TIER_GRANT,
     TIER_GRANT + '\nALTER TABLE public.water_logs ADD CONSTRAINT zz_tier CHECK (public.current_tier() IS NOT NULL);', None, 'FP2'),
]

def main():
    # Kiểm soát: không đột biến thì phải xanh, nếu không mọi ca dưới đây vô nghĩa.
    base = subprocess.run(['bash', os.path.join(HERE, 'run.sh')], capture_output=True, text=True)
    if base.returncode != 0:
        print('BỘ GỐC KHÔNG XANH — dừng:\n' + base.stdout[-800:] + base.stderr[-800:])
        return 1
    bad = 0
    for name, f, old, new, nth, want in CASES:
        tmp = tempfile.mkdtemp(prefix='ascnd-core-mig-')
        try:
            for x in os.listdir(MIG):
                shutil.copy(os.path.join(MIG, x), tmp)
            # `f` là một chuỗi con của tên tệp và phải khớp ĐÚNG một tệp.
            hits = [x for x in os.listdir(tmp) if f in x]
            if len(hits) != 1:
                print(f'CA SAI   {name}: "{f}" khớp {len(hits)} tệp migration, cần đúng 1'); bad += 1; continue
            src = open(os.path.join(tmp, hits[0]), encoding='utf-8').read()
            out, err = mutate(src, old, new, nth)
            if err:
                print(f'CA SAI   {name}: {err}'); bad += 1; continue
            open(os.path.join(tmp, hits[0]), 'w', encoding='utf-8').write(out)
            r = subprocess.run(['bash', os.path.join(HERE, 'run.sh')], capture_output=True, text=True,
                               env={**os.environ, 'CORE_MIG_DIR': tmp})
            got = first_red(r.stdout + r.stderr)
            if want is None:
                if r.returncode == 0:
                    print(f'đúng     {name} → vẫn xanh')
                else:
                    print(f'ĐỎ SAI   {name}: cần xanh (lớp thứ hai), đỏ: {got}'); bad += 1
            elif r.returncode == 0:
                print(f'XANH SAI {name}: cần {want} đỏ, cả bộ vẫn xanh'); bad += 1
            elif not is_label(got, want):
                print(f'ĐỎ SAI   {name}: cần {want}, đỏ: {got}'); bad += 1
            else:
                print(f'đúng     {name} → {want}')
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    print(f'{len(CASES) - bad}/{len(CASES)} ca đúng')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())

# Nutrition Scanner Hardening Round 2 + USDA FoodData Central

16/12/2026, branch `agent/c/nutrition-scanner-hardening-r2`, base `5bcd5a97` (#1140).
Không deploy, không migration production trong PR này.

## 1. Architecture assessment (trước khi code)

- Barcode: app gọi thẳng Open Food Facts v2 (`ScanBarcodeView.lookup` →
  `BarcodeLookup.parse` ở ASCNDCore). Lỗi HTTP chỉ tách 5xx; 408/429/4xx khác
  rơi vào "không tìm thấy" — sai sự thật với người dùng.
- AI scan: `scan-food` Edge Function → `clampItems`/`nutritionConsistent`
  (items.ts) → app `AIFood.scannedItems` → màn review. Không có nguồn số
  tham chiếu nào; mọi số là ước lượng AI, chưa gắn nhãn nguồn.
- FoodDatabase trong app: 413 món (233 USDA SR Legacy CC0 + 180 món Việt ước
  tính), số theo một phần ăn, tìm kiếm offline. Chưa dùng để đối chiếu AI scan.
- Backend secrets theo tiền tố `ASCND_*` trong Supabase secrets; guard dùng
  chung `_shared/guard.ts`. Chưa có cache bảng riêng cho tra cứu ngoài.

## 2. USDA integration design

- `_shared/usda.ts`: client FoodData Central (`/foods/search`, `/food/{fdcId}`),
  key từ secret `ASCND_USDA_API_KEY` (backend-only, không vào iOS/log/response).
  Thiếu key → mọi đường USDA tắt êm, fallback giữ nguyên (AI estimate / OFF).
- Timeout 4s/lần, retry tối đa 1 lần cho 429/5xx/mạng với backoff tôn trọng
  `Retry-After` (trần 2s trong request), không retry 4xx khác.
- Data types: Foundation, SR Legacy, Survey (FNDDS), Branded.
- Matching: chuẩn hoá tên (bỏ dấu, token), điểm tương đồng token + brand +
  trạng thái chế biến (raw/cooked/fried/grilled/boiled/baked/roasted/steamed).
  Raw↔cooked lệch trạng thái khi truy vấn nêu rõ → loại ứng viên. Chỉ nhận
  match khi confidence ≥ 0.8 và hơn ứng viên thứ hai; còn lại giữ AI estimate.
- Thứ tự ưu tiên: USDA branded khớp mã vạch/brand > FoodDatabase local khớp
  chắc (món Việt không bị USDA generic đè) > USDA generic > AI estimate.
- Normalization: USDA trả nutrient theo 100g (generic) hoặc theo serving
  (branded, kèm servingSize/unit); quy về per-100g rồi nhân khẩu phần thật.
  Missing nutrient giữ `null`, không thành 0; kcal lấy nutrient 208, thiếu thì
  đổi kJ (268) / 4.184. Giữ `fdcId` + dataType làm provenance.
- Cache: bảng `usda_food_cache` (migration source-only trong PR, CHƯA áp
  production), khoá hash truy vấn/fdcId, TTL 30 ngày search / 90 ngày record,
  RLS bật, không policy client, chỉ service_role. Chưa có bảng/key thì code
  chạy không cache. Offline: FoodDatabase local vẫn là đường offline; cache
  server không thay thế.
- Barcode: OFF trước như cũ; OFF không có sản phẩm → app gọi Edge Function
  mới `food-lookup` (auth bắt buộc) tra USDA Branded theo mã vạch; không thay
  bản OFF hợp lệ bằng generic USDA.
- AI scan: `scan-food` enrich từng item sau `clampItems` khi có key: match
  chắc thì số USDA theo khẩu phần AI ước lượng + `source:"usda"`,
  `match_confidence`, `fdc_id`; không chắc giữ nguyên + `source:"ai_estimate"`.
  App đối chiếu FoodDatabase local khi server không gắn nguồn USDA.
- UI: nhãn nguồn nhỏ trên hàng review (USDA / ASCND database / AI estimate),
  giữ nguyên sửa tên/khẩu phần/số.

## 3. OFF v3 assessment

Fixtures hiện tại (golden RN + BarcodeLookupTests) theo contract v2:
`status`, `product.nutriments.*_100g/*_serving`, `serving_quantity`,
`serving_size`, `brands`, `product_name[_vi|_en|_es]`. Chưa có fixture v3 thật
trong repo để chứng minh tương thích từng trường; đổi URL bây giờ là đoán.
Quyết định: giữ v2, ghi vào CONSTRAINTS_AND_DEFERRED; PR riêng khi có fixture
v3 ghi từ response thật + sinh lại golden.

## 4. alcohol_g

Thêm trường tuỳ chọn `alcohol_g` vào schema/prompt/items: năng lượng rượu
7 kcal/g được tính vào cổng nhất quán thay vì nới trần chung. Thiếu trường =
0 (model cũ), có mà sai dạng → loại món như macro khác. Không lưu vào nhật ký
(mô hình MealLog chưa có cột rượu) — chỉ dùng để validate.

## 5. Deployment requirements (khi Kiệt duyệt riêng)

1. Áp migration `20261216130000_usda_food_cache.sql`.
2. Đặt secret `ASCND_USDA_API_KEY` (đăng ký tại fdc.nal.usda.gov/api-key-signup).
3. Deploy `scan-food` + `food-lookup` cùng `_shared/usda.ts`.
Thiếu bất kỳ bước nào: app/function vẫn chạy như hiện tại (fail-soft).

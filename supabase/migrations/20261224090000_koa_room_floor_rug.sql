/*
  Koa's room: floor and rug become two items of their own (prices only).

  Sàn và thảm của phòng Koa (Kiệt 23/12/2026: "sàn là 1 món riêng, thảm 1 món riêng"). Chỉ THÊM giá, như
  `20261029120000_koa_room_decor.sql`: `buy_mascot_item` tra `shop_prices`, mặc / cởi qua `mascot_inventory`.
  Không đổi bảng, hàm hay RLS; chạy lại không sao. Giá khớp `MascotShop.decor` (iOS),
  `native/tools/economy-authority.mjs` kiểm hai chiều. Chưa chạy thì app báo "Món này chưa mở bán".
*/
INSERT INTO public.shop_prices (item_key, price) VALUES
  ('decor_floor_rubber', 220),
  ('decor_floor_herringbone', 280),
  ('decor_floor_concrete', 420),
  ('decor_rug_jute', 130),
  ('decor_rug_charcoal', 220)
ON CONFLICT (item_key) DO UPDATE SET price = EXCLUDED.price;

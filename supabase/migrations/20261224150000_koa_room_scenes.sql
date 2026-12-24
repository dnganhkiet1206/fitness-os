/*
  Koa's room: two backdrops to buy, a lakeside cabin and a city rooftop (prices only).

  Hai bối cảnh của phòng Koa (Kiệt 24/12/2026: "nhà gỗ bên hồ và sân thượng"). Chỉ THÊM giá, như
  `20261224090000_koa_room_floor_rug.sql`: `buy_mascot_item` tra `shop_prices`, mặc / cởi qua `mascot_inventory`.
  Tám món tặng kèm đi cùng bối cảnh, không có dòng giá. Không đổi bảng, hàm hay RLS; chạy lại không sao.
  Giá khớp `MascotShop.decor` (iOS). Chưa chạy thì app báo "Món này chưa mở bán".
*/
INSERT INTO public.shop_prices (item_key, price) VALUES
  ('decor_scene_cabin', 1500),
  ('decor_scene_rooftop', 1500)
ON CONFLICT (item_key) DO UPDATE SET price = EXCLUDED.price;

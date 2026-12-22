/*
  Koa's premium training wardrobe (mock approved by Kiệt, 21/12/2026). Prices only: `buy_mascot_item` looks up
  `shop_prices` and `claim_quest_reward('set:<id>')` looks up `reward_prices`, so a row is all an item or a set needs.
  Additive: no table, function, RLS or existing price changes.

  Tủ đồ tập cao cấp của Koa: 12 món mới và thưởng của 3 bộ mới. Món vẽ lại giữ khoá và giá cũ nên không có ở đây.
  Bộ `gym`, `runner`, `tet` giữ khoá và thưởng cũ, chỉ đổi các món trong bộ (danh sách món nằm ở app).

  Giá khớp `MascotShop.gear` và `MascotShop.liveCollections` (iOS); kiểm bằng `native/tools/economy-authority.mjs`
  và `EconomyContractTests`.
  Chưa chạy thì app báo "Món này chưa mở bán" khi mua 12 món này, và chưa nhận được thưởng của 3 bộ mới.
*/
INSERT INTO public.shop_prices (item_key, price) VALUES
  ('head_runcap', 150),
  ('head_tet', 150),
  ('top_halfzip', 180),
  ('top_tet', 200),
  ('bottom_squat', 160),
  ('bottom_split', 120),
  ('bottom_tet', 160),
  ('shoes_lifter', 350),
  ('shoes_slide', 120),
  ('shoes_trail', 250),
  ('shoes_tet', 220),
  ('hand_wrap', 90)
ON CONFLICT (item_key) DO UPDATE SET price = EXCLUDED.price;

INSERT INTO public.reward_prices (reward_key, coins) VALUES
  ('set:base', 80),
  ('set:recover', 120),
  ('set:winter', 120)
ON CONFLICT (reward_key) DO UPDATE SET coins = EXCLUDED.coins;

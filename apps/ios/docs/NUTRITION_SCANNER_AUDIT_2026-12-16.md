# Nutrition Scanner Audit — 16/12/2026

Audit of the barcode scanner and AI food scanner at `native/ios-rewrite`
`27a5010b`, with minimal fixes. Branch `agent/c/nutrition-scanner-audit-fix`.
No merge, no deploy, no production change.

## Executive summary

Both scanners already had real defences: VisionKit symbologies with manual
entry, a native rule against treating the whole package as one serving,
server-side plausibility bounds on AI items, a review screen with editing,
portion scaling, low-confidence badges and a correction note, and
idempotent retry for scans. The gaps were in nutrition-basis discipline
(barcode), missing-vs-zero handling (both), and energy/macro consistency
(AI). Those are fixed below. There is **no USDA FoodData Central lookup in
`scan-food`** — the prompt mentions USDA, but no database is queried; AI
nutrition values are model estimates gated by validation, not verified
records. The app does bundle a static food database (233 USDA SR Legacy
items + 180 Vietnamese estimates, `FoodDatabase`) for search, which is the
natural future matching source; adding an external USDA API now would need
credentials, a matching policy for Vietnamese dishes, and would not
materially beat validation + review for photographed mixed meals.

## Verified findings

### NS-01 (P1) — Barcode: per-serving basis was scaled as per-100g
`BarcodeLookup.parse` only read `*_100g` keys and fell back to unsuffixed
`energy-kcal`, always scaling by `servingG/100`. For products whose label
basis is per serving (`nutrition_data_per = "serving"`), unsuffixed
`energy-kcal` is per serving, so a 40 g bar at 160 kcal logged 64 kcal;
products carrying only `*_serving` nutriments logged 0 kcal. Fixed in the
native path (`packageAsServing: false`, the only path the app calls):
`*_100g` scaled, `*_serving` never scaled, unsuffixed follows
`nutrition_data_per`, bases combined only when the serving weight is known.
The RN golden path is unchanged.

### NS-02 (P1) — Barcode: missing nutrition became a 0-kcal food
A product with no nutriments (or no energy) parsed as a food with all
zeros and was added to the meal, silently understating the day and feeding
adaptive TDEE a false zero. Now: no usable energy → not found; a present 0
(water, diet soda) still logs as a real zero. Negative or physically
implausible values (>1,000 kcal/100 g, >100 g macro/100 g) are absent, not
clamped. `energy-kj_100g` is converted (÷4.184) instead of ignored.

### NS-03 (P2) — Barcode: serving metadata and brand were dropped
`servingG` never reached `MealLog.Food`; brand and the label serving phrase
were discarded, so the tray showed a name and numbers with no portion
context. `serving_size` phrases ("250 ml", "1 bar (40 g)") now supply the
serving weight when `serving_quantity` is absent, and brand + portion are
preserved into the tray. Spanish product names and `generic_name` fallback
added (previously vi/en only).

### NS-04 (P2) — Barcode: hand-typed UPC-A missed the product
VisionKit has no UPC-A symbology; UPC-A arrives as EAN-13 with a leading
zero, which Open Food Facts keys correctly. A hand-typed 12-digit UPC-A
went to the API unpadded. `url()` now pads 12-digit codes. Camera
symbologies verified: `.ean13, .ean8, .upce, .code128` — correct as-is;
`BarcodeLookup.symbologies` listing `upc_a` describes the RN set, not a
missing VisionKit case.

### NS-05 (P2) — Barcode: network failure reported as "not found"
Any URLSession error or HTTP failure showed "Product not found". Now
network errors and 5xx show a connection message (new `scan.networkError`,
en/vi/es); 404/no-product remains not-found. Duplicate scans were already
prevented by the looking-up state; manual entry already existed.

### NS-06 (P1) — AI: no energy/macro consistency validation
`clampItems` bounded each number alone, so 100 kcal with 50/50/50 g macros
(850 macro-kcal) or 2,000 kcal with almost no macros passed into
`meal_entries` → daily totals → readiness/adaptive TDEE. Added
`nutritionConsistent`: macro energy (fibre discounted inside carbs) must
not far exceed stated kcal; large kcal must be mostly accountable by
macros (alcohol tolerated — beer passes); macros must not outweigh the
serving; energy density capped near pure fat. Failures drop the item,
never clamp. `clampItems` moved to `scan-food/items.ts` with Deno tests
(the `body-check/clamp.ts` pattern); `index.ts` re-exports it.

### NS-07 (P2) — AI: unknown serving weight kept full confidence
Missing/implausible `serving_g` became 0 with the model's confidence
untouched. Now confidence is forced `low`, so the review screen's
"Kiểm lại" badge marks the portion as uncertain.

### NS-08 (P2) — AI client: missing/negative macros became measured zeros
`AIFood.scannedItems` rounded missing fields and negatives to 0. Behind
the server gate this is defence in depth: items with missing, negative or
out-of-bounds kcal/macros are dropped visibly instead of logged with
invented numbers.

### NS-09 (P3, documented) — Open Food Facts API v2 is deprecated
OFF docs: v3 (3.6) is current/recommended, v2 deprecated but supported.
The product endpoint contract for the fields ASCND reads
(`status`, `product.nutriments` with `_100g`/`_serving`,
`serving_quantity`, `nutrition_data_per`) is the same shape in v3.
Migrating the URL is a one-line change but changes the golden-locked RN
URL; it should ride with a golden regeneration, not this fix. Recorded in
the constraints ledger.

### NS-10 (P3, documented) — No USDA verification in scan-food
See executive summary. Prompt text claiming database accuracy was left
as-is (it instructs the model, and changing prompts is a product call);
the honest state is recorded here and in the ledger.

## Already sound (verified, not changed)

- Image path: library + camera, long side 1600 px, JPEG 0.5, shrink loop
  under the 4M-char cap, orientation handled by `UIImage.draw`, retry
  reuses the operation ID (no double charge), cancellation on disappear.
- Review UX: keep/drop, edit name/kcal/macros, portion ×½–×2 with grams,
  low-confidence badge, correction note re-analysis, bounding-box markers
  clipped and dropped when degenerate.
- MealLog/offline: scanned foods enter the same tray → outbox path as
  searched foods; servings scale totals; replay idempotency is the
  outbox's existing contract.
- Server: auth, quota/reservation, payload caps, item count cap, extra
  model fields stripped, malformed tool output is a 502 not empty items.

## Remaining risks / NOT RUN

- Real-device camera scanning (EAN/UPC-E/Code 128), low-light and
  Vietnamese dish recognition quality: NOT RUN (no device/model here).
- Live Open Food Facts responses: fixtures only; v3 migration deferred.
- `scan-food` deploy: the consistency gate only protects production once
  deployed — needs Kiệt's separate deploy approval.
- Macro-level missing data on barcode products still logs 0 for that macro
  when energy exists (diary model has no optional macro); energy-missing
  products are now refused instead.

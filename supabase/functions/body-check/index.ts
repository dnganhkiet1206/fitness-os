import { callAI } from "../_shared/ai.ts";
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

import { clampBody, COVERAGES, num, QUALITIES, rejection, SUBJECTS, TORSOS } from "./clamp.ts";
import { aiGate, aiPayload, corsHeaders, json, opaque, postOnly, featurePausedResponse, quotaExceeded, readJsonBody, readResponseTextCapped, markProviderOutcome, providerAttemptRecorder, releaseHandlerFailure, releaseProviderFailure, requireUser, toolArgs } from "../_shared/guard.ts";
import { duplicateResponse, keepResult } from "../_shared/result_store.ts";

/**
 * AI body-fat ESTIMATE from one of the caller's own progress photos, written to `body_checks` (one
 * result per photo). Always a low–high range with confidence; not a diagnosis. Only a real, single person whose torso is
 * fully in the frame and not hidden by clothes gets an estimate; any other photo writes nothing, clears an older
 * estimate of the same photo, and returns `not_body` with the reason in `why` (see `rejection`).
 *
 * Đo cơ thể bằng AI trong Ảnh tiến trình (Kiệt duyệt 04/11): ước tính tỉ lệ mỡ từ MỘT ảnh tiến trình
 * của chính người gọi, ghi vào `body_checks` (một kết quả mỗi ảnh, đo lại thì thay).
 *
 * Là ƯỚC TÍNH từ ảnh: luôn kèm khoảng thấp–cao và độ tin; ánh sáng, góc chụp, quần áo đều làm lệch.
 * Không phải chẩn đoán, không nhận xét ngoại hình. Chỉ đo cơ thể thật, một người, thấy trọn thân, không bị quần áo che
 * (Kiệt 23/12); ảnh khác thì không ghi gì, bỏ ước tính cũ của chính ảnh ấy và trả `not_body` kèm lý do.
 *
 * Ảnh do app gửi lên (đã có ở máy), không đọc từ bucket: hàm chỉ thấy đúng ảnh người dùng bấm đo.
 */

const MAX_TOKENS = 600;
/** Như `scan-food`: ~3 MB JPEG. */
const MAX_IMAGE_CHARS = 4_000_000;
const MAX_BODY_BYTES = MAX_IMAGE_CHARS + 16 * 1024;
const MAX_PROMPT_BYTES = 4_100_000;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  const method = postOnly(req);
  if (method) return method;

  let reservation: Awaited<ReturnType<typeof aiGate>> | null = null;
  let providerDispatched = false;
  try {
    const caller = await requireUser(req);
    if (caller instanceof Response) return caller;
    const { supabase, userId } = caller;

    // đọc và kiểm trước khi tính lượt (như scan-food: request hỏng không tốn lượt)
    const body = await readJsonBody(req, MAX_BODY_BYTES);
    if (body instanceof Response) return body;
    const image_base64 = typeof body?.image_base64 === "string" ? body.image_base64 : "";
    const photo_id = typeof body?.photo_id === "string" && UUID.test(body.photo_id) ? body.photo_id : "";
    const lang = body?.lang === "en" ? "en" : body?.lang === "es" ? "es" : "vi";
    if (!image_base64 || !photo_id) return json({ error: "photo_id and image_base64 required" }, 400);
    if (image_base64.length > MAX_IMAGE_CHARS) return json({ error: "image too large" }, 413);

    // ảnh phải là của người gọi (RLS của `progress_photos` lọc sẵn)
    const { data: photo } = await supabase.from("progress_photos").select("id, date").eq("id", photo_id).maybeSingle();
    if (!photo) return json({ error: "photo not found" }, 404);

    // gợi ý từ hồ sơ (app gửi): chỉ để model đặt khoảng hợp lý, không bắt buộc
    const sex = body?.sex === "male" || body?.sex === "female" ? body.sex : null;
    const height = num(body?.height_cm);
    const weight = num(body?.weight_kg);
    const hints = [
      sex ? `sex: ${sex}` : "",
      height && height >= 100 && height <= 250 ? `height: ${Math.round(height)} cm` : "",
      weight && weight >= 25 && weight <= 350 ? `weight: ${Math.round(weight)} kg` : "",
    ].filter(Boolean).join(", ");

    const gate = await aiGate(supabase, "body-check", userId, req, body);
    reservation = gate;
    if (gate.status === "paused") return featurePausedResponse();
    if (gate.status === "denied") return quotaExceeded();
    // Identical retry: replay the kept result, or 409 (in progress / unrecoverable).
    if (gate.status === "duplicate" || gate.status === "conflict") return await duplicateResponse(gate);

    const language = lang === "en" ? "English" : lang === "es" ? "Spanish" : "Vietnamese";
    const system = `You estimate body fat percentage from a single progress photo for a fitness app.
Rules:
- This is a rough visual ESTIMATE, not a measurement or a diagnosis. Give a central value and an honest range (low–high); widen the range when lighting, clothing, angle or distance make it hard.
- First answer the questions about the photo exactly as you see it. Do not be generous: a wrong estimate destroys the user's trust, a refusal does not.
  - subject: "real_person" ONLY for a photograph of a living human body. Drawings, cartoons, anime, comics, mascots → "drawing_or_cartoon". 3D renders, game characters, AI-generated or avatar-like figures → "rendered_or_game". Statues, mannequins, dolls, action figures → "statue_or_doll". A photo of a screen, poster or page showing one of these counts as what is shown.
  - people: how many people are clearly in the photo, not counting blurred passers-by.
  - torso: "shoulders_to_hips" only if the whole trunk from shoulders to hips is inside the frame and not hidden by arms, objects or furniture; a face, a single limb or a cropped trunk is not enough.
  - coverage: "skin_or_fitted" only if the waist and belly are bare or under tight-fitting clothing that shows their outline. T-shirts, hoodies and dresses that hang loose → "loose". Coats, layers, blankets, towels → "heavy".
  - quality: "poor" if it is too dark, blurred, tiny, heavily filtered or taken from an extreme angle.
- If any answer is not the first option of its list, or people is not 1, set body_fat_pct, body_fat_low and body_fat_high to 0. Never guess a number for such a photo.
- Confidence: "high" only for a well-lit, front-facing photo; "medium" when you can still judge; "low" when you would be guessing.
- Never comment on attractiveness, never shame, never give medical advice. The note is one short, kind, practical sentence in ${language} (e.g. how to take a more comparable photo next time, or a neutral observation).
${hints ? `Context from the user's profile (may help calibrate): ${hints}.` : ""}
Respond only by calling "estimate_body".`;

    providerDispatched = true;
    const outcome = await callAI(
      {
        messages: [
          { role: "system", content: system },
          {
            role: "user",
            content: [
              { type: "image_url", image_url: { url: `data:image/jpeg;base64,${image_base64}` } },
              { type: "text", text: "Estimate body fat percentage from this progress photo." },
            ],
          },
        ],
        tools: [
          {
            type: "function",
            function: {
              name: "estimate_body",
              description: "Visual body fat estimate for one progress photo",
              parameters: {
                type: "object",
                properties: {
                  subject: { type: "string", enum: SUBJECTS },
                  people: { type: "integer" },
                  torso: { type: "string", enum: TORSOS },
                  coverage: { type: "string", enum: COVERAGES },
                  quality: { type: "string", enum: QUALITIES },
                  body_fat_pct: { type: "number", description: "Central estimate, percent" },
                  body_fat_low: { type: "number" },
                  body_fat_high: { type: "number" },
                  confidence: { type: "string", enum: ["low", "medium", "high"] },
                  note: { type: "string" },
                },
                required: ["subject", "people", "torso", "coverage", "quality", "body_fat_pct", "body_fat_low", "body_fat_high", "confidence", "note"],
                additionalProperties: false,
              },
            },
          },
        ],
        tool_choice: { type: "function", function: { name: "estimate_body" } },
        max_tokens: MAX_TOKENS,
      },
      { vision: true, maxBytes: MAX_PROMPT_BYTES, attemptRecorder: providerAttemptRecorder(gate) },
    );
    markProviderOutcome(reservation, outcome);
    if (outcome.kind === "too_large" || outcome.kind === "no_provider" ||
        (outcome.kind === "evidence_unavailable" && !outcome.uncertainAttempt)) providerDispatched = false;
    const response = outcome.kind === "response" ? outcome.response : null;
    if (!response) { await releaseProviderFailure(reservation, outcome); return opaque(new Error("no ai provider configured"), "ai_unavailable"); }
    if (!response.ok) {
      await releaseProviderFailure(reservation, outcome);
      if (response.status === 429) return json({ error: "Rate limit exceeded, please try again later." }, 429);
      console.error("AI gateway error:", response.status, await readResponseTextCapped(response));
      throw new Error(`AI gateway error: ${response.status}`);
    }

    const data = await aiPayload(supabase, "body-check", response, gate);
    if (!data) return opaque(new Error("provider returned a non-JSON body"), "ai_incomplete", 502);
    const parsed = toolArgs(data, "estimate_body");
    if (!parsed) return opaque(new Error("model returned no usable tool call"), "ai_incomplete", 502);

    const result = clampBody(parsed);
    if (!result) {
      // Ước tính cũ của chính ảnh này (đo trước khi có luật 23/12) không còn đúng: bỏ, kẻo app vẫn hiện con số đoán.
      const { error } = await supabase.from("body_checks").delete().eq("photo_id", photo_id).eq("user_id", userId);
      if (error) console.error("body-check: could not clear the old estimate", error.message);
      return await keepResult(gate, json({ ok: false, reason: "not_body", why: rejection(parsed) }));
    }

    const { data: row, error } = await supabase
      .from("body_checks")
      .upsert({ user_id: userId, photo_id, date: photo.date, ...result }, { onConflict: "photo_id" })
      .select()
      .single();
    if (error) return opaque(error, "write_failed");
    return await keepResult(gate, json({ ok: true, check: row }));
  } catch (e) {
    await releaseHandlerFailure(reservation, providerDispatched);
    console.error("body-check error:", e);
    return opaque(e, "ai_failed");
  }
});

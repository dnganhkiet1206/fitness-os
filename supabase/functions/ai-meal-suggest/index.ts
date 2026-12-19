import { callAI, promptLang } from "../_shared/ai.ts";
import { capPromptValue } from "../_shared/caps.ts";
import { DATA_SLOT, fillData, forSpanish } from "../_shared/prompt-slots.ts";
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

import { aiGate, aiPayload, corsHeaders, json, localDate, oneOf, opaque, featurePausedResponse, quotaExceeded, postOnly, readJsonBody, readResponseTextCapped, markProviderOutcome, providerAttemptRecorder, releaseHandlerFailure, releaseProviderFailure, requireUser, toolArgs } from "../_shared/guard.ts";
import { duplicateResponse, keepResult } from "../_shared/result_store.ts";
import { localHour } from "../_shared/sleep.ts";
import { cleanSuggestions, profileRestrictionsUnavailable } from "./suggestions.ts";

/** Output ceiling — the reply is a short list of meals. */
const MAX_TOKENS = 900;
const MAX_BODY_BYTES = 16 * 1024;
const MAX_PROMPT_BYTES = 14 * 1024;

/** The six `meal_type` values `log-meal.tsx` writes, plus the client's "any". */
const MEAL_TYPES = ["breakfast", "lunch", "dinner", "snack", "preworkout", "postworkout", "any"] as const;

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  const method = postOnly(req);
  if (method) return method;

  let reservation: Awaited<ReturnType<typeof aiGate>> | null = null;
  let providerDispatched = false;
  try {

    const caller = await requireUser(req);
    if (caller instanceof Response) return caller;
    const { userId, supabase } = caller;

    /*
      The body first, the quota after. `claimCall` counts a request whether or
      not the gateway is reached, so a malformed one used to cost a call for
      nothing — see the same note in `ai-coach`.
    */
    /* An unparseable body is a 400 here, not `{}` past the gate (SEC-19, `readJsonBody`). */
    const body = await readJsonBody(req, MAX_BODY_BYTES);
    if (body instanceof Response) return body;
    const { meal_type, lang: asked_lang = "vi", date, tzOffset } = body;
    // es → nhánh tiếng Anh, đổi sang tiếng Tây Ban Nha khi gửi (`forSpanish`).
    const lang = promptLang(asked_lang);

    /*
      `meal_type` is copied into the prompt below. It used to go there exactly
      as sent, with no length limit and no domain — measured, a 200,000-char
      `meal_type` produced a 202,240-char request to a paid gateway for one unit
      of a quota that counts calls, not size. The client only ever sends one of
      the seven words below, so anything else is not a shorter version of a
      request, it is a different request.
    */
    const mealType = oneOf(meal_type, MEAL_TYPES);

    /*
      Present-but-malformed input is a 400 before the gate, not a silent
      default past it: an unrecognised `meal_type` used to become "any", an
      unreadable `date` became today (UTC), and a non-numeric `tzOffset`
      became "no time of day" — each quietly answering a different request
      than the one sent, and each spending quota to do it. Absent fields
      keep their defaults; the client always sends all three.
    */
    if (meal_type !== undefined && mealType === null) return json({ error: "meal_type is not a known meal" }, 400);
    if (date !== undefined && localDate(date) === null) return json({ error: "date must be YYYY-MM-DD" }, 400);
    if (tzOffset !== undefined &&
        (typeof tzOffset !== "number" || !Number.isFinite(tzOffset) || Math.abs(tzOffset) > 900)) {
      return json({ error: "tzOffset must be minutes within ±900" }, 400);
    }

    const gate = await aiGate(supabase, "ai-meal-suggest", userId, req, body);
    reservation = gate;
    if (gate.status === "paused") return featurePausedResponse();
    if (gate.status === "denied") return quotaExceeded();
    // Identical retry: replay the kept result, or 409 (in progress / unrecoverable).
    if (gate.status === "duplicate" || gate.status === "conflict") return await duplicateResponse(gate);
    /* Validated above — see `localDate`. */
    const today = localDate(date) ?? new Date().toISOString().split("T")[0];

    const [profileRes, dailyLogRes, favFoodsRes] = await Promise.all([
      supabase.from("profiles").select("*").eq("user_id", userId).single(),
      supabase.from("daily_logs").select("kcal, protein_g, carbs_g, fat_g").eq("user_id", userId).eq("date", today).single(),
      supabase.from("food_items").select("name, kcal, protein_g, carbs_g, fat_g, serving_g").eq("user_id", userId).eq("is_favorite", true).limit(10),
    ]);

    /*
      A profile that could not be read is not a profile with no allergies.
      "No row" (PGRST116) proceeds as before — onboarding unfinished, no
      restrictions on file — but any other read error leaves the allergen
      list unknown, and answering with unfiltered suggestions would drop
      the AI-02 safety net silently. Fail closed instead: throwing here
      releases the reservation (nothing was dispatched to the provider)
      and returns a retryable 500, so the user is not charged a call for
      an answer the server could not make safe.
    */
    if (profileRestrictionsUnavailable(profileRes.error)) {
      console.error("ai-meal-suggest profile read failed:", profileRes.error?.code ?? "unknown");
      throw new Error("profile read failed");
    }
    const profile = profileRes.data;
    const todayLog = dailyLogRes.data;
    const favFoods = favFoodsRes.data ?? [];

    /*
      ── a target that could not be read is not a target of 2200 ──

      This used to be `(profile?.tdee_target_kcal ?? 2200) - eaten`, and the
      same for the three macros. `profileRes.error` was never looked at, so a
      failed read of the profile row did not fail — it became somebody whose
      target is 2,200 kcal, 150 g of protein, 250 of carbs and 70 of fat. The
      model was then told, as fact, how much of that budget was left, and it
      suggested three meals to fill a budget that belongs to nobody.

      For a person on 1,600 that is a 600 kcal overshoot recommended with
      complete confidence. Same failure the daily-log rebuild had — an error
      swallowed and replaced by a plausible default — arriving here through a
      `??`.

      `null` says the honest thing, and the prompt below is told what to do
      with it: suggest meals, do not state a budget.
    */
    const targets = profile && {
      kcal: Number(profile.tdee_target_kcal),
      protein_g: Number(profile.macro_protein_g),
      carbs_g: Number(profile.macro_carbs_g),
      fat_g: Number(profile.macro_fat_g),
    };
    /* A profile row can exist with the target columns still null — the
       onboarding maths has not run. `Number(null)` is 0 and `Number(undefined)`
       is NaN, and neither is a calorie target. */
    const haveTargets = !!targets && Object.values(targets).every((v) => Number.isFinite(v) && v > 0);
    const remaining = haveTargets
      ? {
          kcal: targets.kcal - (Number(todayLog?.kcal) || 0),
          protein_g: targets.protein_g - (Number(todayLog?.protein_g) || 0),
          carbs_g: targets.carbs_g - (Number(todayLog?.carbs_g) || 0),
          fat_g: targets.fat_g - (Number(todayLog?.fat_g) || 0),
        }
      : null;

    const ctx = {
      goal: profile?.goal,
      dietary_preference: profile?.dietary_preference,
      allergies: profile?.allergies,
      disliked_foods: profile?.disliked_foods,
      remaining_macros: remaining,
      meal_type: mealType ?? "any",
      favorite_foods: favFoods,
      /* Was the hour in UTC, on a Deno host — "fit the time of day" below then
         fitted a time of day the caller was not in. `null` when the client did
         not say, rather than a confidently wrong hour. */
      current_hour: localHour(tzOffset),
    };

    providerDispatched = true;
    const outcome = await callAI({
        max_tokens: MAX_TOKENS,
        messages: [
          {
            role: "system",
            content: fillData(forSpanish(lang === "en"
              ? `You are a nutrition AI. Suggest 3 meals that fit the remaining macros and the user's preferences. Reply in English.

DATA: ${DATA_SLOT}

PRINCIPLES:
- A null or missing field was NOT MEASURED. It is not a zero. Never state or imply a number the data does not contain
- Compute accurate macros for each suggestion
- Prefer favorite foods when they fit
- Avoid allergies and disliked foods
- Fit the time of day; if current_hour is null, do not mention or assume a time of day
- If remaining_macros is null, the app could not read this person's targets: suggest balanced meals and do NOT state or imply any remaining calorie or macro budget
- If a remaining value is negative they are already over that target for today: suggest something light, and do not present the negative number as an allowance
- Realistic, easy-to-cook suggestions. All names/descriptions in English.`
              : `Bạn là AI dinh dưỡng. Gợi ý 3 bữa ăn phù hợp với macros còn lại và sở thích người dùng. Trả lời bằng tiếng Việt.

DỮ LIỆU: ${DATA_SLOT}

NGUYÊN TẮC:
- Trường nào null hoặc không có nghĩa là CHƯA ĐO ĐƯỢC, không phải bằng 0. Đừng bao giờ nêu hay ám chỉ một con số mà dữ liệu không có
- Tính toán macros chính xác cho mỗi gợi ý
- Ưu tiên thực phẩm yêu thích nếu phù hợp
- Tránh allergies và disliked foods
- Phù hợp với thời điểm trong ngày; nếu current_hour là null thì không nhắc và không suy đoán thời điểm trong ngày
- Nếu remaining_macros là null nghĩa là app không đọc được mục tiêu của người này: gợi ý bữa cân đối và TUYỆT ĐỐI không nói hay ám chỉ còn bao nhiêu calo/macro
- Nếu một giá trị remaining âm nghĩa là hôm nay họ đã vượt mục tiêu đó: gợi ý bữa nhẹ, và không trình bày con số âm như một hạn mức còn được ăn
- Gợi ý thực tế, dễ nấu`, asked_lang), JSON.stringify(capPromptValue(ctx, { maxStringChars: 96, maxArrayItems: 16 }))),
          },
        ],
        tools: [
          {
            type: "function",
            function: {
              name: "suggest_meals",
              description: "Suggest meals based on remaining macros",
              parameters: {
                type: "object",
                properties: {
                  suggestions: {
                    type: "array",
                    items: {
                      type: "object",
                      properties: {
                        name: { type: "string" },
                        description: { type: "string" },
                        kcal: { type: "number" },
                        protein_g: { type: "number" },
                        carbs_g: { type: "number" },
                        fat_g: { type: "number" },
                        ingredients: { type: "array", items: { type: "string" } },
                        prep_time_min: { type: "number" },
                      },
                      required: ["name", "description", "kcal", "protein_g", "carbs_g", "fat_g", "ingredients", "prep_time_min"],
                      additionalProperties: false,
                    },
                  },
                },
                required: ["suggestions"],
                additionalProperties: false,
              },
            },
          },
        ],
        tool_choice: { type: "function", function: { name: "suggest_meals" } },
    }, { maxBytes: MAX_PROMPT_BYTES, attemptRecorder: providerAttemptRecorder(gate) });
    markProviderOutcome(reservation, outcome);
    if (outcome.kind === "too_large" || outcome.kind === "no_provider" ||
        (outcome.kind === "evidence_unavailable" && !outcome.uncertainAttempt)) providerDispatched = false;

    /* `outcome` không có response: chưa cấu hình (chưa gửi) hoặc không liên lạc được (có thể đã gửi) — releaseProviderFailure phân loại hai ca; khác hẳn với
       "bên nào đó trả lỗi". Cổng cũ hỏi `if (!AI_KEY)`, và câu đó nay sai: thiếu
       khoá CHÍNH không còn nghĩa là thiếu AI, vì bên dự phòng có thể đã có. */
    const response = outcome.kind === "response" ? outcome.response : null;
    if (!response) { await releaseProviderFailure(reservation, outcome); return opaque(new Error("no ai provider configured"), "ai_unavailable"); }

    if (!response.ok) {
      await releaseProviderFailure(reservation, outcome);
      if (response.status === 429) {
        return new Response(JSON.stringify({ error: "Rate limited" }), { status: 429, headers: { ...corsHeaders, "Content-Type": "application/json" } });
      }
      if (response.status === 402) {
        return new Response(JSON.stringify({ error: "Credits exhausted" }), { status: 402, headers: { ...corsHeaders, "Content-Type": "application/json" } });
      }
      const t = await readResponseTextCapped(response);
      console.error("AI error:", response.status, t);
      return new Response(JSON.stringify({ error: "ai_unavailable" }), { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }

    /* Ghi TOKEN, không ghi lượt: hai lượt cùng loại chênh nhau hai bậc, nên
       lượt gọi chặn được lạm dụng còn token mới tính được tiền. Đọc thân và ghi
       sổ là MỘT bước — tách ra thì một thân không đọc được sẽ ném qua dòng ghi
       sổ và thành một 500 không ai đếm. Xem `aiPayload`. */
    const result = await aiPayload(supabase, "ai-meal-suggest", response, gate);
    if (!result) return opaque(new Error("provider returned a non-JSON body"), "ai_incomplete", 502);
    /* Thiếu tool call là HỎNG, không phải "không có gợi ý nào" — xem `toolArgs`.
       Danh sách rỗng bên trong một tool call hợp lệ thì vẫn là câu trả lời thật. */
    const args = toolArgs(result, "suggest_meals");
    if (!args) return opaque(new Error("model returned no usable tool call"), "ai_incomplete", 502);
    /*
      AI-02: the tool schema is what the model is asked to follow, not what
      it is made to follow, and "avoid allergies" was only a prompt line.
      Nothing reaches the client unvalidated now — implausible numbers and
      dishes matching the user's allergies/disliked foods are dropped (never
      clamped, never edited), and an all-dropped reply is an empty list with
      a reason rather than a fabricated replacement. The filter matches the
      words the model wrote; it cannot see a hidden ingredient, so this
      response must never be presented as allergen-free. See
      `suggestions.ts`.
    */
    const cleaned = cleanSuggestions(args.suggestions, {
      allergies: profile?.allergies,
      disliked_foods: profile?.disliked_foods,
    });
    if (cleaned.dropped_invalid > 0 || cleaned.dropped_restricted > 0) {
      console.error(
        "ai-meal-suggest dropped suggestions:",
        JSON.stringify({
          invalid: cleaned.dropped_invalid,
          restricted: cleaned.dropped_restricted,
          kept: cleaned.suggestions.length,
        }),
      );
    }

    return await keepResult(gate, new Response(JSON.stringify({
      suggestions: cleaned.suggestions,
      ...(cleaned.empty_reason ? { empty_reason: cleaned.empty_reason } : {}),
    }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    }));
  } catch (e) {
    await releaseHandlerFailure(reservation, providerDispatched);
    console.error("ai-meal-suggest error:", e);
    return opaque(e, "ai_failed");
  }
});

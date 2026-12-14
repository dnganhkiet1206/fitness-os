import { callAI, promptLang } from "../_shared/ai.ts";
import { capPromptValue } from "../_shared/caps.ts";
import { DATA_SLOT, fillData, forSpanish } from "../_shared/prompt-slots.ts";
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

import { aiGate, aiPayload, corsHeaders, json, localDate, opaque, featurePausedResponse, quotaExceeded, postOnly, readJsonBody, readResponseTextCapped, markProviderOutcome, providerAttemptRecorder, releaseHandlerFailure, releaseProviderFailure, requireUser, toolArgs } from "../_shared/guard.ts";
import { duplicateResponse, keepResult } from "../_shared/result_store.ts";
import { recoveryMeasured } from "../_shared/readiness.ts";
import { asleepMinutes, localHour, SLEEP_COLUMNS } from "../_shared/sleep.ts";
import { readWaterUnit, waterAmount, waterRule } from "../_shared/water.ts";

/** Output ceiling — the reply is a handful of one-line nudges. */
const MAX_TOKENS = 700;
const MAX_BODY_BYTES = 16 * 1024;
const MAX_PROMPT_BYTES = 14 * 1024;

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
    const { lang: asked_lang = "vi", date, tzOffset, waterUnit } = body;
    /* Đơn vị nước của người dùng (27/10): "oz" → số nước gửi model bằng oz; app cũ
       không gửi → "ml", payload như trước. */
    const water_unit = readWaterUnit(waterUnit);
    // es → nhánh tiếng Anh, đổi sang tiếng Tây Ban Nha khi gửi (`forSpanish`).
    const lang = promptLang(asked_lang);

    const gate = await aiGate(supabase, "ai-smart-nudges", userId, req, body);
    reservation = gate;
    if (gate.status === "paused") return featurePausedResponse();
    if (gate.status === "denied") return quotaExceeded();
    // Identical retry: replay the kept result, or 409 (in progress / unrecoverable).
    if (gate.status === "duplicate" || gate.status === "conflict") return await duplicateResponse(gate);
    /* Prefer the client's local calendar date; fall back to server UTC.
       Validated, because the arithmetic two lines down is `new Date(...)` and
       an unusable string makes an Invalid Date whose `toISOString()` throws —
       a 500 with the quota above already counted. `ai-weekly-review` was fixed
       for exactly this; the check is shared now so a third function cannot
       miss it. Measured: date "not-a-date" → RangeError → 500, quota 1. */
    const today = localDate(date) ?? new Date().toISOString().split("T")[0];
    const threeDaysAgo = new Date(`${today}T00:00:00Z`);
    threeDaysAgo.setDate(threeDaysAgo.getDate() - 3);
    const daysAgo3 = threeDaysAgo.toISOString().split("T")[0];

    const [profileRes, dailyLogsRes, sleepRes, waterRes] = await Promise.all([
      supabase.from("profiles").select("*").eq("user_id", userId).single(),
      supabase.from("daily_logs").select("date, kcal, protein_g, carbs_g, fat_g, readiness_score, readiness_status, readiness_explain, sleep_duration_min, steps, volume_load").eq("user_id", userId).gte("date", daysAgo3).order("date", { ascending: false }).limit(3),
      supabase.from("sleep_logs").select(`quality, deep_min, rem_min, light_min, ${SLEEP_COLUMNS}`).eq("user_id", userId).order("waketime", { ascending: false }).limit(3),
      supabase.from("water_logs").select("amount_ml, date").eq("user_id", userId).eq("date", today),
    ]);

    const profile = profileRes.data;
    const dailyLogs = dailyLogsRes.data ?? [];
    const sleepLogs = sleepRes.data ?? [];
    const waterRows = waterRes.data ?? [];
    const waterReadFailed = Boolean(waterRes.error);
    const waterLogged = !waterReadFailed && waterRows.length > 0;
    const nutritionReadFailed = Boolean(dailyLogsRes.error);
    const waterToday = waterRows.reduce((sum: number, w: any) => sum + (w.amount_ml || 0), 0);

    const ctx = {
      profile: profile ? {
        goal: profile.goal,
        tdee: profile.tdee_target_kcal,
        protein_target: profile.macro_protein_g,
        sleep_target_hours: profile.sleep_target_hours,
        ...(water_unit === "oz"
          ? { water_target_oz: profile.water_target_ml == null ? null : waterAmount(Number(profile.water_target_ml), "oz") }
          : { water_target_ml: profile.water_target_ml }),
      } : null,
      /*
        ── mapped, because the select now fetches something the model must not see ──

        This was `recent_days: dailyLogs` — the selected rows, forwarded whole.
        That was fine while every selected column was one the model should read.
        `readiness_explain` is not: it is the engine's internal token
        (`"hrv:50|sleep:65"`), a second copy of numbers already in the payload
        and one more string to misquote. It is fetched only so the boolean below
        can be derived from it.

        Every field the passthrough sent is listed here. A row carries more
        columns than a model needs, and the way that goes wrong is silently —
        so the mapping is explicit and `tools/readiness-confidence.mjs` asserts
        both halves: the token never leaves, and nothing that used to leave
        stopped leaving.
      */
      nutrition_read_failed: nutritionReadFailed,
      recent_days: nutritionReadFailed ? [] : dailyLogs.map((d: any) => {
        // Per-metric: one measured macro does not prove the others were
        // measured. Null/zero/non-finite stays unknown (null), never 0.
        const measured = (value: unknown) =>
          value !== null && value !== undefined && Number.isFinite(Number(value)) && Number(value) > 0
            ? Number(value)
            : null;
        const kcal = measured(d.kcal);
        const protein = measured(d.protein_g);
        const carbs = measured(d.carbs_g);
        const fat = measured(d.fat_g);
        const nutritionLogged = [kcal, protein, carbs, fat].some((value) => value !== null);
        return {
        date: d.date,
        nutrition_logged: nutritionLogged,
        kcal,
        protein_g: protein,
        carbs_g: carbs,
        fat_g: fat,
        /* 19/10: không có chiều phục hồi → app hiện "chưa đủ dữ liệu", nên mô
           hình cũng không được thấy điểm (từng sinh "Sẵn sàng 80" cạnh dòng ấy). */
        readiness_score: recoveryMeasured(d.readiness_explain) ? d.readiness_score : null,
        readiness_status: recoveryMeasured(d.readiness_explain) ? d.readiness_status : null,
        recovery_measured: recoveryMeasured(d.readiness_explain),
        sleep_duration_min: d.sleep_duration_min,
        steps: d.steps,
        volume_load: d.volume_load,
      };
      }),
      recent_sleep: sleepLogs.map((s: any) => ({
        bedtime: s.bedtime,
        waketime: s.waketime,
        quality: s.quality,
        /*
          The stage sum is only a night's length for a night HealthKit wrote.
          A night typed into `log-sleep` leaves all three boxes empty, stored
          as 0 — so this used to tell the model the person slept **zero
          minutes**, and then ask it for a nudge about their recovery.
        */
        total_min: asleepMinutes(s),
      })),
      water_logged: waterReadFailed ? null : waterLogged,
      water_read_failed: waterReadFailed,
      ...(water_unit === "oz" ? { water_today_oz: waterLogged ? waterAmount(waterToday, "oz") : null } : { water_today_ml: waterLogged ? waterToday : null }),
      /*
        `new Date().getHours()` here was the hour in UTC, on a Deno host. The
        prompt below branches on it ("if evening: remind to sleep early; if
        morning: remind water + protein"), so at UTC+7 somebody got the
        morning nudge at eight in the evening. `null` when the client did not
        say, because a prompt that branches on time of day is better off
        knowing it does not know than being confidently seven hours out.
      */
      current_hour: localHour(tzOffset),
    };

    providerDispatched = true;
    const outcome = await callAI({
        max_tokens: MAX_TOKENS,
        messages: [
          {
            role: "system",
            content: fillData(forSpanish(lang === "en"
              ? `You are an AI habit-reminder assistant. Reply in English. Based on the user's data, create 2-4 short nudges for today.

DATA: ${DATA_SLOT}

IMPORTANT PRINCIPLES:
- nutrition_logged false means no food was logged that day: kcal/protein/carbs/fat are null, never say the user ate 0 kcal or no protein that day
- A null or missing field was NOT MEASURED. Never say the user slept nothing, drank nothing or trained none because a field is null — skip that topic instead
- nutrition_read_failed=true means the nutrition history could not be read; do not draw conclusions about intake. nutrition_logged=false means no food was logged that day. Ignore that day's nutrition fields entirely; never describe them as zero intake or a calorie/protein shortfall.
- water_read_failed=true or water_logged=null means hydration history could not be established; skip hydration conclusions. water_logged=false means the query succeeded but no water was logged; never infer zero drinking.
- readiness is 0-100 and measures TRAINING CAPACITY — HRV, resting heart rate, sleep and training load combined over whichever were actually measured. readiness_status describes that capacity state. Neither is a direct measurement of recovery
- recovery_measured says only whether a recovery component (HRV, resting heart rate or sleep) was measured that day. It does NOT say recovery was good or bad. When it is false, never say or imply from readiness alone that the user is recovered, unrecovered, fatigued or needs recovery — the app has no reading for it. When it is true, recovery wording is allowed only as far as the readings themselves support
- On a day where recovery_measured is false, readiness and readiness_status are null: the app could not score that day (training load alone is not a readiness score) and shows "not enough data". Never state a readiness number or state for such a day.
- current_hour is null when the app does not know the local time: then do not mention or assume a time of day
- NEVER predict or diagnose any health condition or illness
- ONLY remind about simple things everyone knows but forgets: drink water, sleep enough, eat enough, rest
- Each nudge max 60 characters
- Base it on real data, not generic
- Prioritize: biggest shortfall first
- Time of day from current_hour: 5-10 morning → water + protein; 11-17 → meals, steps, training; 18-21 evening → dinner protein, wind down, sleep early; 22-4 late night → ONLY sleep and rest (never water, food, steps or training at night)
- Do not give medical advice in any form
- Every nudge in English, including when the data contains Vietnamese words
${waterRule(water_unit, "en")}`
              : `Bạn là AI hỗ trợ nhắc nhở thói quen sinh hoạt. Trả lời bằng tiếng Việt. Dựa trên dữ liệu người dùng, tạo 2-4 gợi ý ngắn gọn cho hôm nay.

DỮ LIỆU: ${DATA_SLOT}

NGUYÊN TẮC QUAN TRỌNG:
- nutrition_logged false nghĩa là hôm đó chưa ghi bữa ăn: kcal/đạm/tinh bột/béo là null, tuyệt đối không nói người dùng ăn 0 kcal hay không có đạm hôm đó
- Trường nào null hoặc không có nghĩa là CHƯA ĐO ĐƯỢC. Đừng bao giờ nói người dùng không ngủ, không uống nước hay không tập chỉ vì trường đó null — hãy bỏ qua chủ đề đó
- nutrition_read_failed=true nghĩa là không đọc được lịch sử dinh dưỡng; không kết luận về lượng ăn. nutrition_logged=false nghĩa là ngày đó chưa ghi bữa ăn. Bỏ qua hoàn toàn các trường dinh dưỡng của ngày ấy; không được coi là ăn 0 kcal hoặc thiếu calo/đạm.
- water_read_failed=true hoặc water_logged=null nghĩa là không xác định được lịch sử uống nước; bỏ qua kết luận về nước. water_logged=false nghĩa là truy vấn thành công nhưng không có log nước; không suy ra người dùng uống 0 ml.
- readiness thang 0-100, đo KHẢ NĂNG TẬP LUYỆN — ghép HRV, nhịp tim nghỉ, giấc ngủ và tải tập trên những chiều thật sự đo được. readiness_status mô tả trạng thái khả năng đó. Cả hai đều KHÔNG phải phép đo trực tiếp về phục hồi
- recovery_measured chỉ cho biết hôm đó CÓ đo được một chiều phục hồi (HRV, nhịp tim nghỉ hoặc giấc ngủ) hay không. Nó KHÔNG nói phục hồi tốt hay kém. Khi nó là false, tuyệt đối không dựa vào mỗi readiness để nói hay ám chỉ người dùng đã hồi, chưa hồi, đang mệt hay cần phục hồi — app không có số liệu đó. Khi nó là true, chỉ được dùng ngôn ngữ phục hồi trong phạm vi các chỉ số thật sự cho thấy
- Ngày nào recovery_measured là false thì readiness và readiness_status là null: app không chấm được ngày đó (chỉ có tải tập thì chưa phải điểm sẵn sàng) và hiện "chưa đủ dữ liệu". Không bao giờ nói ra điểm hay trạng thái sẵn sàng cho ngày ấy.
- current_hour là null khi app không biết giờ địa phương: khi đó không nhắc và không suy đoán thời điểm trong ngày
- KHÔNG BAO GIỜ dự đoán hay chẩn đoán tình trạng sức khoẻ, bệnh lý
- CHỈ nhắc nhở những việc đơn giản ai cũng biết nhưng hay quên: uống nước, ngủ đủ, ăn đủ chất, nghỉ ngơi
- Mỗi nudge tối đa 60 ký tự
- Dựa trên dữ liệu thực, không generic
- Ưu tiên: thiếu hụt lớn nhất trước
- Thời điểm theo current_hour: 5-10 giờ sáng → uống nước + protein; 11-17 giờ → bữa ăn, bước chân, tập; 18-21 giờ tối → đạm bữa tối, thả lỏng, ngủ sớm; 22-4 giờ đêm khuya → CHỈ nhắc ngủ và nghỉ (không bao giờ nhắc uống nước, ăn, đi bộ hay tập lúc đêm)
- Không đưa lời khuyên y tế dưới bất kỳ hình thức nào
- Mọi gợi ý viết bằng tiếng Việt
${waterRule(water_unit, "vi")}`, asked_lang), JSON.stringify(capPromptValue(ctx, { maxStringChars: 160, maxArrayItems: 12 }))),
          },
        ],
        tools: [
          {
            type: "function",
            function: {
              name: "generate_nudges",
              description: "Generate smart nudges for user",
              parameters: {
                type: "object",
                properties: {
                  nudges: {
                    type: "array",
                    items: {
                      type: "object",
                      properties: {
                        type: { type: "string", enum: ["hydration", "sleep", "protein", "steps", "recovery", "nutrition", "training"] },
                        message: { type: "string" },
                        priority: { type: "string", enum: ["high", "medium", "low"] },
                        icon: { type: "string" },
                      },
                      required: ["type", "message", "priority", "icon"],
                      additionalProperties: false,
                    },
                  },
                },
                required: ["nudges"],
                additionalProperties: false,
              },
            },
          },
        ],
        tool_choice: { type: "function", function: { name: "generate_nudges" } },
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
        return new Response(JSON.stringify({ error: "Rate limited" }), {
          status: 429, headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }
      if (response.status === 402) {
        return new Response(JSON.stringify({ error: "Credits exhausted" }), {
          status: 402, headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }
      const t = await readResponseTextCapped(response);
      console.error("AI error:", response.status, t);
      return new Response(JSON.stringify({ error: "ai_unavailable" }), {
        status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    /* Ghi TOKEN, không ghi lượt: hai lượt cùng loại chênh nhau hai bậc, nên
       lượt gọi chặn được lạm dụng còn token mới tính được tiền. Đọc thân và ghi
       sổ là MỘT bước — tách ra thì một thân không đọc được sẽ ném qua dòng ghi
       sổ và thành một 500 không ai đếm. Xem `aiPayload`. */
    const result = await aiPayload(supabase, "ai-smart-nudges", response, gate);
    if (!result) return opaque(new Error("provider returned a non-JSON body"), "ai_incomplete", 502);
    /* Xem `toolArgs`: thiếu tool call là hỏng, mảng rỗng thì không. */
    const args = toolArgs(result, "generate_nudges");
    if (!args) return opaque(new Error("model returned no usable tool call"), "ai_incomplete", 502);
    const nudges = Array.isArray(args.nudges) ? args.nudges : [];

    return await keepResult(gate, new Response(JSON.stringify({ nudges }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    }));
  } catch (e) {
    await releaseHandlerFailure(reservation, providerDispatched);
    console.error("ai-smart-nudges error:", e);
    return opaque(e, "ai_failed");
  }
});

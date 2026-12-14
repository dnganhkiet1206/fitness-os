import { callAI, promptLang } from "../_shared/ai.ts";
import { capPromptValue } from "../_shared/caps.ts";
import { DATA_SLOT, fillData, forSpanish } from "../_shared/prompt-slots.ts";
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

import { aiGate, aiPayload, corsHeaders, json, localDate, opaque, featurePausedResponse, quotaExceeded, postOnly, readJsonBody, readResponseTextCapped, markProviderOutcome, providerAttemptRecorder, releaseHandlerFailure, releaseProviderFailure, requireUser, toolArgs } from "../_shared/guard.ts";
import { duplicateResponse, keepResult } from "../_shared/result_store.ts";
import { recoveryMeasured } from "../_shared/readiness.ts";

/** Output ceiling — the reply is a structured review, not an essay. */
const MAX_TOKENS = 1200;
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
      `week_start` was taken on trust and handed to `new Date()`. Anything that
      is not a date makes an Invalid Date, `toISOString()` throws two lines
      later, and the request ends as a 500 — with the call already counted,
      because the quota was claimed before the body was read. Same shape check
      `ai-coach` already applies to its own `date`.
    */
    /* An unparseable body is a 400 here, not `{}` (SEC-19, `readJsonBody`). */
    const body = await readJsonBody(req, MAX_BODY_BYTES);
    if (body instanceof Response) return body;
    const { week_start, lang: asked_lang = "vi", today: asked_today } = body;
    // es → nhánh tiếng Anh, đổi sang tiếng Tây Ban Nha khi gửi (`forSpanish`).
    const lang = promptLang(asked_lang);
    /*
      The shape check this used to do was `^\d{4}-\d{2}-\d{2}$` and nothing
      more, which `9999-99-99` satisfies — and `new Date("9999-99-99")` is an
      Invalid Date whose `toISOString()` throws four lines down. Same 500, same
      already-counted quota, from the same parameter the earlier fix was about;
      a shape is not a date. `localDate` does both, in one place the other
      functions use too.
    */
    if (localDate(week_start) === null) {
      return json({ error: "week_start must be YYYY-MM-DD" }, 400);
    }

    const gate = await aiGate(supabase, "ai-weekly-review", userId, req, body);
    reservation = gate;
    if (gate.status === "paused") return featurePausedResponse();
    if (gate.status === "denied") return quotaExceeded();
    // Identical retry: replay the kept result, or 409 (in progress / unrecoverable).
    if (gate.status === "duplicate" || gate.status === "conflict") return await duplicateResponse(gate);

    const weekEnd = new Date(week_start);
    weekEnd.setDate(weekEnd.getDate() + 6);
    const endStr = weekEnd.toISOString().split("T")[0];

    // Fetch 28 days for ACWR context
    const monthStart = new Date(week_start);
    monthStart.setDate(monthStart.getDate() - 21);

    const [profileRes, dailyRes, sleepRes, workoutRes, prevWeekRes] = await Promise.all([
      supabase.from("profiles").select("*").eq("user_id", userId).single(),
      supabase.from("daily_logs").select("*").eq("user_id", userId).gte("date", monthStart.toISOString().split("T")[0]).lte("date", endStr).order("date").limit(64),
      supabase.from("sleep_logs").select("*").eq("user_id", userId).gte("waketime", `${week_start}T00:00:00`).lte("waketime", `${endStr}T23:59:59`).order("waketime").limit(64),
      /* `pain_flags` đã bỏ — cột ấy chưa bao giờ được ghi bằng gì khác một mảng
         rỗng gõ cứng. Xem chú thích cùng nội dung trong `ai-coach/index.ts`. */
      supabase.from("workout_sessions").select("template_name, volume_load, session_rpe, date_time").eq("user_id", userId).gte("date_time", `${week_start}T00:00:00`).lte("date_time", `${endStr}T23:59:59`).order("date_time").limit(200),
      supabase.from("daily_logs").select("date, kcal, protein_g, volume_load, readiness_score").eq("user_id", userId).gte("date", monthStart.toISOString().split("T")[0]).lt("date", week_start).order("date").limit(64),
    ]);

    const profile = profileRes.data;
    const allLogs = dailyRes.data ?? [];
    const weekLogs = allLogs.filter(l => l.date >= week_start && l.date <= endStr);
    const sleepLogs = sleepRes.data ?? [];
    const workouts = workoutRes.data ?? [];

    /*
      ── the model was being handed the same trap the screen fell into ──

      `weekLogs` is one row per `daily_logs` row, and a row is not a meal. The
      health sync upserts `{ user_id, date, steps }` for finished HealthKit days
      and an upsert **creates** the row; a day whose only meal is deleted keeps
      its row at zero too. So the payload carried days reading
      `kcal: 0, protein_g: 0, steps: 7400`, and any average taken over them is
      the truth multiplied by `days logged / 7` — measured on PostgreSQL 16.13
      as 900 kcal for somebody eating 2,100 on each of the three days they
      logged.

      The rows stay: a per-day fact is a fact, and the model can see which days
      have food and which do not. What is added is the average *already taken
      over the right population*, so the number the model reasons from is not
      one it has to derive from rows whose zeros mean "not recorded".

      Per metric, not one shared "logged day" predicate: `LOGGED_DAY_FILTER`
      answers *"was this a logged day"*, and a workout-only day answers yes
      while carrying no calories. Measured, three meal days plus two
      workout-only days plus two step-only days — truth 2,100, that filter
      1,260, per-metric 2,100. The same convention `adaptiveTDEE` keeps.
    */
    const nutritionMean = (rows: any[], key: string) => {
      const vals = rows.map((l) => Number(l[key])).filter((v) => Number.isFinite(v) && v > 0);
      return vals.length ? Math.round(vals.reduce((s, v) => s + v, 0) / vals.length) : null;
    };
    /* Block-bodied like the one above, and deliberately so: `tools/nutrition-averages.mjs`
       lifts both of these out of this file and runs them, rather than keeping a
       second copy that would agree with itself. One extraction shape for both. */
    const nutritionDays = (rows: any[], key: string) => {
      return rows.filter((l) => Number(l[key]) > 0).length;
    };

    /*
      The running week's averages leave today out, as the app's card does
      (`WeeklyReview.summarize(today:)`, Kiệt 27/10): an unfinished day is not a
      day's eating. Measured 28/10 on the simulator: the card said 298 kcal/day
      and the AI 479 for the same week, because today's half-day sat in the
      server's mean. The server cannot know the user's day, so the app sends it;
      without `today` (older builds) every day of the week counts, as before.
      Totals and the per-day rows still include today.
    */
    const today = localDate(asked_today);
    const averaged = today ? weekLogs.filter((l) => l.date < today) : weekLogs;

    const ctx = {
      profile: profile ? { goal: profile.goal, tdee: profile.tdee_target_kcal, protein: profile.macro_protein_g, sleep_target: profile.sleep_target_hours, training_level: profile.training_level } : null,
      week: {
        /* Averages over the days that carry each metric; `null` when there are
           none, because "no nutrition was recorded" is not the number 0. */
        nutrition: {
          avg_kcal: nutritionMean(averaged, "kcal"),
          kcal_days: nutritionDays(averaged, "kcal"),
          avg_protein_g: nutritionMean(averaged, "protein_g"),
          protein_days: nutritionDays(averaged, "protein_g"),
          days_in_week: weekLogs.length,
          /* The day left out of the averages, when the week is still running. */
          excludes_today: averaged.length < weekLogs.length ? today : null,
        },
        /*
          `recovery_measured` rather than `readiness_explain`: the row already
          carries the token (this query selects `*`), and the model needs the
          one fact it encodes, not the string. A week of readiness scores built
          from training load alone is not evidence about how somebody recovered
          — in either direction — and this is the only field that says so.

          It describes the row as stored, and since Chain AO that is a stronger
          statement than it was. The windows behind a rebuild used to be
          anchored at the present with no upper bound (BUG-106), so a past day
          could be rescored against a week that came after it; they are now the
          seven and twenty-eight days ending with the day itself, and a rebuilt
          row is a fact about its own date.

          One caveat survives and is not this function's to fix: a row only
          takes the new meaning when something rebuilds it. Rows written before
          the fix, and never touched since, still carry the old semantics. The
          prompt does not present any day's readiness as temporally settled, so
          nothing here over-claims either way.
        */
        logs: weekLogs.slice(-14).map(l => ({ date: l.date, kcal: l.kcal, protein_g: l.protein_g, carbs_g: l.carbs_g, fat_g: l.fat_g, volume_load: l.volume_load, readiness: recoveryMeasured(l.readiness_explain) ? l.readiness_score : null, readiness_status: recoveryMeasured(l.readiness_explain) ? l.readiness_status : null, recovery_measured: recoveryMeasured(l.readiness_explain), steps: l.steps, sleep_min: l.sleep_duration_min })),
        sleep: sleepLogs.slice(-14).map(s => ({ date: new Date(s.waketime).toISOString().split("T")[0], quality: s.quality, deep_min: s.deep_min, rem_min: s.rem_min, light_min: s.light_min })),
        workouts: workouts.slice(-30).map(w => ({ date: new Date(w.date_time).toISOString().split("T")[0], name: w.template_name, volume: w.volume_load, rpe: w.session_rpe })),
      },
      month_context: { total_logs: allLogs.length, avg_volume_28d: allLogs.reduce((s: number, l: any) => s + (Number(l.volume_load) || 0), 0) / Math.max(allLogs.length, 1) },
    };

    providerDispatched = true;
    const outcome = await callAI({
        max_tokens: MAX_TOKENS,
        messages: [
          {
            role: "system",
            content: fillData(forSpanish(lang === "en"
              ? `You are an AI assistant for weekly lifestyle-habit tracking. Analyze the data and give observations + suggestions in English.

DATA: ${DATA_SLOT}

READING THE DATA:
- readiness is 0-100 and measures TRAINING CAPACITY — HRV, resting heart rate, sleep and training load combined over whichever were actually measured. readiness_status describes that capacity state. Neither is a direct measurement of recovery
- recovery_measured says only whether a recovery component (HRV, resting heart rate or sleep) was measured that day. It does NOT say recovery was good or bad. On days where it is false, never say or imply from readiness alone that the user was recovered, unrecovered, fatigued or needed recovery — the app has no reading for it. Where it is true, recovery wording is allowed only as far as the readings themselves support
- On a day where recovery_measured is false, readiness and readiness_status are null: the app could not score that day (training load alone is not a readiness score) and shows "not enough data". Never state a readiness number or state for such a day.
- week.nutrition.avg_kcal and avg_protein_g are the daily averages the app shows. When excludes_today is a date, that day is not finished and is left out of them: use these numbers, never re-average the rows yourself, and do not judge that day's intake as a full day

IMPORTANT PRINCIPLES:
- NEVER predict, diagnose or detect any illness or health condition
- ONLY comment on lifestyle habits (eating, sleeping, training, hydration) and suggest simple improvements
- Suggestions must be things ordinary people know but often skip
- Do not give medical advice in any form

Return insights (observations from the data) and recommendations (concrete actions for next week). All text in English.`
              : `Bạn là AI hỗ trợ theo dõi thói quen sinh hoạt hàng tuần. Phân tích dữ liệu và đưa ra nhận xét + gợi ý bằng tiếng Việt.

DỮ LIỆU: ${DATA_SLOT}

CÁCH ĐỌC DỮ LIỆU:
- readiness thang 0-100, đo KHẢ NĂNG TẬP LUYỆN — ghép HRV, nhịp tim nghỉ, giấc ngủ và tải tập trên những chiều thật sự đo được. readiness_status mô tả trạng thái khả năng đó. Cả hai đều KHÔNG phải phép đo trực tiếp về phục hồi
- recovery_measured chỉ cho biết hôm đó CÓ đo được một chiều phục hồi (HRV, nhịp tim nghỉ hoặc giấc ngủ) hay không. Nó KHÔNG nói phục hồi tốt hay kém. Với những ngày nó là false, tuyệt đối không dựa vào mỗi readiness để nói hay ám chỉ người dùng đã hồi, chưa hồi, đang mệt hay cần phục hồi — app không có số liệu đó. Với ngày nó là true, chỉ được dùng ngôn ngữ phục hồi trong phạm vi các chỉ số thật sự cho thấy
- Ngày nào recovery_measured là false thì readiness và readiness_status là null: app không chấm được ngày đó (chỉ có tải tập thì chưa phải điểm sẵn sàng) và hiện "chưa đủ dữ liệu". Không bao giờ nói ra điểm hay trạng thái sẵn sàng cho ngày ấy.
- week.nutrition.avg_kcal và avg_protein_g là trung bình mỗi ngày mà app hiện. Khi excludes_today là một ngày, ngày đó chưa xong nên không nằm trong trung bình: dùng đúng các số này, không tự tính lại từ các hàng, và không coi lượng ăn của ngày đó là cả ngày

NGUYÊN TẮC QUAN TRỌNG:
- KHÔNG BAO GIỜ dự đoán, chẩn đoán hay phát hiện bệnh lý hoặc tình trạng sức khoẻ
- CHỈ nhận xét về thói quen sinh hoạt (ăn, ngủ, tập, uống nước) và gợi ý cải thiện đơn giản
- Gợi ý phải là những điều người bình thường đều biết nhưng hay bỏ qua
- Không đưa lời khuyên y tế dưới bất kỳ hình thức nào

Trả về insights (quan sát từ dữ liệu) và recommendations (hành động cụ thể cho tuần tới).`, asked_lang), JSON.stringify(capPromptValue(ctx, { maxStringChars: 120, maxArrayItems: 30 }))),
          },
        ],
        tools: [
          {
            type: "function",
            function: {
              name: "weekly_analysis",
              description: "Generate weekly review analysis",
              parameters: {
                type: "object",
                properties: {
                  summary: { type: "string", description: "1-2 câu tổng kết tuần" },
                  score: { type: "number", description: "Điểm tuần 0-100" },
                  insights: {
                    type: "array",
                    items: {
                      type: "object",
                      properties: {
                        category: { type: "string", enum: ["nutrition", "training", "sleep", "recovery"] },
                        icon: { type: "string" },
                        title: { type: "string" },
                        detail: { type: "string" },
                        trend: { type: "string", enum: ["up", "down", "stable"] },
                      },
                      required: ["category", "icon", "title", "detail", "trend"],
                      additionalProperties: false,
                    },
                  },
                  recommendations: {
                    type: "array",
                    items: {
                      type: "object",
                      properties: {
                        priority: { type: "string", enum: ["high", "medium", "low"] },
                        action: { type: "string" },
                        reason: { type: "string" },
                      },
                      required: ["priority", "action", "reason"],
                      additionalProperties: false,
                    },
                  },
                },
                required: ["summary", "score", "insights", "recommendations"],
                additionalProperties: false,
              },
            },
          },
        ],
        tool_choice: { type: "function", function: { name: "weekly_analysis" } },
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
    const result = await aiPayload(supabase, "ai-weekly-review", response, gate);
    if (!result) return opaque(new Error("provider returned a non-JSON body"), "ai_incomplete", 502);
    /*
      Không còn giá trị mặc định.

      Bản cũ trả `{ summary:"", score:0, … }` khi model không gọi hàm — tức một
      con số 0 về TUẦN CỦA NGƯỜI DÙNG mà không ai từng nói ra. Đó không phải một
      giá trị an toàn, đó là một lời bịa; và nó đi ra ngoài kèm HTTP 200 nên
      không có gì trông như hỏng. Xem `toolArgs`.
    */
    const args = toolArgs(result, "weekly_analysis");
    if (!args) return opaque(new Error("model returned no usable tool call"), "ai_incomplete", 502);
    const analysis = args as { summary?: string; score?: number; insights?: unknown[]; recommendations?: unknown[] };

    return await keepResult(gate, new Response(JSON.stringify(analysis), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    }));
  } catch (e) {
    await releaseHandlerFailure(reservation, providerDispatched);
    console.error("ai-weekly-review error:", e);
    return opaque(e, "ai_failed");
  }
});

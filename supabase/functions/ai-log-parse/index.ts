import { callAI } from "../_shared/ai.ts";
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { aiGate, aiPayload, corsHeaders, json, opaque, postOnly, featurePausedResponse, quotaExceeded, readJsonBody, readResponseTextCapped, markProviderOutcome, providerAttemptRecorder, releaseHandlerFailure, releaseProviderFailure, requireUser } from "../_shared/guard.ts";
import { duplicateResponse, keepResult } from "../_shared/result_store.ts";
import { cleanParse, readContext } from "./parse.ts";
import { capPromptValue } from "../_shared/caps.ts";

/**
 * "Log today": turns a spoken/typed sentence into a fixed JSON list of entries. Writes nothing —
 * the app shows the list and the user taps Save. Every number is range-checked here and again in
 * the app.
 *
 * "Ghi hôm nay" — hiểu câu kể (19/10, chủ dự án: "Koa vẫn chưa đủ hiểu nhiều khi
 * người dùng ghi để log"). Câu kể → danh sách mục theo một khuôn JSON cố định.
 * Hàm này KHÔNG ghi gì: app hiện danh sách, người dùng bấm Lưu. Mọi số đi qua
 * `cleanParse` (dải hợp lệ, không calo) trước khi trả về; app kiểm lại lần nữa.
 * Luật trên máy (`SpokenLog`) vẫn chạy ngay khi gõ và khi mất mạng.
 */
const MAX_CHARS = 600;
const MAX_BODY_BYTES = 32 * 1024;
const MAX_PROMPT_BYTES = 8 * 1024;

const PROMPT = `You turn what a person says about their day into log items for a fitness app. Output ONLY a JSON object, no prose:
{"items":[...],"otherDay":[...],"unclear":[...]}
Item shapes:
- {"type":"sleep","bed":"HH:MM"|null,"wake":"HH:MM"|null,"minutes":int|null}  (last night's sleep; 24h clock; "thức tới 2h sáng mới ngủ, 8h dậy" = bed 02:00, wake 08:00, minutes 360)
- {"type":"water","ml":int|null}  (plain water only; 1 ly/cốc/glass = 250, 1 chai/bottle = 500 unless stated; null if no amount)
- {"type":"weight","kg":number}  (convert lb to kg; "ký"/"cân" = kg)
- {"type":"workout","kind":"run|walk|cycle|swim|yoga|gym|other","minutes":int|null}  (step counts are NOT workouts — ignore them)
- {"type":"meal","slot":"breakfast|lunch|dinner|snack"|null,"foods":[{"name":string,"servings":number,"unit":string|null,"grams":number|null}]}
- {"type":"meals_like_yesterday"}  ("ăn như hôm qua", "same meals as yesterday")
- {"type":"meals_as_planned"}  ("ăn theo kế hoạch / thực đơn", "ate my meal plan")
- {"type":"workout_as_planned"}  ("tập như kế hoạch", "did today's workout")
Rules:
- Only things that ALREADY happened TODAY (last night's sleep counts). Plans, wishes, questions, negations ("chưa ăn gì", "didn't drink") and other days produce NO item; put other-day phrases in "otherDay".
- Food names: just the dish, in the user's language, lowercase, no verbs or fillers ("làm tô bún bò" → name "bún bò", unit "tô"), no people ("ăn lẩu với bạn" → only "lẩu"). Drinks with calories (coffee, milk tea, juice, beer) are foods, not water.
- Never invent numbers. Never estimate calories. Unknown amount → null / servings 1.
- slot: from words like sáng/trưa/tối/bữa phụ, breakfast/lunch/dinner/snack, desayuno/almuerzo/cena; otherwise null.
- One meal item per slot; several foods go in the same item.
- CONTEXT (if given) is the person's own data. Use it to read their words: typos and missing accents ("pho bo", "com ga") resolve to a name in recentFoods ONLY when it is the very same dish with the same words (just accents/typos fixed) — write it exactly as in recentFoods. Never shorten or generalize a dish to match ("cơm xá xíu" is NOT "cơm"; "phở gà" is NOT "phở bò"): if no recentFoods name is the same dish, keep their dish name with accents restored; "ngủ như mọi khi / as usual" = usualSleep. Never copy a context item they did not mention.
- "vừa ăn" / "just ate" without a meal word: slot from the local time (5–10 breakfast, 11–14 lunch, 17–22 dinner, otherwise snack).
- Put any part you could not turn into an item in "unclear" (short quote). Negations, plans, questions and step counts are understood, not unclear — leave them out of every list. Do not explain.`;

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

    const parsedBody = await readJsonBody(req, MAX_BODY_BYTES);
    if (parsedBody instanceof Response && parsedBody.status === 413) return parsedBody;
    const body = parsedBody instanceof Response ? {} : parsedBody;
    const text = typeof body?.text === "string" ? body.text.trim().slice(0, MAX_CHARS) : "";
    if (!text) return json({ items: [], otherDay: [], unclear: [] });
    const hour = Number.isInteger(body?.hour) && body.hour >= 0 && body.hour < 24 ? body.hour : 12;
    const context = readContext(body?.context);

    const gate = await aiGate(supabase, "ai-log-parse", userId, req, body);
    reservation = gate;
    if (gate.status === "paused") return featurePausedResponse();
    if (gate.status === "denied") return quotaExceeded();
    // Identical retry: replay the kept result, or 409 (in progress / unrecoverable).
    if (gate.status === "duplicate" || gate.status === "conflict") return await duplicateResponse(gate);

    providerDispatched = true;
    const outcome = await callAI({
      messages: [
        { role: "system", content: PROMPT },
        {
          role: "user",
          content: `Local time now: ${hour}:00.\n` +
            (context ? `CONTEXT: ${JSON.stringify(capPromptValue(context, { maxStringChars: 60, maxArrayItems: 20 }))}\n` : "") +
            `What they said: ${JSON.stringify(text)}`,
        },
      ],
      max_tokens: 600,
    }, { maxBytes: MAX_PROMPT_BYTES, attemptRecorder: providerAttemptRecorder(gate) });
    markProviderOutcome(reservation, outcome);
    if (outcome.kind === "too_large" || outcome.kind === "no_provider" ||
        (outcome.kind === "evidence_unavailable" && !outcome.uncertainAttempt)) providerDispatched = false;
    const res = outcome.kind === "response" ? outcome.response : null;
    if (!res) { await releaseProviderFailure(reservation, outcome); return opaque(new Error("no ai provider configured"), "ai_unavailable"); }
    if (!res.ok) {
      await releaseProviderFailure(reservation, outcome);
      console.error("log-parse gateway error", res.status, await readResponseTextCapped(res));
      return json({ error: "ai_unavailable" }, 502);
    }
    const data = await aiPayload(supabase, "ai-log-parse", res, gate);
    if (!data) return opaque(new Error("provider returned a non-JSON body"), "ai_incomplete", 502);
    const content = (data as { choices?: { message?: { content?: unknown } }[] })?.choices?.[0]?.message?.content;
    return await keepResult(gate, json(cleanParse(typeof content === "string" ? content : "")));
  } catch (e) {
    await releaseHandlerFailure(reservation, providerDispatched);
    console.error("ai-log-parse error:", e);
    return opaque(e, "ai_failed");
  }
});

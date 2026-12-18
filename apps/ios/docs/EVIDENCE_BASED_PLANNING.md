# Evidence-Based Planning: one honest plan, one clear reason, one Koa

**Authoritative product and architecture direction for Today, DailyPlan and Koa.**
Approved by the product owner (Kiệt) on 04/12/2026 ("Execution directive: Evidence-Based Planning", chat) after
two review rounds. It replaces the Koa proactive-card proposal (`KOA_PROACTIVE_PLAN.md`, never implemented) and
narrows the Koa Lab part of the 30/11 "Personal Evidence Engine" addendum in `PRODUCT_DECISION_V1.md`.
This file is the single source of truth for the topics below. Other documents link here instead of repeating it.

> Tiếng Việt: hướng sản phẩm và kiến trúc chính thức cho Hôm nay, Daily Plan và Koa (Kiệt duyệt 04/12/2026).
> Các tài liệu khác trỏ về đây, không chép lại.

---

## 1. Philosophy

ASCND is not a chatbot, a notification system, or a set of competing recommendation engines. It produces **one
coherent training plan from reliable data**, explains important decisions with **real evidence**, and uses **Koa as
the visual identity of that plan**.

```
Real data → shared interpretation → adaptive plan → evidence explanation → Koa presentation
(E1–E3)      (TrainingCaution)       (DailyPlan)     ("Vì sao?")             (KoaMood / strip)
```

Principles (approved, binding):

1. **Data integrity before intelligence.** Missing stays unknown; stale is never shown as current; an empty food log
   is not "ate nothing"; contradictory signals never produce a confident recommendation.
2. **One coherent training plan.** `DailyPlan` owns the primary training decision. Health signals are interpreted
   once (`TrainingCaution`) and shared by every consumer.
3. **Explain important decisions** with value, source, age and rule. Never fabricate an explanation.
4. **Koa represents the plan.** Koa never issues a second recommendation; its state is derived from the DailyPlan
   result and verified activity.
5. **Less Today, more value.** Three primary areas: Koa strip, plan hero, Your Day. Weight entry (#1070) stays.
6. **Personalization must earn trust.** No behavioural learning before data is reliable; observations are never
   presented as causes.
7. **No unnecessary AI.** No KoaBrief, no extra recommendation engine, no ML, no AI-generated copy, no new AI SDK,
   no new backend service in this scope.

## 2. Architecture boundaries

| Layer | Type (ASCNDCore unless noted) | Owns | Must not |
|---|---|---|---|
| Data | `DailyLog.readinessInput`, `HealthData`, `HealthSync`, `NutritionToday` | Correct values, true timestamps, unknown ≠ 0 | Interpret or recommend |
| Interpretation | `TrainingCaution` (new, pure) | `none / lighter(signals) / rest(reasons) / unknown` from illness, recovery signals, soreness | Produce copy, rank actions, change the plan |
| Planning | `DailyPlan.decide` | The one primary action, reason, ≤ 2 alternatives | Re-read raw health data; know about Koa |
| Consumers | `Reflow`, `ReminderPlan`, `KoaWeekCoach`, widget | Read the same caution / plan | Re-derive illness, "returning" or `daysOff` on their own |
| Explanation | `DailyPlan.Reason` → "Vì sao?" sheet (app) | Show the evidence the rule used | Explain anything the rule did not use |
| Presentation | `KoaMood` / `KoaState`, Koa strip (app) | One of the Koa states, consistent with the plan | Add a recommendation, CTA or nudge |

`TrainingCaution` is deliberately small: it answers "is it safe and sensible to train as planned today, and what
real evidence says so?". DailyPlan maps it to an action (`rest` → recovery action, `lighter` → lighter alternative
first). Unknown data never becomes `none` silently: consumers can tell "safe" from "we don't know".

**Illness rule (all consumers).** When the user logged illness today, nothing in the app recommends training or a
make-up session: DailyPlan shows recovery, Reflow proposes nothing, ReminderPlan sends no workout reminder,
KoaWeekCoach does not push volume, Koa shows the recovery state.

**Returning after a break.** One definition: `KoaGains.State.missedDays` (rest days excluded) feeding
`DailyPlan.comebackStep`. No second `daysOff` implementation, no separate `ReturnState` type.

## 3. Today information hierarchy

1. **Koa strip** — Koa's state for today (one line, no button of its own beyond opening Koa's room).
2. **DailyPlan hero** — what matters today, the next step (one primary button), "Vì sao?" when the reason is
   data-backed, alternatives as secondary text buttons.
3. **Your Day** — sleep, food, water, training status, weight entry (#1070), fast logging.

Onboarding / connection setup may appear for new users (first 7 days) and only while needed. Everything else that
competed with the plan (Ask-Koa card, Insight card, separate pause / swap / trial cards, "Thêm" block) is folded into
the hero, moved to its natural destination, or hidden. No new proactive card. Screenshots before removing anything.

## 4. Koa states (presentation only)

Neutral (not enough data) · ready to train · recovery / rest (rest day, pause, illness, low recovery) · welcome back
(no guilt) · workout done · verified record · night. Default is a static pose; animation only on a meaningful
transition. VoiceOver reads the state ("Koa đang nghỉ cùng bạn"), not just "open room".

## 5. Evidence ("Vì sao?")

Shown only for reasons that came from data: low recovery (sleep minutes vs target, HRV % below the user's 28-day
baseline, resting HR above baseline, each with source and day), illness / soreness the user logged, returning after N
days, missed yesterday, make-up session. Each line says what was measured, where it came from, when, and why it
mattered. Verified / historical / missing / derived are labelled. No sheet when the rule used no data (e.g. a
planned session on a normal day).

## 6. Privacy and legacy AI

- Generic Koa Coach chat is retired from the UI. Before hiding it, Settings gets a **"Dữ liệu AI"** page that lists
  what `coach_memory` holds, lets the user delete items (existing per-row delete), and points to data export.
  Server data is kept; no server deletion or edge-function removal without a separate decision.
- TellKoa (voice / photo "tell Koa your day") is retired. Shared utilities (`CoachQuickReply.fold`, `.Lang`,
  `SpokenLogDisplay`, time formatting) move to neutral places first. `ai-log-parse` stays deployed.
- Microphone / speech permission strings are removed only when nothing else uses them.

## 7. Koa Lab and personalization

The 30/11 Koa Lab (`KoaTrial`, `KoaLab`) is **not** on the critical path. Its invitation stays hidden until the
statistics are correct (denominator, missing days, intention-to-treat). Historical trial state is kept on device.
Future path: Observed → Pattern → Tested, each with explicit evidence thresholds; passive correlations are never
shown as causes. `TrainingPattern` ("you completed 8 of 8 observed Saturday sessions") may be prototyped after the
data fixes; it is not an MVP blocker. Workout duration / skip-history migrations need separate approval.

## 8. Decision register

| # | Decision | Reason | Alternatives considered | Consequences | Depends on | Status |
|---|---|---|---|---|---|---|
| D1 | Evidence-Based Planning replaces the Koa proactive card (KoaBrief, KoaMoment engine, 13 moment types, four-layer learning, carousel, AI copy phase) | A second engine beside DailyPlan would contradict it; the data underneath was not reliable; AI copy adds risk without value | A (keep chat), B (card + chat), C (proactive card), D (do nothing) | `KOA_PROACTIVE_PLAN.md` kept as a superseded record; mock `koa-proactive-card.html` historical | — | Approved 04/12 |
| D2 | Fix data first (E1–E3) before any new UI | Readiness, nutrition and trial numbers were wrong in specific, verified ways | Build UI first and fix later | Health sync writes one row per reading; readiness reads manual rows separately; protein unknown when nothing logged | — | Approved 04/12 |
| D3 | `TrainingCaution` shared by DailyPlan, Reflow, ReminderPlan, KoaWeekCoach | Illness and recovery were interpreted differently (or not at all) by each consumer | Put everything in DailyPlan; separate `ReturnState` | DailyPlan stays the only action chooser | D2 | Approved 04/12 |
| D4 | Today = Koa strip / plan hero / Your Day | Too many competing cards and primary actions | Keep current Today; add a Koa card | Ask-Koa, Insight, TodayMore folded or hidden (screenshots first) | D3 | Approved 04/12 |
| D5 | Koa state derived from DailyPlan | Koa could cheer for training on a sick day | Independent Koa moods | `KoaMood.Input` reads the plan result | D3 | Approved 04/12 |
| D6 | Retire generic chat after a privacy page exists | Chat cannot beat general assistants, costs per message, and can give unsafe advice | Keep chat; hide immediately | Settings › Dữ liệu AI; server data kept | — | Approved 04/12 |
| D7 | Retire TellKoa and its mic UI | Confusing duplicate of one-tap logging; amends the V1 AI rule "turn speech into records" | Keep; move into Log Meal | Shared helpers extracted; `ai-log-parse` untouched | — | Approved 04/12 |
| D8 | Hide Koa Lab trial invitation until its statistics are fixed | A trial that reports wrong adherence or effects breaks trust | Ship as is (30/11 "làm ngay") | Overrides the 30/11 "E1 làm ngay" for the invitation only; code and stored state kept | D2 | Approved 04/12 |
| D9 | Remove calorie-pressure copy (`koa.say.overate`) and guilt nudges (dust) from Today / Koa | Contradicts "Koa does not punish" (V1 §3) and is built on incomplete food logs | Soften the copy | Koa never comments on overeating | — | Approved 04/12 |
| D10 | Keep weight entry on Today (#1070) | Owner decision 03/12 | Remove weigh-in prompts (round-2 review) | Weight row stays in Your Day | — | Approved 03/12 |
| D11 | Mascot economy (Gains, coins, shop) unchanged | Out of scope; V1 §1 still holds | Tie Koa states to coins | Koa states are not rewards | — | Unchanged |
| D12 | Session duration / skip-history migration | Needed for real "short session" personalisation | — | `duration_sec` since 11/12; migration `20261218120000` adds `started_at` + `skipped_exercises`, written on finish. Not applied to production yet; no suggestion logic uses the data yet | — | Approved 18/12 (migration written; production apply needs a separate approval) |
| D13 | Server deletion of `coach_memory` / `ai_conversations` | Users may want it; irreversible | Keep data | Not done | D6 | **Needs approval** |

## 9. Scope status

| Status | Items |
|---|---|
| Approved for implementation | D1–D9 and the milestones in §10 |
| Prerequisite | E1–E3 data fixes before Today / Koa UI changes that show evidence |
| Deferred | `TrainingPattern` UI; Koa Lab re-launch; multi-food offline logging; R7L dashboard |
| Not planned | KoaBrief; ML; AI-generated copy; new AI SDK or backend service; new proactive card or carousel |
| Needs future owner approval | D13, applying the D12 migration, any other migration, deploy, server deletion, merge |

## 10. Milestones and acceptance

| M | Scope | Done when |
|---|---|---|
| M0 | This document; superseded records; V1 / constraints / lab report updated | One consistent source of truth |
| M1 | Data integrity (E1 readiness / Health, E2 nutrition, E3 trial) + shared utilities extracted | Missing stays missing; stale not current; manual soreness / illness survive sync; failed sync not shown as success; protein unknown with no log; tests |
| M2 | `TrainingCaution`; DailyPlan / Reflow / ReminderPlan / KoaWeekCoach use it | Illness blocks training suggestions everywhere; property tests still meaningful |
| M3 | Today restructure | Three areas; one primary action; logging routes intact; before / after screenshots |
| M4 | Koa state from the plan | Koa cannot contradict DailyPlan (test); VoiceOver states |
| M5 | "Vì sao?" | Every line traceable to data and rule; no sheet without evidence |
| M6 | Dữ liệu AI page; chat hidden | User can view / delete memory before chat disappears |
| M7 | TellKoa removed after extracting shared code | Build + tests green; permissions cleaned if unused |
| M8 | Koa Lab suppressed / corrected; final regression | Trial cannot show misleading conclusions |

Each milestone is its own PR into `native/ios-rewrite` (AGENT_SESSION.md), updates `CONSTRAINTS_AND_DEFERRED.md`,
and reports on #527 with NOT RUN items.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.119.0";

import { revokeAppleGrantIfLinked } from "../_shared/apple-signin.ts";
import { corsHeaders, json, postOnly, readRequestBytes, requireUser } from "../_shared/guard.ts";
import { recentStrongSignIn } from "../_shared/reauth.ts";

/**
 * Deleting an account, for real.
 *
 * ── why this is not optional ──
 *
 * App Store Review Guideline 5.1.1(v): *"If your app supports account creation,
 * you must also offer account deletion within the app."* Not advice — a
 * condition of shipping. The button has been in Settings all along, correctly
 * telling people the server has not been set up; this is the server.
 *
 * ── the identity comes from the token, never from the body ──
 *
 * `requireUser` reads the JWT out of the Authorization header. An id in the
 * request body would be an id anybody could send, and the endpoint would delete
 * whichever account was named. This is the one function in the project where
 * getting that wrong is unrecoverable for the person it happens to.
 *
 * ── storage first, because cascade does not reach it ──
 *
 * `auth.admin.deleteUser` removes rows through foreign keys. Objects in a
 * bucket are not rows in a table, so progress photos survive the account they
 * belonged to — still stored, still billed, still pictures of somebody who
 * asked to be forgotten. Ordering matters as well as inclusion: once the auth
 * user is gone there is no id left to enumerate their folder with.
 *
 * ── no hand-written list of tables ──
 *
 * All 34 user-data tables reach `auth.users` by cascade — 31 by their own
 * `user_id`, and three (`ai_messages`, `meal_entry_items`, `meal_plan_items`)
 * through a parent that has one. Measured on a database built from every
 * migration in this repo, by deleting a user seeded across all of them and
 * counting what was left: nothing.
 *
 * A manual delete list is the thing that rots: the next table added and not
 * added to the list leaves data behind, silently, and nothing fails.
 *
 * This depends on `20260803120000_meal_plan_item_food_fk.sql` having been
 * pushed. Before it, `meal_plan_items.food_item_id` took the default NO ACTION,
 * and `DELETE FROM auth.users` failed outright with SQLSTATE 23503 for anybody
 * who had ever put a food in a meal plan.
 *
 * ── 2xx only when everything worked ──
 *
 * The app signs out and clears its cache on 2xx, and says **nothing has been
 * deleted** on anything else. A 200 after a partial failure turns that sentence
 * into a lie, on the one screen where a lie is least recoverable.
 *
 * ── revoking the Apple grant is best-effort and never blocks this ──
 *
 * App Store Review Guideline 5.1.1(v) requires revoking the Sign in with
 * Apple tokens when the account goes. That runs first, while the account
 * still exists — a retry after a lost response reaches the "already gone"
 * path below and would never get another chance at it — and it is
 * deliberately fenced off from the deletion itself: unconfigured secrets,
 * a missing token, or an Apple failure are logged and the deletion
 * continues. See `_shared/apple-signin.ts` for the secrets it needs and
 * where the token comes from.
 *
 * ── and a non-2xx can be a lie in the other direction ──
 *
 * There is a window between the last photo being removed and the auth row
 * being deleted. A failure inside it returned a plain 500, and the app said
 * *nothing has been deleted* — while every progress photo the person had was
 * already gone for good. Somebody who then decides to keep their account has
 * been told their pictures are safe, and they are not.
 *
 * So the failure carries `partial: true` once anything has actually been
 * destroyed, and the app says so in that case. Retrying stays correct and is
 * the right advice: the storage loop finds an empty folder and `deleteUser`
 * runs again.
 */

/**
 * Buckets with one folder per user, emptied before the auth row goes. Progress photos, and the
 * screenshots attached to in-app feedback (`20261213090000_app_feedback.sql`, Kiệt 13/12/2026):
 * a report is deleted with the account by cascade, so its screenshot must not outlive it.
 */
const BUCKETS = ["progress-photos", "feedback"];
/** Largest delete-account body that is parsed at all (SEC-13). The one field
    it may carry, an Apple authorization code, is a few hundred bytes. */
const MAX_BODY_BYTES = 4096;

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  const method = postOnly(req);
  if (method) return method;

  /* Flipped the moment anything is actually destroyed, so a later failure can
     say so rather than claim nothing happened. Declared out here because the
     `catch` at the bottom needs it too — see the note on thrown failures. */
  let destroyedSomething = false;

  try {
    const caller = await requireUser(req);
    if (caller instanceof Response) return caller;
    const { userId } = caller;

    /*
      Đăng nhập lại trước (SEC-06): một phiên mở từ link đặt lại mật khẩu, hay
      một lần đăng nhập đã cũ, không xoá được tài khoản. App bắt người dùng
      đăng nhập lại (mật khẩu / Apple / Google) ngay trước khi gọi, và đọc mã
      `reauth_required` để hỏi lại nếu cửa sổ đã trôi. Chặn TRƯỚC mọi thứ — kể
      cả thu hồi Apple — nên chưa có gì bị đụng tới (`partial: false`).
    */
    if (!recentStrongSignIn(caller.claims, Math.floor(Date.now() / 1000))) {
      return json({ error: "reauth_required", partial: false }, 403);
    }

    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    /*
      Revoke the Sign in with Apple grant, if this account has one — before
      anything is destroyed, and fenced off so it can never fail the
      deletion. The body is read best-effort for exactly one field, the
      token material revocation needs (`apple_authorization_code`); a body
      that is absent or not JSON simply means no token was supplied; a body
      larger than `MAX_BODY_BYTES` is refused 413 before anything is touched. The identity still comes from the
      Authorization header, never from the body — the field names a code to
      revoke, not a user — and the delete-account gate allows no other field
      to be read off it. (Master Audit 28/11, SEC-13: the raw
      `apple_refresh_token` field is gone, the code must belong to this
      account's Apple ID — checked in `_shared/apple-signin.ts` — and the
      body is size-checked before it is parsed.) Whether the account is Apple-linked,
      and every failure of the lookup or the revocation, is decided inside
      `revokeAppleGrantIfLinked`, which never throws and never changes the
      response; the `try` below is the second fence, not the first. That is
      what keeps this quiet for the ordinary (email/Google) deletion: only
      an `apple` identity reaches the revocation call, and only there do
      the missing-secret / missing-token warnings fire.
    */
    let body: Record<string, unknown> = {};
    /* Stream-capped before Apple or any destructive RPC/storage call: a code
       is a few hundred bytes, and a chunked body with no declared length gets
       the same ceiling as a declared one. Oversized is a 413 with nothing
       destroyed; absent/malformed JSON still simply means no token supplied. */
    const rawBody = await readRequestBytes(req, MAX_BODY_BYTES);
    if (rawBody instanceof Response) {
      return json({ error: "payload_too_large", partial: false }, rawBody.status === 413 ? 413 : 400);
    }
    if (rawBody.byteLength > 0) {
      try {
        const parsed: unknown = JSON.parse(new TextDecoder().decode(rawBody));
        if (parsed && typeof parsed === "object") body = parsed as Record<string, unknown>;
      } catch {
        /* Not JSON: no Apple token supplied. */
      }
    }
    try {
      await revokeAppleGrantIfLinked(admin, userId, {
        authorizationCode: typeof body.apple_authorization_code === "string"
          ? body.apple_authorization_code
          : undefined,
      });
    } catch (e) {
      /* Revocation must never fail a deletion. Logged, then forgotten. */
      console.error("apple-signin-revoke: skipped after an error", e);
    }

    /*
      Their folder, emptied first.

      `list` is paged — the default is 100 — and somebody who has logged a photo
      a week for two years has more than that. Looping until a page comes back
      short is what makes this delete *all* of them rather than the first
      hundred, which would look identical from the outside and leave the rest
      behind for ever.
    */
    for (const bucket of BUCKETS) {
      for (;;) {
        const { data: files, error: listErr } = await admin.storage
          .from(bucket)
          .list(userId, { limit: 100 });
        if (listErr) {
          console.error("storage list failed", listErr.message);
          return json({ error: "Could not read stored files", partial: destroyedSomething }, 500);
        }
        if (!files || files.length === 0) break;

        const { error: rmErr } = await admin.storage
          .from(bucket)
          .remove(files.map((f) => `${userId}/${f.name}`));
        if (rmErr) {
          console.error("storage remove failed", rmErr.message);
          /* A failed batch is not a clean one: `remove` deletes what it can and
             reports the first problem, so some of these may already be gone. */
          return json({ error: "Could not delete stored files", partial: true }, 500);
        }
        destroyedSomething = true;
        if (files.length < 100) break;
      }
    }

    /*
      Re-signup guard (20270102120000). Keeps a one-way hash of each sign-in
      identity for 30 days, so the same Apple ID or email signing up again gets
      no second welcome bonus and no fresh day of free AI calls. Like the Apple
      revoke, it must never fail a deletion: an error is logged and the
      deletion goes on.
    */
    try {
      /* Not `const { error } = await …`: that shape is for steps whose failure
         must fail the request (native/tools/deployable.mjs); this one must not. */
      const tomb = await admin.rpc("record_deleted_identity", { p_user: userId });
      if (tomb.error) console.error("record_deleted_identity failed", tomb.error.message);
    } catch (e) {
      console.error("record_deleted_identity: skipped after an error", e);
    }

    /* Everything else goes with the auth row, through the cascades. */
    const { error: delErr } = await admin.auth.admin.deleteUser(userId);
    if (delErr) {
      /*
        ── an account that is already gone is the state that was asked for ──

        The reply to this request is the one most likely to be lost: it is the
        last thing the app does before signing out, often on a phone whose
        owner is walking away from it. When it is lost the person taps again,
        and the second call arrives with an access token that is still
        perfectly valid — `getClaims` verifies a signature and an expiry, not
        whether the subject still exists — so it runs the whole way down to
        here and GoTrue answers 404.

        That used to become `{"error": …, "partial": false}` and a 500, which
        the app renders as **"nothing has been deleted"**. Measured by driving
        the real handler twice:

            1st call → 200 {"ok":true}          account and photos gone
            2nd call → 500 partial:false        app says nothing was deleted

        Both halves of that sentence are false, on the one screen where being
        told the wrong thing is least recoverable. Deleting something that is
        already deleted has reached the intended end state, so it is reported
        as reaching it. Retrying converges instead of accusing.

        Keyed on the status rather than the sentence: `AuthApiError` carries
        `status` and `code`, and a message is a thing that gets reworded.
      */
      const gone =
        (delErr as { status?: number }).status === 404 ||
        (delErr as { code?: string }).code === "user_not_found";
      if (gone) {
        console.log("account already deleted", userId);
        return json({ ok: true });
      }
      console.error("deleteUser failed", delErr.message);
      return json({ error: "Could not delete the account", partial: destroyedSomething }, 500);
    }

    console.log("account deleted", userId);
    return json({ ok: true });
  } catch (e) {
    /*
      ── the flag was on the returned errors and not on the thrown ones ──

      Every failure the two APIs *return* carries `partial`. A failure they
      **throw** — a dropped connection mid-call, which is the ordinary way
      these fail — landed here, and here reported no flag at all. So the app
      showed "nothing has been deleted" after the storage loop had already
      destroyed every progress photo. Measured by making `deleteUser` throw
      after the photos were removed: `{"error":"network dropped"}`, photos
      gone, account standing, and the person told their pictures are safe.

      That is the exact sentence the `partial` flag was added to prevent,
      reached through the one exit that did not set it. The message is fixed
      here too: the other paths do not hand the caller an internal string.
    */
    console.error("delete-account error:", e);
    return json({ error: "Could not delete the account", partial: destroyedSomething }, 500);
  }
});

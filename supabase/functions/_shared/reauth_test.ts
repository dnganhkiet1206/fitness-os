import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { REAUTH_WINDOW_SECONDS, recentStrongSignIn } from "./reauth.ts";

const now = 1_800_000_000;
const amr = (method: string, ago: number) => ({ amr: [{ method, timestamp: now - ago }] });

Deno.test("SEC-06: vừa đăng nhập bằng mật khẩu → được xoá", () => {
  assertEquals(recentStrongSignIn(amr("password", 30), now), true);
});

Deno.test("SEC-06: Apple/Google (oauth) vừa đăng nhập → được xoá", () => {
  assertEquals(recentStrongSignIn(amr("oauth", 5), now), true);
});

Deno.test("SEC-06: phiên mở từ link email hay chỉ làm mới → không được", () => {
  for (const m of ["recovery", "magiclink", "otp", "invite", "email/signup", "email_change", "token_refresh"]) {
    assertEquals(recentStrongSignIn(amr(m, 5), now), false, m);
  }
});

Deno.test("SEC-06: đăng nhập mật khẩu quá cửa sổ → không được", () => {
  assertEquals(recentStrongSignIn(amr("password", REAUTH_WINDOW_SECONDS + 1), now), false);
  assertEquals(recentStrongSignIn(amr("password", REAUTH_WINDOW_SECONDS), now), true);
});

Deno.test("SEC-06: link mới + mật khẩu cũ bị chặn; mật khẩu mới + link cũ được", () => {
  const linkAfterOld = {
    amr: [{ method: "recovery", timestamp: now - 10 }, { method: "password", timestamp: now - 86_400 }],
  };
  assertEquals(recentStrongSignIn(linkAfterOld, now), false);
  const freshPassword = {
    amr: [{ method: "password", timestamp: now - 10 }, { method: "recovery", timestamp: now - 86_400 }],
  };
  assertEquals(recentStrongSignIn(freshPassword, now), true);
});

Deno.test("SEC-06: amr thiếu / sai dạng / giờ tương lai xa → không được", () => {
  assertEquals(recentStrongSignIn({}, now), false);
  assertEquals(recentStrongSignIn({ amr: "password" }, now), false);
  assertEquals(recentStrongSignIn({ amr: [null, 3, { method: "password" }] }, now), false);
  assertEquals(recentStrongSignIn({ amr: [{ method: "password", timestamp: "1" }] }, now), false);
  assertEquals(recentStrongSignIn(amr("password", -3600), now), false);
  assertEquals(recentStrongSignIn(amr("password", -30), now), true);
});

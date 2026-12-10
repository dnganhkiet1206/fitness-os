import { assertEquals, assertThrows } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { resolveDbConfig } from "./guard.ts";

/**
 * `ASCND_DB_*` override (residual P2): all-or-none, HTTPS, and the keys'
 * JWT project ref must match the URL host — validated before any client is
 * built or key sent. Partial/http/mismatched overrides fail closed; no
 * override at all keeps the platform identity.
 */

const b64url = (value: unknown) =>
  btoa(JSON.stringify(value)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
// Unsigned test JWTs: only the payload claims are read by the resolver.
const key = (ref: string, role: string) =>
  `${b64url({ alg: "HS256", typ: "JWT" })}.${b64url({ ref, role })}.test-signature`;

const REF = "abcdefghijklmnopqrst";
const OTHER = "tsrqponmlkjihgfedcba";
const platform = {
  SUPABASE_URL: `https://${OTHER}.supabase.co`,
  SUPABASE_ANON_KEY: key(OTHER, "anon"),
  SUPABASE_SERVICE_ROLE_KEY: key(OTHER, "service_role"),
};
const override = {
  ASCND_DB_URL: `https://${REF}.supabase.co`,
  ASCND_DB_ANON_KEY: key(REF, "anon"),
  ASCND_DB_SERVICE_KEY: key(REF, "service_role"),
};
const from = (env: Record<string, string>) => (name: string) => env[name];

Deno.test("no override: platform identity is used unchanged", () => {
  assertEquals(resolveDbConfig(from({ ...platform })), {
    url: platform.SUPABASE_URL,
    anonKey: platform.SUPABASE_ANON_KEY,
    serviceKey: platform.SUPABASE_SERVICE_ROLE_KEY,
  });
});

Deno.test("complete matching override wins over platform", () => {
  assertEquals(resolveDbConfig(from({ ...platform, ...override })), {
    url: override.ASCND_DB_URL,
    anonKey: override.ASCND_DB_ANON_KEY,
    serviceKey: override.ASCND_DB_SERVICE_KEY,
  });
});

for (const missing of Object.keys(override)) {
  Deno.test(`partial override (missing ${missing}) fails closed`, () => {
    const env: Record<string, string> = { ...platform, ...override };
    delete env[missing];
    assertThrows(() => resolveDbConfig(from(env)), Error, "partial override");
  });
}

Deno.test("empty override value counts as partial, not as unset", () => {
  assertThrows(
    () => resolveDbConfig(from({ ...platform, ...override, ASCND_DB_ANON_KEY: "  " })),
    Error,
    "partial override",
  );
});

Deno.test("http override URL fails closed (keys never travel plaintext)", () => {
  assertThrows(
    () => resolveDbConfig(from({ ...platform, ...override, ASCND_DB_URL: `http://${REF}.supabase.co` })),
    Error,
    "https://",
  );
});

Deno.test("non-Supabase or credential-bearing override URL fails closed", () => {
  for (const url of [`https://${REF}.example.com`, `https://user:pass@${REF}.supabase.co`, "not a url"]) {
    assertThrows(
      () => resolveDbConfig(from({ ...platform, ...override, ASCND_DB_URL: url })),
      Error,
      "ASCND_DB_URL",
    );
  }
});

Deno.test("anon key from another project fails closed", () => {
  assertThrows(
    () => resolveDbConfig(from({ ...platform, ...override, ASCND_DB_ANON_KEY: key(OTHER, "anon") })),
    Error,
    "ASCND_DB_ANON_KEY does not belong",
  );
});

Deno.test("service key from another project fails closed", () => {
  assertThrows(
    () => resolveDbConfig(from({ ...platform, ...override, ASCND_DB_SERVICE_KEY: key(OTHER, "service_role") })),
    Error,
    "ASCND_DB_SERVICE_KEY does not belong",
  );
});

Deno.test("swapped anon/service keys fail closed", () => {
  assertThrows(
    () =>
      resolveDbConfig(from({
        ...platform,
        ...override,
        ASCND_DB_ANON_KEY: override.ASCND_DB_SERVICE_KEY,
        ASCND_DB_SERVICE_KEY: override.ASCND_DB_ANON_KEY,
      })),
    Error,
    "does not belong",
  );
});

Deno.test("opaque (non-JWT) override keys fail closed: ref cannot be proven", () => {
  assertThrows(
    () => resolveDbConfig(from({ ...platform, ...override, ASCND_DB_SERVICE_KEY: "sb_secret_test" })),
    Error,
    "ASCND_DB_SERVICE_KEY does not belong",
  );
});

Deno.test("failure messages name variables, never values", () => {
  try {
    resolveDbConfig(from({ ...platform, ...override, ASCND_DB_URL: `http://${REF}.supabase.co` }));
    throw new Error("expected resolveDbConfig to throw");
  } catch (e) {
    const message = e instanceof Error ? e.message : String(e);
    assertEquals(message.includes(override.ASCND_DB_SERVICE_KEY), false);
    assertEquals(message.includes(override.ASCND_DB_ANON_KEY), false);
  }
});

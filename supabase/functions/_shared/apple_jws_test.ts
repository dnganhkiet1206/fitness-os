/**
 * B4-02 cryptographic verification tests.
 *
 * Fixtures are LOCALLY GENERATED test certificates (root -> intermediate
 * with Apple WWDR OID -> leaf with Apple signing OID), not Apple-signed
 * data: they prove the official library's chain/signature/identity checks
 * run in Deno and reject forged input. Real Apple fixtures require a
 * sandbox notification, which is NOT RUN here. The embedded leaf keys are
 * throwaway test keys for a test root that production never trusts —
 * production anchors only on Apple Root CA G3 (see apple_jws.ts).
 */
import { AppleJwsVerificationError, AppleJwsVerifier } from "./apple_jws.ts";

const ROOT_DER =
  "MIIB5DCCAYugAwIBAgIUfL/NZI8/9lzNJc1f19g0OajvuDAwCgYIKoZIzj0EAwIwQDEbMBkGA1UEAwwSQVNDTkQgVGVzdCBSb290IENBMRQwEgYDVQQKDAtBU0NORCBUZXN0czELMAkGA1UEBhMCVVMwHhcNMjYxMjA5MDcwNjA4WhcNMzYxMjA2MDcwNjA4WjBAMRswGQYDVQQDDBJBU0NORCBUZXN0IFJvb3QgQ0ExFDASBgNVBAoMC0FTQ05EIFRlc3RzMQswCQYDVQQGEwJVUzBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABOlFHfINGNqEoqmeppm/P+l0dOUvsxCxbYdnP3B0Kz6z34dfvJLYGU2K0csIhbGHjKq7lE2f1vZI4+m2MmQ59ymjYzBhMB0GA1UdDgQWBBT7/z1CG4D3/YOvk5ZzjP9XS9LvvjAfBgNVHSMEGDAWgBT7/z1CG4D3/YOvk5ZzjP9XS9LvvjAPBgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwIBBjAKBggqhkjOPQQDAgNHADBEAiAhXg5VVQOyPgJfIG705ZI3i62DNcdn0ZiU4QEb7odP8AIgTJGhK6fCYOM/LOU1qyCCpz8QMKIDZcOCVV3wnUATSxQ=";
const INTER_DER =
  "MIIB/zCCAaWgAwIBAgIUNnB7sMC0kmI9OLCScAErece2aXQwCgYIKoZIzj0EAwIwQDEbMBkGA1UEAwwSQVNDTkQgVGVzdCBSb290IENBMRQwEgYDVQQKDAtBU0NORCBUZXN0czELMAkGA1UEBhMCVVMwHhcNMjYxMjA5MDcwNjA4WhcNMzExMjA4MDcwNjA4WjBFMSAwHgYDVQQDDBdBU0NORCBUZXN0IEludGVybWVkaWF0ZTEUMBIGA1UECgwLQVNDTkQgVGVzdHMxCzAJBgNVBAYTAlVTMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEPTGWjt4SFQY0VUpGwjIoj3q9uzHXnKnILhETozRrs0iTE/Wg/8OslgsO348xxfaak0yY2IlNqtqFEiOH+i9x+6N4MHYwEgYDVR0TAQH/BAgwBgEB/wIBADAOBgNVHQ8BAf8EBAMCAQYwEAYKKoZIhvdjZAYCAQQCBQAwHQYDVR0OBBYEFCVZ6n0hNIgrkz00tEaK9qdk8HsEMB8GA1UdIwQYMBaAFPv/PUIbgPf9g6+TlnOM/1dL0u++MAoGCCqGSM49BAMCA0gAMEUCIQDgU7uunfcT25JsH05Ft6SduD85dUSgj77/eBHhx8fWhgIgA1mQkqKU7x/ISuJnwfsfaWHkfnZ+QR4Lzkp/m/QsNCE=";
const LEAF_DER =
  "MIIB9zCCAZygAwIBAgIUbCARhO22XQyXDsmUCMTNDcdgpcMwCgYIKoZIzj0EAwIwRTEgMB4GA1UEAwwXQVNDTkQgVGVzdCBJbnRlcm1lZGlhdGUxFDASBgNVBAoMC0FTQ05EIFRlc3RzMQswCQYDVQQGEwJVUzAeFw0yNjEyMDkwNzA2MDhaFw0yODEyMDgwNzA2MDhaMD0xGDAWBgNVBAMMD0FTQ05EIFRlc3QgTGVhZjEUMBIGA1UECgwLQVNDTkQgVGVzdHMxCzAJBgNVBAYTAlVTMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE0alovmuoA0/Z3i0rZkwM4ZHAdZqUsUJzt0zq3YbCSS2qR0nsMRTuAoujr7gLXBcxp0C08fUAlYvodddPiG881KNyMHAwDAYDVR0TAQH/BAIwADAOBgNVHQ8BAf8EBAMCB4AwEAYKKoZIhvdjZAYLAQQCBQAwHQYDVR0OBBYEFMRWElf2eSp26jKlFs4hqA5jA7u6MB8GA1UdIwQYMBaAFCVZ6n0hNIgrkz00tEaK9qdk8HsEMAoGCCqGSM49BAMCA0kAMEYCIQCZy2omhKV/ovXX9yEzJ1tVaqjK/2o6LnXEDJPwd2gttAIhAOq6vKmoAqZwwhwxhtY2IMNSRFN26tevep7KfLPIJkGh";
const LEAF_EXP_DER =
  "MIIByTCCAW+gAwIBAgICEAAwCgYIKoZIzj0EAwIwRTEgMB4GA1UEAwwXQVNDTkQgVGVzdCBJbnRlcm1lZGlhdGUxFDASBgNVBAoMC0FTQ05EIFRlc3RzMQswCQYDVQQGEwJVUzAeFw0yMDAxMDEwMDAwMDBaFw0yMTAxMDEwMDAwMDBaMCIxIDAeBgNVBAMMF0FTQ05EIFRlc3QgRXhwaXJlZCBMZWFmMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEzXEnhSszVAniryW8XAEyy8nZmhzd213kLs0lwWk0BCSbqM/i92eD5WlPDT9Ex3NKodInNoVt4+X5Gqz6ldcafKNyMHAwDAYDVR0TAQH/BAIwADAOBgNVHQ8BAf8EBAMCB4AwEAYKKoZIhvdjZAYLAQQCBQAwHQYDVR0OBBYEFKOH7G436vameTOD6nkplpUglp3OMB8GA1UdIwQYMBaAFCVZ6n0hNIgrkz00tEaK9qdk8HsEMAoGCCqGSM49BAMCA0gAMEUCIFGVfPGZuysUIotvr67hWwH7nKZe67iqnhDxl/prJFPUAiEA/bFZdwgHAcEytBv0G09JgCisVXVdBxvR6sjOqepu1oo=";
const EVIL_ROOT_DER =
  "MIIBfTCCASOgAwIBAgIUFVt/PGMLKMDXrrB8g8KzAnG9CmQwCgYIKoZIzj0EAwIwFDESMBAGA1UEAwwJRXZpbCBSb290MB4XDTI2MTIwOTA3MDYwOFoXDTM2MTIwNjA3MDYwOFowFDESMBAGA1UEAwwJRXZpbCBSb290MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEb37IRhnMXKy+PW2QGzLSDsSH1+/CRJhaeJ2EUaMsoRdtz5CwlNkh/g8PG+Q3WhJ+4wHT6C+2DF3WBuopOvMb5qNTMFEwHQYDVR0OBBYEFHvgFhfV7mf3v0Sda92dpYxpD6n6MB8GA1UdIwQYMBaAFHvgFhfV7mf3v0Sda92dpYxpD6n6MA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwIDSAAwRQIgXj5KBIiTTzyCh+VHEwnK8eLvsOlcuKPYLHt8afVb0vUCIQCB0JcC/rPFZHTwCiVFzrVhV64ZcMsHvROFP3Q2P1yl5Q==";
const LEAF_KEY =
  "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgwg7xT7NHl2Dd1ro5qyhRqzwpAEuiyVhdTw6KrFxiD7qhRANCAATRqWi+a6gDT9neLStmTAzhkcB1mpSxQnO3TOrdhsJJLapHSewxFO4Ci6OvuAtcFzGnQLTx9QCVi+h110+IbzzU";
const LEAF_EXP_KEY =
  "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQg4nJKxnMJkSzsaT9bA+jRtUxdE07o8Wlas1h3lGroTOyhRANCAATNcSeFKzNUCeKvJbxcATLLydmaHN3bXeQuzSXBaTQEJJuoz+L3Z4PlaU8NP0THc0qh0ic2hW3j5fkarPqV1xp8";

function der(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
const enc = new TextEncoder();
async function sign(
  payload: object,
  opts: { chain?: string[]; key?: string; alg?: string } = {},
): Promise<string> {
  const header = {
    alg: opts.alg ?? "ES256",
    typ: "JWT",
    ...(opts.chain === undefined
      ? { x5c: [LEAF_DER, INTER_DER, ROOT_DER] }
      : opts.chain.length
      ? { x5c: opts.chain }
      : {}),
  };
  const input = b64url(enc.encode(JSON.stringify(header))) + "." +
    b64url(enc.encode(JSON.stringify(payload)));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der(opts.key ?? LEAF_KEY) as BufferSource,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(
    await crypto.subtle.sign(
      { name: "ECDSA", hash: "SHA-256" },
      key,
      enc.encode(input),
    ),
  );
  return input + "." + b64url(sig);
}
const verifier = () =>
  new AppleJwsVerifier(
    "sandbox",
    "com.example",
    undefined,
    [der(ROOT_DER)],
    false,
  );
const notification = (over: object = {}) => ({
  notificationType: "DID_RENEW",
  notificationUUID: "9ad56bd2-0bc6-42e0-af24-fd996d87a1e6",
  signedDate: Date.now(),
  data: { bundleId: "com.example", environment: "Sandbox", appAppleId: 1234 },
  ...over,
});
async function rejects(p: Promise<unknown>, label: string) {
  try {
    await p;
  } catch (e) {
    if (e instanceof AppleJwsVerificationError) return;
    throw new Error(label + ": wrong error " + e);
  }
  throw new Error(label + ": accepted forged/invalid JWS");
}

Deno.test("valid locally-signed notification verifies", async () => {
  const n = await verifier().verifyNotification(await sign(notification()));
  if (n.notificationUUID !== "9ad56bd2-0bc6-42e0-af24-fd996d87a1e6") {
    throw new Error("uuid");
  }
});
Deno.test("tampered payload and signature are rejected", async () => {
  const good = await sign(notification());
  const [h, p, s] = good.split(".");
  await rejects(
    verifier().verifyNotification(h + "." + p.slice(0, -2) + "AA." + s),
    "payload",
  );
  await rejects(
    verifier().verifyNotification(h + "." + p + "." + s.slice(0, -2) + "AA"),
    "sig",
  );
});
Deno.test("missing x5c, untrusted root, expired leaf, malformed JWS rejected", async () => {
  await rejects(
    verifier().verifyNotification(await sign(notification(), { chain: [] })),
    "no x5c",
  );
  // The library verifies the intermediate directly against trusted roots
  // (the third x5c entry is not trusted), so an untrusted-anchor verifier
  // must reject this chain.
  await rejects(
    new AppleJwsVerifier("sandbox", "com.example", undefined, [
      der(EVIL_ROOT_DER),
    ], false)
      .verifyNotification(await sign(notification())),
    "untrusted root",
  );
  await rejects(
    verifier().verifyNotification(
      await sign(notification(), {
        chain: [LEAF_EXP_DER, INTER_DER, ROOT_DER],
        key: LEAF_EXP_KEY,
      }),
    ),
    "expired leaf",
  );
  await rejects(verifier().verifyNotification("not-a-jws"), "malformed");
  await rejects(
    verifier().verifyNotification(await sign(notification(), { alg: "none" })),
    "alg none",
  );
});
Deno.test("wrong bundle and environment are rejected", async () => {
  await rejects(
    verifier().verifyNotification(
      await sign(notification({
        data: { bundleId: "com.evil", environment: "Sandbox" },
      })),
    ),
    "bundle",
  );
  await rejects(
    verifier().verifyNotification(
      await sign(notification({
        data: { bundleId: "com.example", environment: "Production" },
      })),
    ),
    "environment",
  );
});
Deno.test("nested transaction and renewal verify independently", async () => {
  const tx = await sign({
    transactionId: "2000000000000001",
    originalTransactionId: "2000000000000001",
    bundleId: "com.example",
    productId: "com.example.max",
    environment: "Sandbox",
    signedDate: Date.now(),
  });
  const got = await verifier().verifyTransaction<{ productId: string }>(tx);
  if (got.productId !== "com.example.max") throw new Error("tx");
  const bad = tx.slice(0, -2) + "AA";
  await rejects(verifier().verifyTransaction(bad), "nested tx");
  const renewal = await sign({
    originalTransactionId: "2000000000000001",
    productId: "com.example.max",
    environment: "Sandbox",
    signedDate: Date.now(),
    autoRenewStatus: 1,
  });
  await verifier().verifyRenewalInfo(renewal);
  await rejects(
    verifier().verifyRenewalInfo(renewal.slice(0, -2) + "AA"),
    "nested renewal",
  );
});

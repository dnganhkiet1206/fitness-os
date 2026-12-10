import {
  assertEquals,
  assertRejects,
  assertThrows,
} from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  type AppleTransaction,
  AppleConfigurationError,
  AppleIndeterminateError,
  AppleUnavailableError,
  appleEnvironmentFrom,
  appleFetchJson,
  appleResponseJson,
  appleStateChronology,
  entitlementFromProductConfig,
  entitlementFromSubscriptionState,
  signedTransactionFromAppleBody,
  subscriptionEntryFromAppleBody,
  subscriptionLifecycle,
  tierForProductConfig,
  trimmedAppleConfig,
  validateAppleTransactionChain,
} from "./apple.ts";

const PLUS = "com.example.plus";
const MAX = "com.example.max";
const FUTURE = Date.now() + 86_400_000;

function tx(over: Partial<AppleTransaction> = {}): AppleTransaction {
  return {
    transactionId: "tx-1",
    originalTransactionId: "orig-1",
    productId: MAX,
    bundleId: "com.example.app",
    environment: "production",
    expiresDate: FUTURE,
    type: "Auto-Renewable Subscription",
    ...over,
  };
}

Deno.test("complete distinct product config maps Plus and Max", () => {
  assertEquals(tierForProductConfig(PLUS, PLUS, MAX), "plus");
  assertEquals(tierForProductConfig(MAX, PLUS, MAX), "max");
  assertEquals(entitlementFromProductConfig(tx(), PLUS, MAX), {
    tier: "max",
    expiresAt: new Date(FUTURE).toISOString(),
  });
});

Deno.test("partial, blank, or duplicate product config is unconfigured", () => {
  for (
    const [plus, max] of [
      [undefined, MAX],
      [PLUS, undefined],
      [undefined, undefined],
      ["", MAX],
      [PLUS, "   "],
      [PLUS, PLUS],
    ] as const
  ) {
    assertEquals(tierForProductConfig(MAX, plus, max), "unconfigured");
    assertEquals(entitlementFromProductConfig(tx(), plus, max), "unconfigured");
  }
});

Deno.test("unknown product is explicit, including revoked or expired transactions", () => {
  const unknown = tx({ productId: "com.example.unknown" });
  assertEquals(tierForProductConfig(unknown.productId, PLUS, MAX), "unknown_product");
  assertEquals(entitlementFromProductConfig(unknown, PLUS, MAX), "unknown_product");
  assertEquals(
    entitlementFromProductConfig({ ...unknown, revocationDate: Date.now() }, PLUS, MAX),
    "unknown_product",
  );
  assertEquals(
    entitlementFromProductConfig({ ...unknown, expiresDate: Date.now() - 1 }, PLUS, MAX),
    "unknown_product",
  );
});

Deno.test("known revoked or expired product still resolves to no entitlement", () => {
  assertEquals(
    entitlementFromProductConfig(tx({ revocationDate: Date.now() }), PLUS, MAX),
    null,
  );
  assertEquals(
    entitlementFromProductConfig(tx({ expiresDate: Date.now() - 1 }), PLUS, MAX),
    null,
  );
});


Deno.test("active and cancelled-but-active subscriptions retain access until expiry", () => {
  const active = entitlementFromSubscriptionState(tx(), 1, { autoRenewStatus: 1 }, PLUS, MAX);
  const cancelled = entitlementFromSubscriptionState(tx(), 1, { autoRenewStatus: 0 }, PLUS, MAX);
  const expected: { tier: "plus" | "max"; expiresAt: string | null } = {
    tier: "max",
    expiresAt: new Date(FUTURE).toISOString(),
  };
  assertEquals(active, expected);
  assertEquals(cancelled, expected);
});

Deno.test("billing retry does not extend access beyond the paid-through expiry", () => {
  assertEquals(
    entitlementFromSubscriptionState(tx(), 3, { isInBillingRetryPeriod: true }, PLUS, MAX),
    { tier: "max", expiresAt: new Date(FUTURE).toISOString() },
  );
  assertEquals(
    entitlementFromSubscriptionState(
      tx({ expiresDate: Date.now() - 1 }),
      3,
      { isInBillingRetryPeriod: true },
      PLUS,
      MAX,
    ),
    null,
  );
});

Deno.test("grace period retains access through Apple's gracePeriodExpiresDate", () => {
  const graceExpiry = Date.now() + 2 * 86_400_000;
  assertEquals(
    entitlementFromSubscriptionState(
      tx({ expiresDate: Date.now() - 1 }),
      4,
      { gracePeriodExpiresDate: graceExpiry },
      PLUS,
      MAX,
    ),
    { tier: "max", expiresAt: new Date(graceExpiry).toISOString() },
  );
});

Deno.test("expired grace period does not retain access", () => {
  assertEquals(
    entitlementFromSubscriptionState(
      tx({ expiresDate: Date.now() - 2 * 86_400_000 }),
      4,
      { gracePeriodExpiresDate: Date.now() - 86_400_000 },
      PLUS,
      MAX,
    ),
    null,
  );
});

Deno.test("missing grace metadata or unknown Apple status is indeterminate, not free", () => {
  assertEquals(
    entitlementFromSubscriptionState(tx({ expiresDate: Date.now() - 1 }), 4, undefined, PLUS, MAX),
    "indeterminate",
  );
  assertEquals(
    entitlementFromSubscriptionState(tx(), 99, undefined, PLUS, MAX),
    "indeterminate",
  );
  assertEquals(
    entitlementFromSubscriptionState(tx(), undefined, undefined, PLUS, MAX),
    "indeterminate",
  );
});

Deno.test("expired and revoked Apple states remove access", () => {
  assertEquals(entitlementFromSubscriptionState(tx(), 2, undefined, PLUS, MAX), null);
  assertEquals(entitlementFromSubscriptionState(tx(), 5, undefined, PLUS, MAX), null);
  assertEquals(
    entitlementFromSubscriptionState(tx({ revocationDate: Date.now() }), 1, undefined, PLUS, MAX),
    null,
  );
});

Deno.test("auto-renewable transaction without expiry is indeterminate, not a free downgrade", () => {
  assertEquals(
    entitlementFromProductConfig(tx({ expiresDate: undefined }), PLUS, MAX),
    "indeterminate",
  );
});

Deno.test("transaction without expiry and missing type is not assumed to be lifetime", () => {
  assertEquals(
    entitlementFromProductConfig(tx({ expiresDate: undefined, type: undefined }), PLUS, MAX),
    "indeterminate",
  );
});

Deno.test("non-consumable lifetime purchase can still have no expiry or subscription status", () => {
  assertEquals(
    entitlementFromSubscriptionState(
      tx({ type: "Non-Consumable", expiresDate: undefined }),
      undefined,
      undefined,
      PLUS,
      MAX,
    ),
    { tier: "max", expiresAt: null },
  );
});

Deno.test("Apple environment configuration fails closed unless exactly one world is declared", () => {
  assertEquals(appleEnvironmentFrom("production"), "production");
  assertEquals(appleEnvironmentFrom(" sandbox "), "sandbox");
  assertEquals(appleEnvironmentFrom(undefined), null);
  assertEquals(appleEnvironmentFrom(""), null);
  assertEquals(appleEnvironmentFrom("production,sandbox"), null);
  assertEquals(appleEnvironmentFrom("staging"), null);
});

Deno.test("transaction chain validation requires bundle, environment, and original identity", () => {
  assertEquals(validateAppleTransactionChain(tx(), tx(), "com.example.app", "production"), "valid");
  assertEquals(
    validateAppleTransactionChain(tx({ bundleId: "com.example.other" }), tx(), "com.example.app", "production"),
    "bundle_mismatch",
  );
  assertEquals(
    validateAppleTransactionChain(tx({ environment: "sandbox" }), tx(), "com.example.app", "production"),
    "environment_mismatch",
  );
  assertEquals(
    validateAppleTransactionChain(tx({ originalTransactionId: " " }), tx(), "com.example.app", "production"),
    "invalid_transaction",
  );
  assertEquals(
    validateAppleTransactionChain(tx(), tx({ originalTransactionId: "orig-2" }), "com.example.app", "production"),
    "invalid_transaction",
  );
});

Deno.test("state chronology uses Apple signedDate, latest of tx and renewal info", () => {
  const now = Date.now();
  assertEquals(
    appleStateChronology(tx({ signedDate: now - 1000 }), { signedDate: now }, now),
    new Date(now).toISOString(),
  );
  assertEquals(
    appleStateChronology(tx({ signedDate: now }), undefined, now),
    new Date(now).toISOString(),
  );
});

Deno.test("missing or far-future chronology fails closed", () => {
  const now = Date.now();
  assertEquals(appleStateChronology(tx(), undefined, now), null);
  assertEquals(appleStateChronology(tx({ signedDate: 0 }), undefined, now), null);
  assertEquals(
    appleStateChronology(tx({ signedDate: now + 2 * 86_400_000 }), undefined, now),
    null,
  );
});

Deno.test("subscription lifecycle names every Apple status for the client", () => {
  assertEquals(subscriptionLifecycle(1, tx()), "active");
  assertEquals(subscriptionLifecycle(2, tx()), "expired");
  assertEquals(subscriptionLifecycle(3, tx()), "billing_retry");
  assertEquals(subscriptionLifecycle(4, tx()), "grace_period");
  assertEquals(subscriptionLifecycle(5, tx()), "revoked");
  assertEquals(subscriptionLifecycle(1, tx({ revocationDate: Date.now() })), "revoked");
  assertEquals(subscriptionLifecycle(undefined, tx()), "inactive");
});

Deno.test("only a 404 Apple response is null; malformed 200 is indeterminate", async () => {
  assertEquals(
    await appleResponseJson(new Response("{}", { status: 404 }), "transactions/production"),
    null,
  );
  assertEquals(
    await appleResponseJson(
      new Response(JSON.stringify({ signedTransactionInfo: "jws" }), { status: 200 }),
      "transactions/production",
    ),
    { signedTransactionInfo: "jws" },
  );
  await assertRejects(
    () => appleResponseJson(new Response("not json", { status: 200 }), "transactions/production"),
    AppleIndeterminateError,
  );
  await assertRejects(
    () => appleResponseJson(new Response("", { status: 200 }), "subscriptions/production"),
    AppleIndeterminateError,
  );
  await assertRejects(
    () => appleResponseJson(new Response("{}", { status: 500 }), "transactions/production"),
    AppleUnavailableError,
  );
});

Deno.test("missing signed payload in a 200 body is indeterminate, not not-found", () => {
  assertEquals(
    signedTransactionFromAppleBody({ signedTransactionInfo: "jws" }, "transactions/production"),
    "jws",
  );
  for (const body of [{}, { signedTransactionInfo: "" }, { signedTransactionInfo: 42 }, null, []]) {
    assertThrows(
      () => signedTransactionFromAppleBody(body, "transactions/production"),
      AppleIndeterminateError,
    );
  }
});

Deno.test("subscription 200 with no matching entry is indeterminate, not a fallback", () => {
  const entry = {
    originalTransactionId: "orig-1",
    status: 1,
    signedTransactionInfo: "jws",
  };
  assertEquals(
    subscriptionEntryFromAppleBody(
      { data: [{ lastTransactions: [{ originalTransactionId: "orig-2" }, entry] }] },
      "orig-1",
      "subscriptions/production",
    ),
    entry,
  );
  for (
    const body of [
      {},
      { data: [] },
      { data: [{ lastTransactions: [] }] },
      { data: [{ lastTransactions: [{ originalTransactionId: "orig-2", signedTransactionInfo: "jws" }] }] },
      // Matching entry without its signed transaction.
      { data: [{ lastTransactions: [{ originalTransactionId: "orig-1", status: 1 }] }] },
      { data: [{ lastTransactions: [{ originalTransactionId: "orig-1", signedTransactionInfo: " " }] }] },
      { data: [{ lastTransactions: [{ ...entry, signedRenewalInfo: 42 }] }] },
      { data: "nope" },
      { data: [{}] },
      null,
    ]
  ) {
    assertThrows(
      () => subscriptionEntryFromAppleBody(body, "orig-1", "subscriptions/production"),
      AppleIndeterminateError,
    );
  }
});

Deno.test("non-finite or unreasonable entitlement dates are indeterminate", () => {
  const now = Date.now();
  const badDates = [
    Number.NaN,
    Number.POSITIVE_INFINITY,
    Number.NEGATIVE_INFINITY,
    0,
    -1,
    Date.UTC(2019, 0, 1),
  ];
  for (const bad of badDates) {
    assertEquals(
      entitlementFromProductConfig(tx({ expiresDate: bad }), PLUS, MAX, now),
      "indeterminate",
    );
    assertEquals(
      entitlementFromProductConfig(tx({ revocationDate: bad }), PLUS, MAX, now),
      "indeterminate",
    );
    assertEquals(
      entitlementFromProductConfig(tx({ purchaseDate: bad }), PLUS, MAX, now),
      "indeterminate",
    );
    // A lifetime type does not launder a malformed expiry into forever.
    assertEquals(
      entitlementFromProductConfig(
        tx({ type: "Non-Consumable", expiresDate: bad }),
        PLUS,
        MAX,
        now,
      ),
      "indeterminate",
    );
  }
  // Absurdly far-future expiry is a lifetime grant by another name.
  assertEquals(
    entitlementFromProductConfig(tx({ expiresDate: now + 100 * 366 * 86_400_000 }), PLUS, MAX, now),
    "indeterminate",
  );
  // Revocation/purchase far in the future is not an event that happened.
  assertEquals(
    entitlementFromProductConfig(tx({ revocationDate: now + 30 * 86_400_000 }), PLUS, MAX, now),
    "indeterminate",
  );
  // Reasonable dates still decide normally.
  assertEquals(
    entitlementFromProductConfig(tx({ revocationDate: now }), PLUS, MAX, now),
    null,
  );
  assertEquals(
    entitlementFromProductConfig(tx({ expiresDate: now - 1, purchaseDate: now - 86_400_000 }), PLUS, MAX, now),
    null,
  );
});

Deno.test("malformed subscription-state dates and status are indeterminate", () => {
  const now = Date.now();
  // NaN revocation must not read as revoked/free under an active status.
  assertEquals(
    entitlementFromSubscriptionState(tx({ revocationDate: Number.NaN }), 1, undefined, PLUS, MAX, now),
    "indeterminate",
  );
  assertEquals(
    entitlementFromSubscriptionState(tx({ expiresDate: Number.POSITIVE_INFINITY }), 2, undefined, PLUS, MAX, now),
    "indeterminate",
  );
  assertEquals(
    entitlementFromSubscriptionState(tx(), 1.5, undefined, PLUS, MAX, now),
    "indeterminate",
  );
  // Grace expiry non-finite or absurdly far ahead.
  for (const grace of [Number.NaN, Number.POSITIVE_INFINITY, now + 100 * 366 * 86_400_000]) {
    assertEquals(
      entitlementFromSubscriptionState(
        tx({ expiresDate: now - 1 }),
        4,
        { gracePeriodExpiresDate: grace },
        PLUS,
        MAX,
        now,
      ),
      "indeterminate",
    );
  }
});

Deno.test("present-but-malformed signedDate poisons chronology", () => {
  const now = Date.now();
  assertEquals(appleStateChronology(tx({ signedDate: Number.NaN }), undefined, now), null);
  assertEquals(
    appleStateChronology(tx({ signedDate: now }), { signedDate: Number.POSITIVE_INFINITY }, now),
    null,
  );
  assertEquals(
    appleStateChronology(tx({ signedDate: Date.UTC(2019, 0, 1) }), undefined, now),
    null,
  );
  assertEquals(
    appleStateChronology(tx({ signedDate: now - 1000 }), { signedDate: undefined }, now),
    new Date(now - 1000).toISOString(),
  );
});


Deno.test("Apple config values are trimmed; blank or spaced values are configuration errors", () => {
  assertEquals(trimmedAppleConfig("APPLE_KEY_ID", "  ABC123 \n"), "ABC123");
  for (const bad of [undefined, "", "   ", "AB C", "a\tb"]) {
    assertThrows(
      () => trimmedAppleConfig("APPLE_KEY_ID", bad),
      AppleConfigurationError,
    );
  }
  // Product config: trimmed ends map, embedded whitespace is unconfigured.
  assertEquals(tierForProductConfig(PLUS, ` ${PLUS} `, MAX), "plus");
  assertEquals(tierForProductConfig(PLUS, "com.example. plus", MAX), "unconfigured");
});

Deno.test("Apple redirect and oversized responses are classified, never followed or buffered", async () => {
  await assertRejects(
    () =>
      appleResponseJson(
        new Response(null, {
          status: 302,
          headers: { location: "https://example.invalid/" },
        }),
        "transactions/production",
      ),
    AppleUnavailableError,
  );
  await assertRejects(
    () =>
      appleResponseJson(
        new Response(JSON.stringify({ signedTransactionInfo: "x".repeat(2048) }), {
          status: 200,
        }),
        "transactions/production",
        { maxBytes: 1024 },
      ),
    AppleIndeterminateError,
  );
  await assertRejects(
    () =>
      appleResponseJson(
        new Response("{}", {
          status: 200,
          headers: { "content-length": "99999999" },
        }),
        "transactions/production",
        { maxBytes: 1024 },
      ),
    AppleIndeterminateError,
  );
});

Deno.test("appleFetchJson refuses redirects, sends bearer once, classifies timeout/unreachable", async () => {
  let seenInit: RequestInit | undefined;
  const okFetch = ((_url: string, init?: RequestInit) => {
    seenInit = init;
    return Promise.resolve(
      new Response(JSON.stringify({ signedTransactionInfo: "jws" }), { status: 200 }),
    );
  }) as typeof fetch;
  assertEquals(
    await appleFetchJson("https://api.storekit.itunes.apple.com/x", "jwt", "transactions/production", {
      fetchFn: okFetch,
    }),
    { signedTransactionInfo: "jws" },
  );
  assertEquals(seenInit?.redirect, "manual");
  assertEquals(
    (seenInit?.headers as Record<string, string>).Authorization,
    "Bearer jwt",
  );

  const hangFetch = ((_url: string, init?: RequestInit) =>
    new Promise<Response>((_resolve, reject) => {
      init?.signal?.addEventListener("abort", () =>
        reject(new DOMException("aborted", "AbortError")));
    })) as typeof fetch;
  await assertRejects(
    () =>
      appleFetchJson("https://api.storekit.itunes.apple.com/x", "jwt", "transactions/production", {
        fetchFn: hangFetch,
        timeoutMs: 10,
      }),
    AppleUnavailableError,
  );

  const downFetch = (() =>
    Promise.reject(new TypeError("network down"))) as typeof fetch;
  await assertRejects(
    () =>
      appleFetchJson("https://api.storekit.itunes.apple.com/x", "jwt", "transactions/production", {
        fetchFn: downFetch,
      }),
    AppleUnavailableError,
  );
});

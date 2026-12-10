import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  type AppleTransaction,
  appleEnvironmentFrom,
  appleStateChronology,
  entitlementFromProductConfig,
  entitlementFromSubscriptionState,
  subscriptionLifecycle,
  tierForProductConfig,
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

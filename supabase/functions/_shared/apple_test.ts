import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  type AppleTransaction,
  entitlementFromProductConfig,
  tierForProductConfig,
} from "./apple.ts";

const PLUS = "com.example.plus";
const MAX = "com.example.max";
const FUTURE = Date.now() + 86_400_000;

function tx(over: Partial<AppleTransaction> = {}): AppleTransaction {
  return {
    transactionId: "tx-1",
    originalTransactionId: "orig-1",
    productId: MAX,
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

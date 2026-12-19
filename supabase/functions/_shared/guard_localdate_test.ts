import { assertEquals } from "jsr:@std/assert@1";
import { localDate } from "./guard.ts";

Deno.test("localDate accepts real days and rejects shapes that are not days", () => {
  assertEquals(localDate("2026-12-16"), "2026-12-16");
  assertEquals(localDate("2024-02-29"), "2024-02-29");
  assertEquals(localDate("9999-99-99"), null);
  assertEquals(localDate("2026-13-01"), null);
  assertEquals(localDate("16/12/2026"), null);
  assertEquals(localDate(undefined), null);
  assertEquals(localDate(20261216), null);
});

Deno.test("localDate rejects rollover days Date.parse would silently move", () => {
  // Date.parse("2026-02-30T00:00:00Z") is 2 March, not an error.
  assertEquals(localDate("2026-02-30"), null);
  assertEquals(localDate("2026-02-29"), null);
  assertEquals(localDate("2026-04-31"), null);
});

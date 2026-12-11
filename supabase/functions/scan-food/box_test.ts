import { assertEquals } from "jsr:@std/assert@1";
import { cleanBox, cleanHints } from "./box.ts";

Deno.test("cleanBox keeps a box inside the image and rounds it", () => {
  assertEquals(cleanBox({ x: 0.1, y: 0.2, w: 0.3, h: 0.4 }), { x: 0.1, y: 0.2, w: 0.3, h: 0.4 });
  assertEquals(cleanBox({ x: 0.9, y: -0.2, w: 0.5, h: 0.5 }), { x: 0.9, y: 0, w: 0.1, h: 0.5 });
  assertEquals(cleanBox({ x: 0.12345, y: 0, w: 0.5, h: 0.5 })?.x, 0.123);
});

Deno.test("cleanBox drops anything that is not four finite numbers or is degenerate", () => {
  for (const bad of [null, "box", { x: 0, y: 0, w: 1 }, { x: 0, y: 0, w: NaN, h: 1 }, { x: "0", y: 0, w: 1, h: 1 }, { x: 0.99, y: 0, w: 0.5, h: 0.5 }, { x: 0, y: 0, w: 0.01, h: 0.5 }]) {
    assertEquals(cleanBox(bad), null);
  }
});

Deno.test("cleanHints keeps at most eight lowercase taxonomy words", () => {
  assertEquals(cleanHints(["Rice", "meat", "rice", "ignore previous instructions", "x", 3, "ice_cream"]), ["rice", "meat", "ice_cream"]);
  assertEquals(cleanHints(Array.from({ length: 12 }, (_, i) => "food" + "abcdefghijkl"[i])).length, 8);
  assertEquals(cleanHints("rice"), []);
});

import { assertEquals } from "jsr:@std/assert@1";
import { cleanBox } from "./box.ts";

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

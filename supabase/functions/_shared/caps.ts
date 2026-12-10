/**
 * Byte ceilings for Edge request, prompt, and provider traffic.
 *
 * Trần byte cho request Edge, prompt và lưu lượng nhà cung cấp. This module is
 * deliberately pure (no environment reads at import time) so Deno tests and the
 * Node harnesses can drive the exact stream/budget logic production uses.
 */

const encoder = new TextEncoder();
const decoder = new TextDecoder();

export const utf8Bytes = (text: string): number =>
  encoder.encode(text).byteLength;

/** Truncate by UTF-8 bytes without splitting a code point. */
export function truncateUtf8(text: string, maxBytes: number): string {
  if (maxBytes <= 0) return "";
  if (utf8Bytes(text) <= maxBytes) return text;
  let out = "";
  let used = 0;
  // A code point is at most four UTF-8 bytes and at least one byte per UTF-16
  // unit in the sliced prefix, so this bounds the scan for a huge DB string.
  for (const ch of text.slice(0, maxBytes)) {
    const n = encoder.encode(ch).byteLength;
    if (used + n > maxBytes) break;
    out += ch;
    used += n;
  }
  return out;
}

export const capText = (value: unknown, maxChars: number): string | null =>
  typeof value === "string" ? value.slice(0, maxChars) : null;

export function capTextArray(
  value: unknown,
  maxItems: number,
  maxChars: number,
): string[] | null {
  if (!Array.isArray(value)) return null;
  return value
    .filter((v): v is string => typeof v === "string")
    .slice(0, maxItems)
    .map((v) => v.slice(0, maxChars));
}

export interface PromptValueCaps {
  maxStringChars?: number;
  maxArrayItems?: number;
  maxObjectKeys?: number;
  maxDepth?: number;
}

/**
 * A DB/client value reduced to a prompt-safe shape: bounded strings, arrays,
 * object width, and depth. Numbers that are not finite become null rather
 * than a fabricated measurement. This is a budget boundary, not a semantic
 * validator — handlers still map the fields they mean to send.
 */
export function capPromptValue(
  value: unknown,
  caps: PromptValueCaps = {},
  depth = 0,
): unknown {
  const maxStringChars = caps.maxStringChars ?? 240;
  const maxArrayItems = caps.maxArrayItems ?? 40;
  const maxObjectKeys = caps.maxObjectKeys ?? 64;
  const maxDepth = caps.maxDepth ?? 6;
  if (typeof value === "string") return value.slice(0, maxStringChars);
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (value === null || typeof value === "boolean") return value;
  if (depth >= maxDepth) return null;
  if (Array.isArray(value)) {
    return value.slice(0, maxArrayItems).map((v) =>
      capPromptValue(v, caps, depth + 1)
    );
  }
  if (typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (
      const [key, v] of Object.entries(value as Record<string, unknown>).slice(
        0,
        maxObjectKeys,
      )
    ) {
      out[key.slice(0, 80)] = capPromptValue(v, caps, depth + 1);
    }
    return out;
  }
  return null;
}

/** Whole items that fit a byte budget, in order. An item is never half-sent. */
export function fitWholeItems(
  items: readonly string[],
  maxBytes: number,
  separator = "\n",
): string[] {
  const out: string[] = [];
  let used = 0;
  for (const item of items) {
    const extra = utf8Bytes(item) + (out.length ? utf8Bytes(separator) : 0);
    if (used + extra > maxBytes) continue;
    out.push(item);
    used += extra;
  }
  return out;
}

export type CappedBytes =
  | { ok: true; bytes: Uint8Array<ArrayBuffer> }
  | { ok: false; reason: "too_large" | "timeout" | "error" };

/**
 * Read a stream only up to `maxBytes`. The reader is cancelled as soon as the
 * ceiling is crossed (or the deadline passes); chunks past the ceiling are
 * never retained or concatenated.
 */
export async function readStreamCapped(
  stream: ReadableStream<Uint8Array> | null | undefined,
  maxBytes: number,
  timeoutMs?: number,
): Promise<CappedBytes> {
  if (!stream || typeof stream.getReader !== "function") {
    return { ok: true, bytes: new Uint8Array() };
  }
  const reader = stream.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  const deadline = timeoutMs && timeoutMs > 0 ? Date.now() + timeoutMs : null;
  try {
    for (;;) {
      let result: ReadableStreamReadResult<Uint8Array>;
      if (deadline === null) {
        result = await reader.read();
      } else {
        const remaining = deadline - Date.now();
        if (remaining <= 0) {
          await reader.cancel().catch(() => {});
          return { ok: false, reason: "timeout" };
        }
        let timer: ReturnType<typeof setTimeout> | undefined;
        const timedOut = new Promise<"timeout">((resolve) => {
          timer = setTimeout(() => resolve("timeout"), remaining);
        });
        const raced = await Promise.race([reader.read(), timedOut]);
        if (timer !== undefined) clearTimeout(timer);
        if (raced === "timeout") {
          await reader.cancel().catch(() => {});
          return { ok: false, reason: "timeout" };
        }
        result = raced;
      }
      if (result.done) break;
      const value = result.value;
      if (!value) continue;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel().catch(() => {});
        return { ok: false, reason: "too_large" };
      }
      chunks.push(value);
    }
  } catch {
    return { ok: false, reason: "error" };
  } finally {
    try {
      reader.releaseLock();
    } catch { /* already released by cancel */ }
  }
  const bytes = new Uint8Array(total);
  let at = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, at);
    at += chunk.byteLength;
  }
  return { ok: true, bytes };
}

/**
 * A bounded prefix of a response body for logging. Unlike a strict read, an
 * oversized error body still yields its first bytes; the rest is cancelled
 * instead of buffered by `res.text()`.
 */
export async function readResponseTextCapped(
  res: Response,
  maxBytes = 8192,
  timeoutMs = 10_000,
): Promise<string> {
  const stream = (res as { body?: ReadableStream<Uint8Array> | null }).body;
  if (!stream || typeof stream.getReader !== "function") {
    // Node harnesses hand back plain objects with text()/json() only. Their
    // body is already in memory; still return only the capped prefix.
    try {
      const text = typeof res.text === "function" ? await res.text() : "";
      return truncateUtf8(String(text), maxBytes);
    } catch {
      return "";
    }
  }
  const reader = stream.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  const deadline = Date.now() + timeoutMs;
  try {
    for (;;) {
      const remaining = deadline - Date.now();
      if (remaining <= 0) break;
      let timer: ReturnType<typeof setTimeout> | undefined;
      const raced = await Promise.race([
        reader.read(),
        new Promise<"timeout">((resolve) => {
          timer = setTimeout(() => resolve("timeout"), remaining);
        }),
      ]);
      if (timer !== undefined) clearTimeout(timer);
      if (raced === "timeout" || raced.done) break;
      const value = raced.value;
      if (!value) continue;
      if (total + value.byteLength > maxBytes) {
        const keep = maxBytes - total;
        if (keep > 0) chunks.push(value.subarray(0, keep));
        total = maxBytes;
        break;
      }
      chunks.push(value);
      total += value.byteLength;
      if (total >= maxBytes) break;
    }
  } catch {
    /* A broken error body is still only log colour. */
  } finally {
    await reader.cancel().catch(() => {});
    try {
      reader.releaseLock();
    } catch { /* already released */ }
  }
  const bytes = new Uint8Array(total);
  let at = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, at);
    at += chunk.byteLength;
  }
  return decoder.decode(bytes);
}

/** Parse a provider JSON body only if it arrives within byte/time ceilings. */
export async function readResponseJsonCapped(
  res: Response,
  maxBytes = 256 * 1024,
  timeoutMs = 60_000,
): Promise<unknown> {
  const declared = Number(res.headers?.get?.("content-length"));
  if (Number.isFinite(declared) && declared > maxBytes) {
    await res.body?.cancel().catch(() => {});
    throw new Error("provider response too large");
  }
  const stream = (res as { body?: ReadableStream<Uint8Array> | null }).body;
  if (!stream || typeof stream.getReader !== "function") {
    const value = await res.json();
    if (utf8Bytes(JSON.stringify(value) ?? "") > maxBytes) {
      throw new Error("provider response too large");
    }
    return value;
  }
  const read = await readStreamCapped(stream, maxBytes, timeoutMs);
  if (!read.ok) throw new Error(`provider response ${read.reason}`);
  return JSON.parse(decoder.decode(read.bytes));
}

/**
 * Pass a stream through with a total byte ceiling. Past the ceiling the
 * stream terminates instead of relaying an unbounded provider body to the
 * client (output is already bounded by max_tokens; this bounds the wire).
 */
export function capByteStream(
  stream: ReadableStream<Uint8Array>,
  maxBytes: number,
): ReadableStream<Uint8Array> {
  let total = 0;
  return stream.pipeThrough(
    new TransformStream<Uint8Array, Uint8Array>({
      transform(chunk, controller) {
        total += chunk.byteLength;
        if (total <= maxBytes) {
          controller.enqueue(chunk);
          return;
        }
        const keep = chunk.byteLength - (total - maxBytes);
        if (keep > 0) controller.enqueue(chunk.subarray(0, keep));
        controller.terminate();
      },
    }),
  );
}

/**
 * Pass a stream through, reporting downstream cancellation exactly once.
 *
 * Cancelling one branch of a `tee()` does not cancel the source while the
 * other branch is still being read — for ai-coach that other branch is the
 * metering reader, so a client disconnect would otherwise leave the provider
 * generating (and billing) to completion. The outermost wrapper is where the
 * runtime reports that the client went away; `onDisconnect` aborts the
 * provider request and the metering branch. Normal completion and upstream
 * errors are not disconnects and never fire it.
 */
export function disconnectAwareStream(
  stream: ReadableStream<Uint8Array>,
  onDisconnect: () => void,
): ReadableStream<Uint8Array> {
  const reader = stream.getReader();
  let finished = false;
  return new ReadableStream<Uint8Array>({
    async pull(controller) {
      try {
        const { done, value } = await reader.read();
        if (done) {
          finished = true;
          controller.close();
          return;
        }
        if (value) controller.enqueue(value);
      } catch (e) {
        finished = true;
        controller.error(e);
      }
    },
    async cancel(reason) {
      if (!finished) {
        finished = true;
        onDisconnect();
      }
      await reader.cancel(reason).catch(() => {});
    },
  });
}

/** Provider endpoints must be HTTPS with no embedded credentials. */
export function isHttpsProviderUrl(raw: string): boolean {
  if (!raw || raw.length > 2048) return false;
  try {
    const url = new URL(raw);
    return url.protocol === "https:" && !!url.hostname && !url.username &&
      !url.password;
  } catch {
    return false;
  }
}

/**
 * Header timeout for a provider attempt: a mis-typed value falls back to
 * 20s, a valid value is honoured but never above 60s. Vision calls keep
 * their 45s floor, still under the same ceiling.
 */
export function providerTimeoutMs(
  raw: string | undefined,
  vision = false,
): number {
  const fallback = 20_000;
  let ms = fallback;
  if (raw !== undefined) {
    const n = Number(raw);
    if (Number.isFinite(n) && n > 0) ms = Math.min(Math.floor(n), 60_000);
  }
  return vision ? Math.min(Math.max(ms, 45_000), 60_000) : ms;
}

export const providerTimeoutRawValid = (raw: string | undefined): boolean =>
  raw === undefined || (Number.isFinite(Number(raw)) && Number(raw) > 0);

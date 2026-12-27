const encoder = new TextEncoder();
const tokenPattern = /^[A-Za-z0-9_-]{43}$/;
export const roomPattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;
export const messagePattern = /^[A-Za-z0-9_-]{22}$/;

export class ApiError extends Error {
  constructor(readonly status: number, readonly code: string, readonly retryAfter?: number) {
    super(code);
  }
}

export function json(body: unknown, status = 200, retryAfter?: number): Response {
  const headers = new Headers({
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    "X-Robots-Tag": "noindex, nofollow, noarchive",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
  });
  if (retryAfter !== undefined) headers.set("Retry-After", String(retryAfter));
  return new Response(JSON.stringify(body), { status, headers });
}

export async function readBody(request: Request): Promise<Record<string, unknown>> {
  if (!request.headers.get("Content-Type")?.match(/^application\/json(?:;|$)/i)) {
    throw new ApiError(415, "json_required");
  }
  const reader = request.body?.getReader();
  if (!reader) throw new ApiError(400, "invalid_json");
  const buffer = new Uint8Array(20_000);
  let offset = 0;
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      if (offset + value.length > buffer.length) {
        await reader.cancel();
        throw new ApiError(413, "body_too_large");
      }
      buffer.set(value, offset);
      offset += value.length;
    }
  } finally {
    reader.releaseLock();
  }
  try {
    const body: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(buffer.subarray(0, offset)));
    if (typeof body !== "object" || body === null || Array.isArray(body)) throw new Error();
    return body as Record<string, unknown>;
  } catch {
    throw new ApiError(400, "invalid_json");
  }
}

export function requiredText(value: unknown, min: number, max: number, code: string): string {
  if (typeof value !== "string" || [...value].length < min || [...value].length > max) {
    throw new ApiError(400, code);
  }
  return value;
}

export function label(value: unknown, max: number, code: string): string {
  const valueAsString = typeof value === "string" ? value.normalize("NFKC").trim() : value;
  const clean = requiredText(valueAsString, 1, max, code);
  if (/[\p{Cc}\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/u.test(clean)) {
    throw new ApiError(400, code);
  }
  return clean;
}

export function base64url(bytes: ArrayBuffer | Uint8Array): string {
  const view = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  return btoa(String.fromCharCode(...view)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function decodeBase64(value: unknown, min: number, max: number): Uint8Array<ArrayBuffer> {
  if (typeof value !== "string" || value.length > Math.ceil(max * 4 / 3) || !/^[A-Za-z0-9_-]+$/.test(value)) {
    throw new ApiError(400, "invalid_envelope");
  }
  try {
    const bytes = Uint8Array.from(atob(value.replace(/-/g, "+").replace(/_/g, "/")), c => c.charCodeAt(0));
    if (bytes.length < min || bytes.length > max || base64url(bytes) !== value) throw new Error();
    return bytes;
  } catch {
    throw new ApiError(400, "invalid_envelope");
  }
}

export function randomToken(): string {
  return base64url(crypto.getRandomValues(new Uint8Array(32)));
}

export function checkedToken(value: unknown, code = "session_expired"): string {
  if (typeof value !== "string" || !tokenPattern.test(value)) throw new ApiError(401, code);
  return value;
}

export function bearer(request: Request): string {
  const header = request.headers.get("Authorization") ?? "";
  return checkedToken(header.startsWith("Bearer ") ? header.slice(7) : null);
}

export async function digest(value: string): Promise<string> {
  return base64url(await crypto.subtle.digest("SHA-256", encoder.encode(value)));
}

export async function equalSecrets(value: string, expected: string): Promise<boolean> {
  const hashes = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(value)),
    crypto.subtle.digest("SHA-256", encoder.encode(expected)),
  ]);
  return crypto.subtle.timingSafeEqual(hashes[0], hashes[1]);
}

async function peppered(value: string, pepper: string): Promise<ArrayBuffer> {
  const key = await crypto.subtle.importKey("raw", encoder.encode(pepper), {
    name: "HMAC", hash: "SHA-256",
  }, false, ["sign"]);
  return crypto.subtle.sign("HMAC", key, encoder.encode(value));
}

export async function credentialVerifier(credential: string, salt: string, pepper: string): Promise<string> {
  return base64url(await peppered(`group-chat/entry/v2/${salt}/${credential}`, pepper));
}

export async function publicBoardKey(pepper: string): Promise<string> {
  return base64url(await peppered("group-chat/public-board/key/v1", pepper));
}

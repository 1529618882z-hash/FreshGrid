const encoder = new TextEncoder();
const decoder = new TextDecoder();

export function toHex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

export function fromBase64Url(input: string): Uint8Array {
  const normalized = input.replace(/-/g, "+").replace(/_/g, "/");
  const padLen = (4 - (normalized.length % 4)) % 4;
  const binary = atob(normalized + "=".repeat(padLen));
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    out[i] = binary.charCodeAt(i);
  }
  return out;
}

export function toBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

export async function sha256Bytes(data: Uint8Array | ArrayBuffer | string): Promise<Uint8Array> {
  const buf =
    typeof data === "string"
      ? encoder.encode(data)
      : data instanceof Uint8Array
        ? data
        : new Uint8Array(data);
  const digest = await crypto.subtle.digest("SHA-256", buf as BufferSource);
  return new Uint8Array(digest);
}

export async function sha256Hex(data: Uint8Array | ArrayBuffer | string): Promise<string> {
  return toHex(await sha256Bytes(data));
}

export function constantTimeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

export async function verifyPassphrase(candidate: string, expected: string): Promise<boolean> {
  if (!expected || !candidate) return false;
  const [hashA, hashB] = await Promise.all([sha256Bytes(candidate), sha256Bytes(expected)]);
  return constantTimeEqual(hashA, hashB);
}

async function importHmacKey(secret: string): Promise<CryptoKey> {
  const keyMaterial = await sha256Bytes(`freshgrid-session-hmac:${secret}`);
  return crypto.subtle.importKey(
    "raw",
    keyMaterial as BufferSource,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"],
  );
}

export interface SessionClaims {
  sub: string;
  device: string;
  iat: number;
  exp: number;
}

export async function signSessionToken(
  claims: SessionClaims,
  secret: string,
): Promise<string> {
  const payloadBytes = encoder.encode(JSON.stringify(claims));
  const payloadB64 = toBase64Url(payloadBytes);
  const key = await importHmacKey(secret);
  const sig = new Uint8Array(
    await crypto.subtle.sign("HMAC", key, encoder.encode(payloadB64) as BufferSource),
  );
  return `${payloadB64}.${toBase64Url(sig)}`;
}

export async function verifySessionToken(
  token: string,
  secret: string,
  nowMs: number = Date.now(),
): Promise<SessionClaims | null> {
  const parts = token.split(".");
  if (parts.length !== 2) return null;
  const [payloadB64, sigB64] = parts;
  if (!payloadB64 || !sigB64) return null;
  try {
    const key = await importHmacKey(secret);
    const sigBytes = fromBase64Url(sigB64);
    const valid = await crypto.subtle.verify(
      "HMAC",
      key,
      sigBytes as BufferSource,
      encoder.encode(payloadB64) as BufferSource,
    );
    if (!valid) return null;
    const claims = JSON.parse(decoder.decode(fromBase64Url(payloadB64))) as SessionClaims;
    if (!claims || typeof claims.exp !== "number" || claims.exp <= nowMs) {
      return null;
    }
    return claims;
  } catch {
    return null;
  }
}

async function importAesKey(secret: string): Promise<CryptoKey> {
  const derived = await sha256Bytes(`freshgrid-aes-gcm-v1:${secret}`);
  return crypto.subtle.importKey("raw", derived as BufferSource, { name: "AES-GCM" }, false, [
    "encrypt",
    "decrypt",
  ]);
}

export async function encryptJSON<T>(value: T, secret: string): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await importAesKey(secret);
  const plain = encoder.encode(JSON.stringify(value));
  const cipher = new Uint8Array(
    await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, plain as BufferSource),
  );
  return `v1.${toBase64Url(iv)}.${toBase64Url(cipher)}`;
}

export async function decryptJSON<T>(encoded: string, secret: string): Promise<T | null> {
  const parts = encoded.split(".");
  if (parts.length !== 3 || parts[0] !== "v1") return null;
  try {
    const iv = fromBase64Url(parts[1]);
    const cipher = fromBase64Url(parts[2]);
    const key = await importAesKey(secret);
    const plain = new Uint8Array(
      await crypto.subtle.decrypt({ name: "AES-GCM", iv: iv as BufferSource }, key, cipher as BufferSource),
    );
    return JSON.parse(decoder.decode(plain)) as T;
  } catch {
    return null;
  }
}

export function maskSecret(raw: string): string {
  const trimmed = raw.trim();
  if (!trimmed) return "";
  if (trimmed.length <= 6) return "••••••";
  return `${trimmed.slice(0, 3)}••••${trimmed.slice(-4)}`;
}

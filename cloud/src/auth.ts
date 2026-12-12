import {
  SessionClaims,
  signSessionToken,
  verifyPassphrase,
  verifySessionToken,
} from "./crypto";
import type { Env } from "./types";

const SESSION_COOKIE_NAME = "fg_session";
const SESSION_TTL_MS = 30 * 24 * 60 * 60 * 1000;

export function jsonResponse(data: unknown, status = 200, headers: HeadersInit = {}): Response {
  const out = new Headers(headers);
  out.set("content-type", "application/json; charset=utf-8");
  out.set("cache-control", "no-store");
  return new Response(JSON.stringify(data), { status, headers: out });
}

export function getAuthSecret(env: Env): string {
  return (env.CONFIG_ENCRYPTION_KEY || env.HOUSEHOLD_PASSPHRASE || "freshgrid-dev-fallback").trim();
}

export function getExpectedPassphrase(env: Env): string {
  return (env.HOUSEHOLD_PASSPHRASE || "").trim();
}

function readCookie(request: Request, name: string): string | null {
  const raw = request.headers.get("cookie");
  if (!raw) return null;
  const pairs = raw.split(";");
  for (const pair of pairs) {
    const idx = pair.indexOf("=");
    if (idx <= 0) continue;
    const key = pair.slice(0, idx).trim();
    if (key === name) {
      return decodeURIComponent(pair.slice(idx + 1).trim());
    }
  }
  return null;
}

export interface AuthContext {
  authenticated: boolean;
  via: "bearer_passphrase" | "bearer_jwt" | "cookie" | "none";
  device: string;
}

export async function authenticateRequest(request: Request, env: Env): Promise<AuthContext> {
  const expectedPassphrase = getExpectedPassphrase(env);
  if (!expectedPassphrase) {
    return { authenticated: false, via: "none", device: "" };
  }

  const secret = getAuthSecret(env);
  const authHeader = request.headers.get("authorization")?.trim() ?? "";
  if (authHeader.toLowerCase().startsWith("bearer ")) {
    const token = authHeader.slice(7).trim();
    if (token) {
      if (await verifyPassphrase(token, expectedPassphrase)) {
        const device = request.headers.get("x-device-id")?.trim() || "ios-client";
        return { authenticated: true, via: "bearer_passphrase", device };
      }
      const claims = await verifySessionToken(token, secret);
      if (claims) {
        return { authenticated: true, via: "bearer_jwt", device: claims.device };
      }
    }
  }

  // WebSocket upgrade from browsers or native clients may pass token in query string if header/cookie unavailable
  const url = new URL(request.url);
  const queryToken = url.searchParams.get("token")?.trim();
  if (queryToken) {
    if (await verifyPassphrase(queryToken, expectedPassphrase)) {
      const device = url.searchParams.get("deviceId")?.trim() || "ws-client";
      return { authenticated: true, via: "bearer_passphrase", device };
    }
    const claims = await verifySessionToken(queryToken, secret);
    if (claims) {
      return { authenticated: true, via: "bearer_jwt", device: claims.device };
    }
  }

  const cookieToken = readCookie(request, SESSION_COOKIE_NAME);
  if (cookieToken) {
    const claims = await verifySessionToken(cookieToken, secret);
    if (claims) {
      return { authenticated: true, via: "cookie", device: claims.device };
    }
  }

  return { authenticated: false, via: "none", device: "" };
}

export async function handleLogin(request: Request, env: Env): Promise<Response> {
  const expected = getExpectedPassphrase(env);
  if (!expected) {
    return jsonResponse(
      { error: "服务端未设置 HOUSEHOLD_PASSPHRASE 密钥，请先通过 wrangler secret 配置。" },
      503,
    );
  }

  let body: { passphrase?: string; deviceId?: string };
  try {
    body = (await request.json()) as { passphrase?: string; deviceId?: string };
  } catch {
    return jsonResponse({ error: "请求格式错误" }, 400);
  }

  const candidate = (body.passphrase ?? "").trim();
  if (!(await verifyPassphrase(candidate, expected))) {
    return jsonResponse({ error: "家庭访问口令不正确" }, 401);
  }

  const now = Date.now();
  const device = (body.deviceId ?? "web-browser").trim().slice(0, 64) || "web-browser";
  const claims: SessionClaims = {
    sub: "household",
    device,
    iat: now,
    exp: now + SESSION_TTL_MS,
  };
  const token = await signSessionToken(claims, getAuthSecret(env));
  const isSecure = new URL(request.url).protocol === "https:";
  const cookieParts = [
    `${SESSION_COOKIE_NAME}=${encodeURIComponent(token)}`,
    "Path=/",
    "HttpOnly",
    "SameSite=Lax",
    `Max-Age=${Math.floor(SESSION_TTL_MS / 1000)}`,
  ];
  if (isSecure) cookieParts.push("Secure");

  return jsonResponse(
    {
      ok: true,
      token,
      expiresAtMs: claims.exp,
      device,
    },
    200,
    { "set-cookie": cookieParts.join("; ") },
  );
}

export function handleLogout(request: Request): Response {
  const isSecure = new URL(request.url).protocol === "https:";
  const cookieParts = [
    `${SESSION_COOKIE_NAME}=`,
    "Path=/",
    "HttpOnly",
    "SameSite=Lax",
    "Max-Age=0",
  ];
  if (isSecure) cookieParts.push("Secure");
  return jsonResponse({ ok: true }, 200, { "set-cookie": cookieParts.join("; ") });
}

export async function handleSessionCheck(request: Request, env: Env): Promise<Response> {
  const expected = getExpectedPassphrase(env);
  if (!expected) {
    return jsonResponse({
      authenticated: false,
      passphraseConfigured: false,
    });
  }
  const auth = await authenticateRequest(request, env);
  return jsonResponse({
    authenticated: auth.authenticated,
    passphraseConfigured: true,
    device: auth.device || null,
  });
}

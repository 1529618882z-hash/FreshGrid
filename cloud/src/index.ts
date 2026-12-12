import {
  authenticateRequest,
  handleLogin,
  handleLogout,
  handleSessionCheck,
  jsonResponse,
} from "./auth";
import {
  handleMediaDelete,
  handleMediaGet,
  handleMediaList,
  handleMediaPut,
} from "./mediaRoutes";
import { handleAIProxy, handleBarcodeLookup } from "./proxyRoutes";
import {
  handleGetServiceConfigs,
  handlePutAIConfig,
  handlePutBarcodeConfig,
} from "./serviceConfigRoutes";
import { broadcastSyncAvailable, HouseholdSyncHub } from "./syncHub";
import { applyPushChanges, getLatestSeq, handleBootstrap, pullChanges } from "./syncService";
import type { Env, SyncBootstrapRequest, SyncPushRequest } from "./types";

export { HouseholdSyncHub };

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const { pathname } = url;

    // Health check (unauthenticated)
    if (pathname === "/api/health" && request.method === "GET") {
      return jsonResponse({ ok: true, service: "freshgrid-sync", serverTimeMs: Date.now() });
    }

    // Auth endpoints
    if (pathname === "/api/auth/login" && request.method === "POST") {
      return handleLogin(request, env);
    }
    if (pathname === "/api/auth/logout" && request.method === "POST") {
      return handleLogout(request);
    }
    if (pathname === "/api/auth/session" && request.method === "GET") {
      return handleSessionCheck(request, env);
    }

    // WebSocket real-time hub
    if (pathname === "/ws" || pathname === "/api/ws") {
      const auth = await authenticateRequest(request, env);
      if (!auth.authenticated) {
        return jsonResponse({ error: "未登录或同步凭证无效" }, 401);
      }
      const id = env.SYNC_HUB.idFromName("household-primary");
      const stub = env.SYNC_HUB.get(id);
      const forwardUrl = new URL(request.url);
      if (!forwardUrl.searchParams.has("deviceId") && auth.device) {
        forwardUrl.searchParams.set("deviceId", auth.device);
      }
      return stub.fetch(new Request(forwardUrl.toString(), request));
    }

    // Protected API routes
    if (pathname.startsWith("/api/")) {
      const auth = await authenticateRequest(request, env);
      if (!auth.authenticated) {
        return jsonResponse({ error: "未登录或同步凭证无效" }, 401);
      }

      if (pathname === "/api/sync/status" && request.method === "GET") {
        const latestSeq = await getLatestSeq(env.DB);
        const countRow = await env.DB.prepare(
          `SELECT COUNT(*) AS active_count FROM sync_entities WHERE deleted_at_ms IS NULL`,
        ).first<{ active_count: number }>();
        const mediaRow = await env.DB.prepare(
          `SELECT COUNT(*) AS media_count, COALESCE(SUM(byte_size), 0) AS total_bytes
           FROM media_blobs WHERE deleted_at_ms IS NULL`,
        ).first<{ media_count: number; total_bytes: number }>();
        return jsonResponse({
          ok: true,
          latestSeq,
          activeEntityCount: Number(countRow?.active_count ?? 0),
          mediaCount: Number(mediaRow?.media_count ?? 0),
          mediaTotalBytes: Number(mediaRow?.total_bytes ?? 0),
          serverTimeMs: Date.now(),
        });
      }

      if (pathname === "/api/sync/pull" && request.method === "GET") {
        const since = Number(url.searchParams.get("since") ?? 0);
        const limit = Number(url.searchParams.get("limit") ?? 500);
        const result = await pullChanges(env.DB, since, limit);
        return jsonResponse(result);
      }

      if (pathname === "/api/sync/push" && request.method === "POST") {
        let body: SyncPushRequest;
        try {
          body = (await request.json()) as SyncPushRequest;
        } catch {
          return jsonResponse({ error: "推送 JSON 格式无效" }, 400);
        }
        const deviceId = body.deviceId || auth.device || "unknown";
        const result = await applyPushChanges(env.DB, { ...body, deviceId }, true);
        if (result.acceptedCount > 0) {
          await broadcastSyncAvailable(env, result.latestSeq, deviceId, "sync_available");
        }
        return jsonResponse(result);
      }

      if (pathname === "/api/sync/bootstrap" && request.method === "POST") {
        let body: SyncBootstrapRequest;
        try {
          body = (await request.json()) as SyncBootstrapRequest;
        } catch {
          return jsonResponse({ error: "初始化同步 JSON 无效" }, 400);
        }
        const deviceId = body.deviceId || auth.device || "unknown";
        const result = await handleBootstrap(env.DB, { ...body, deviceId });
        if (result.mode !== "replace_local") {
          await broadcastSyncAvailable(env, result.latestSeq, deviceId, "sync_available");
        }
        return jsonResponse(result);
      }

      if (pathname === "/api/media" && request.method === "GET") {
        return handleMediaList(env);
      }
      if (pathname.startsWith("/api/media/")) {
        const fileName = pathname.slice("/api/media/".length);
        if (request.method === "GET") return handleMediaGet(fileName, env);
        if (request.method === "PUT") return handleMediaPut(fileName, request, env);
        if (request.method === "DELETE") return handleMediaDelete(fileName, env);
      }

      if (pathname === "/api/config" && request.method === "GET") {
        return handleGetServiceConfigs(env);
      }
      if (pathname === "/api/config/ai" && request.method === "PUT") {
        return handlePutAIConfig(request, env, auth.device);
      }
      if (pathname === "/api/config/barcode" && request.method === "PUT") {
        return handlePutBarcodeConfig(request, env, auth.device);
      }

      if (pathname.startsWith("/api/ai/") && request.method === "POST") {
        const action = pathname.slice("/api/ai/".length);
        return handleAIProxy(action, request, env);
      }

      if (pathname === "/api/barcode/lookup" && request.method === "GET") {
        return handleBarcodeLookup(request, env);
      }

      return jsonResponse({ error: "接口路径不存在" }, 404);
    }

    // Serve static SPA assets
    if (env.ASSETS) {
      return env.ASSETS.fetch(request);
    }
    return new Response("FreshGrid Cloud Sync Worker is running.", { status: 200 });
  },
};

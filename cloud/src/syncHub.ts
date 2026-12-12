import { DurableObject } from "cloudflare:workers";
import type { Env } from "./types";

interface SocketAttachment {
  deviceId: string;
  connectedAtMs: number;
}

export class HouseholdSyncHub extends DurableObject<Env> {
  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === "/notify" && request.method === "POST") {
      let body: { latestSeq?: number; originDeviceId?: string; event?: string } = {};
      try {
        body = (await request.json()) as {
          latestSeq?: number;
          originDeviceId?: string;
          event?: string;
        };
      } catch {
        // Ignore malformed body
      }
      const message = JSON.stringify({
        type: body.event || "sync_available",
        latestSeq: body.latestSeq ?? 0,
        originDeviceId: body.originDeviceId ?? "",
        serverTimeMs: Date.now(),
      });

      const sockets = this.ctx.getWebSockets();
      let delivered = 0;
      for (const ws of sockets) {
        try {
          const meta = ws.deserializeAttachment() as SocketAttachment | null;
          if (body.originDeviceId && meta?.deviceId && meta.deviceId === body.originDeviceId) {
            continue;
          }
          ws.send(message);
          delivered += 1;
        } catch {
          try {
            ws.close(1011, "send failed");
          } catch {
            // ignore
          }
        }
      }
      return new Response(JSON.stringify({ delivered, total: sockets.length }), {
        headers: { "content-type": "application/json" },
      });
    }

    if (request.headers.get("upgrade")?.toLowerCase() === "websocket") {
      const deviceId = (url.searchParams.get("deviceId") || "anonymous").slice(0, 64);
      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair);

      this.ctx.acceptWebSocket(server);
      const attachment: SocketAttachment = {
        deviceId,
        connectedAtMs: Date.now(),
      };
      server.serializeAttachment(attachment);
      server.send(
        JSON.stringify({
          type: "connected",
          deviceId,
          serverTimeMs: Date.now(),
        }),
      );

      return new Response(null, { status: 101, webSocket: client });
    }

    return new Response("HouseholdSyncHub ready", { status: 200 });
  }

  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer): Promise<void> {
    if (typeof message !== "string") return;
    if (message === "ping") {
      ws.send(JSON.stringify({ type: "pong", serverTimeMs: Date.now() }));
      return;
    }
    try {
      const parsed = JSON.parse(message) as { type?: string };
      if (parsed.type === "ping") {
        ws.send(JSON.stringify({ type: "pong", serverTimeMs: Date.now() }));
      }
    } catch {
      // Ignore non-JSON heartbeat payloads
    }
  }

  async webSocketClose(ws: WebSocket, code: number, reason: string): Promise<void> {
    try {
      ws.close(code, reason);
    } catch {
      // Already closed
    }
  }
}

export async function broadcastSyncAvailable(
  env: Env,
  latestSeq: number,
  originDeviceId: string,
  event: string = "sync_available",
): Promise<void> {
  try {
    const id = env.SYNC_HUB.idFromName("household-primary");
    const stub = env.SYNC_HUB.get(id);
    await stub.fetch("https://sync-hub.internal/notify", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ latestSeq, originDeviceId, event }),
    });
  } catch {
    // Non-fatal: clients still recover via pull on reconnect/foreground
  }
}

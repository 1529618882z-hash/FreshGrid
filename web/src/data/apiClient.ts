import type { AIConfigPublicSummary, BarcodeConfigPublicSummary } from "../domain/types";

export type SyncEntityType =
  | "storage_zone"
  | "inventory_item"
  | "recipe"
  | "meal_plan_entry"
  | "cookware_item"
  | "barcode_catalog"
  | "user_profile"
  | "activity_log"
  | "consumable"
  | "ingredient_alias"
  | "app_preferences";

export interface SyncChangePayload {
  entityType: SyncEntityType;
  entityId: string;
  op: "upsert" | "delete";
  payload?: Record<string, unknown> | null;
  updatedAtMs: number;
  deletedAtMs?: number | null;
}

export interface SyncChangeRecord extends SyncChangePayload {
  seq: number;
  originDeviceId: string;
}

export interface SyncPullResponse {
  changes: SyncChangeRecord[];
  latestSeq: number;
  hasMore: boolean;
  serverTimeMs: number;
}

export interface SyncPushResponse {
  acceptedCount: number;
  skippedCount: number;
  remappedIds: Record<string, string>;
  latestSeq: number;
  serverTimeMs: number;
}

export interface SyncBootstrapResponse {
  mode: "merge" | "replace_cloud" | "replace_local";
  latestSeq: number;
  remappedIds: Record<string, string>;
  entities: SyncChangeRecord[];
  mediaFiles: Array<{ fileName: string; byteSize: number; sha256: string; updatedAtMs: number }>;
  serverTimeMs: number;
}

export interface SessionInfo {
  authenticated: boolean;
  passphraseConfigured: boolean;
  device: string | null;
}

export interface ServiceConfigsResponse {
  ai: AIConfigPublicSummary;
  barcode: BarcodeConfigPublicSummary;
}

export interface SyncStatusResponse {
  ok: boolean;
  latestSeq: number;
  activeEntityCount: number;
  mediaCount: number;
  mediaTotalBytes: number;
  serverTimeMs: number;
}

async function apiFetch<T>(url: string, init: RequestInit = {}): Promise<T> {
  const resp = await fetch(url, {
    credentials: "include",
    ...init,
    headers: {
      ...(init.body && !(init.body instanceof Uint8Array) && !(init.body instanceof Blob)
        ? { "content-type": "application/json" }
        : {}),
      ...(init.headers ?? {}),
    },
  });

  if (!resp.ok) {
    let message = `请求失败 HTTP ${resp.status}`;
    try {
      const err = (await resp.json()) as { error?: string };
      if (err.error) message = err.error;
    } catch {
      // ignore
    }
    const error = new Error(message) as Error & { status?: number };
    error.status = resp.status;
    throw error;
  }
  return (await resp.json()) as T;
}

export const apiClient = {
  getSession: () => apiFetch<SessionInfo>("/api/auth/session"),

  login: (passphrase: string, deviceId: string) =>
    apiFetch<{ ok: boolean; token: string; expiresAtMs: number }>("/api/auth/login", {
      method: "POST",
      body: JSON.stringify({ passphrase, deviceId }),
    }),

  logout: () => apiFetch<{ ok: boolean }>("/api/auth/logout", { method: "POST" }),

  getSyncStatus: () => apiFetch<SyncStatusResponse>("/api/sync/status"),

  pull: (since: number, limit = 500) =>
    apiFetch<SyncPullResponse>(`/api/sync/pull?since=${Math.max(0, since)}&limit=${limit}`),

  push: (deviceId: string, changes: SyncChangePayload[]) =>
    apiFetch<SyncPushResponse>("/api/sync/push", {
      method: "POST",
      body: JSON.stringify({ deviceId, changes }),
    }),

  bootstrap: (
    deviceId: string,
    mode: "merge" | "replace_cloud" | "replace_local",
    changes: SyncChangePayload[],
  ) =>
    apiFetch<SyncBootstrapResponse>("/api/sync/bootstrap", {
      method: "POST",
      body: JSON.stringify({ deviceId, mode, changes }),
    }),

  getServiceConfigs: () => apiFetch<ServiceConfigsResponse>("/api/config"),

  saveAIConfig: (payload: {
    baseURL: string;
    apiKey?: string;
    textModel: string;
    visionModel: string;
    reuseTextModelForVision: boolean;
    clearApiKey?: boolean;
  }) =>
    apiFetch<{ ok: boolean; ai: AIConfigPublicSummary }>("/api/config/ai", {
      method: "PUT",
      body: JSON.stringify(payload),
    }),

  saveBarcodeConfig: (payload: {
    mxnzpAppId: string;
    mxnzpAppSecret?: string;
    customURLTemplate: string;
    customAuthHeader?: string;
    enableOpenFoodFactsCN: boolean;
    enableOpenFoodFactsGlobal: boolean;
    enableUPCItemDB: boolean;
    clearMxnzpSecret?: boolean;
    clearCustomAuthHeader?: boolean;
  }) =>
    apiFetch<{ ok: boolean; barcode: BarcodeConfigPublicSummary }>("/api/config/barcode", {
      method: "PUT",
      body: JSON.stringify(payload),
    }),

  testAIConnection: () =>
    apiFetch<{ ok: boolean; latencyMs: number; model: string }>("/api/ai/test", {
      method: "POST",
      body: "{}",
    }),

  callAI: <T = unknown>(
    action: string,
    payload: {
      systemPrompt: string;
      userText: string;
      imagesDataUrls?: string[];
      useVisionModel?: boolean;
      temperature?: number;
      maxTokens?: number;
    },
  ) =>
    apiFetch<{ ok: boolean; data: T; raw: string; model: string }>(`/api/ai/${action}`, {
      method: "POST",
      body: JSON.stringify(payload),
    }),

  lookupBarcode: (code: string) =>
    apiFetch<{
      barcode: string;
      result: {
        barcode: string;
        name: string;
        brand: string | null;
        itemKind: "fresh" | "condiment" | "instantMeal";
        categoryTag: string;
        defaultQuantity: number;
        defaultUnit: string;
        defaultShelfLifeDays: number | null;
        openedShelfLifeDays: number | null;
        nutritionBasis: "per100g" | "per100ml" | "perServing" | "perPiece";
        nutrition: { kcal: number; proteinG: number; carbsG: number; fatG: number };
        lastKnownPrice: number | null;
        source: string;
      } | null;
      traces: Array<{ sourceName: string; detail: string; hit: boolean }>;
    }>(`/api/barcode/lookup?code=${encodeURIComponent(code)}`),

  uploadMedia: async (fileName: string, blob: Blob): Promise<{ fileName: string; byteSize: number }> => {
    const resp = await fetch(`/api/media/${encodeURIComponent(fileName)}`, {
      method: "PUT",
      credentials: "include",
      headers: { "content-type": blob.type || "image/webp" },
      body: blob,
    });
    if (!resp.ok) {
      const err = (await resp.json().catch(() => ({}))) as { error?: string };
      throw new Error(err.error || `图片上传失败 HTTP ${resp.status}`);
    }
    return (await resp.json()) as { fileName: string; byteSize: number };
  },
};

import { getAuthSecret, jsonResponse } from "./auth";
import { decryptJSON, encryptJSON, maskSecret } from "./crypto";
import { broadcastSyncAvailable } from "./syncHub";
import { getLatestSeq } from "./syncService";
import type {
  AIConfigPublicSummary,
  AIConfigSecretPayload,
  BarcodeConfigPublicSummary,
  BarcodeConfigSecretPayload,
  Env,
} from "./types";

const AI_CONFIG_KEY = "ai_config";
const BARCODE_CONFIG_KEY = "barcode_config";

export const DEFAULT_AI_CONFIG: AIConfigSecretPayload = {
  baseURL: "https://api.openai.com/v1",
  apiKey: "",
  textModel: "gpt-4o-mini",
  visionModel: "gpt-4o-mini",
  reuseTextModelForVision: true,
};

export const DEFAULT_BARCODE_CONFIG: BarcodeConfigSecretPayload = {
  mxnzpAppId: "",
  mxnzpAppSecret: "",
  customURLTemplate: "",
  customAuthHeader: "",
  enableOpenFoodFactsCN: true,
  enableOpenFoodFactsGlobal: true,
  enableUPCItemDB: true,
};

export function summarizeAIConfig(
  cfg: AIConfigSecretPayload,
  updatedAtMs: number,
): AIConfigPublicSummary {
  const hasApiKey = cfg.apiKey.trim().length > 0;
  return {
    baseURL: cfg.baseURL,
    textModel: cfg.textModel,
    visionModel: cfg.visionModel,
    reuseTextModelForVision: cfg.reuseTextModelForVision,
    hasApiKey,
    apiKeyMask: hasApiKey ? maskSecret(cfg.apiKey) : "",
    isConfigured: hasApiKey && cfg.baseURL.trim().length > 0 && cfg.textModel.trim().length > 0,
    updatedAtMs,
  };
}

export function summarizeBarcodeConfig(
  cfg: BarcodeConfigSecretPayload,
  updatedAtMs: number,
): BarcodeConfigPublicSummary {
  const hasMxnzp = cfg.mxnzpAppId.trim().length > 0 && cfg.mxnzpAppSecret.trim().length > 0;
  const trimmedUrl = cfg.customURLTemplate.trim();
  const hasCustom =
    (trimmedUrl.startsWith("https://") || trimmedUrl.startsWith("http://")) &&
    trimmedUrl.includes("{barcode}");
  const summaryLabel = hasMxnzp
    ? "MXNZP + 公开多源"
    : hasCustom
      ? "自定义源 + 公开多源"
      : "仅公开免 Key 源";

  return {
    mxnzpAppId: cfg.mxnzpAppId,
    hasMxnzpSecret: cfg.mxnzpAppSecret.trim().length > 0,
    customURLTemplate: cfg.customURLTemplate,
    hasCustomAuthHeader: cfg.customAuthHeader.trim().length > 0,
    enableOpenFoodFactsCN: cfg.enableOpenFoodFactsCN,
    enableOpenFoodFactsGlobal: cfg.enableOpenFoodFactsGlobal,
    enableUPCItemDB: cfg.enableUPCItemDB,
    summaryLabel,
    updatedAtMs,
  };
}

export async function loadDecryptedAIConfig(
  env: Env,
): Promise<{ config: AIConfigSecretPayload; updatedAtMs: number }> {
  const row = await env.DB.prepare(
    `SELECT encrypted_payload, updated_at_ms FROM service_configs WHERE config_key = ?`,
  )
    .bind(AI_CONFIG_KEY)
    .first<{ encrypted_payload: string; updated_at_ms: number }>();

  if (!row) return { config: { ...DEFAULT_AI_CONFIG }, updatedAtMs: 0 };
  const decrypted = await decryptJSON<AIConfigSecretPayload>(
    row.encrypted_payload,
    getAuthSecret(env),
  );
  return {
    config: { ...DEFAULT_AI_CONFIG, ...(decrypted ?? {}) },
    updatedAtMs: Number(row.updated_at_ms),
  };
}

export async function loadDecryptedBarcodeConfig(
  env: Env,
): Promise<{ config: BarcodeConfigSecretPayload; updatedAtMs: number }> {
  const row = await env.DB.prepare(
    `SELECT encrypted_payload, updated_at_ms FROM service_configs WHERE config_key = ?`,
  )
    .bind(BARCODE_CONFIG_KEY)
    .first<{ encrypted_payload: string; updated_at_ms: number }>();

  if (!row) return { config: { ...DEFAULT_BARCODE_CONFIG }, updatedAtMs: 0 };
  const decrypted = await decryptJSON<BarcodeConfigSecretPayload>(
    row.encrypted_payload,
    getAuthSecret(env),
  );
  return {
    config: { ...DEFAULT_BARCODE_CONFIG, ...(decrypted ?? {}) },
    updatedAtMs: Number(row.updated_at_ms),
  };
}

export async function handleGetServiceConfigs(env: Env): Promise<Response> {
  const [ai, barcode] = await Promise.all([
    loadDecryptedAIConfig(env),
    loadDecryptedBarcodeConfig(env),
  ]);
  return jsonResponse({
    ai: summarizeAIConfig(ai.config, ai.updatedAtMs),
    barcode: summarizeBarcodeConfig(barcode.config, barcode.updatedAtMs),
  });
}

export async function handlePutAIConfig(
  request: Request,
  env: Env,
  originDeviceId: string,
): Promise<Response> {
  let body: Partial<AIConfigSecretPayload> & { clearApiKey?: boolean };
  try {
    body = (await request.json()) as Partial<AIConfigSecretPayload> & { clearApiKey?: boolean };
  } catch {
    return jsonResponse({ error: "配置 JSON 格式无效" }, 400);
  }

  const current = await loadDecryptedAIConfig(env);
  const nextApiKey = body.clearApiKey
    ? ""
    : typeof body.apiKey === "string" && body.apiKey.trim().length > 0
      ? body.apiKey.trim()
      : current.config.apiKey;

  const merged: AIConfigSecretPayload = {
    baseURL: (body.baseURL ?? current.config.baseURL).trim() || DEFAULT_AI_CONFIG.baseURL,
    apiKey: nextApiKey,
    textModel: (body.textModel ?? current.config.textModel).trim() || DEFAULT_AI_CONFIG.textModel,
    visionModel:
      (body.visionModel ?? current.config.visionModel).trim() || DEFAULT_AI_CONFIG.visionModel,
    reuseTextModelForVision:
      typeof body.reuseTextModelForVision === "boolean"
        ? body.reuseTextModelForVision
        : current.config.reuseTextModelForVision,
  };

  const nowMs = Date.now();
  const summary = summarizeAIConfig(merged, nowMs);
  const encrypted = await encryptJSON(merged, getAuthSecret(env));

  await env.DB.prepare(
    `INSERT INTO service_configs (config_key, encrypted_payload, public_summary_json, updated_at_ms)
     VALUES (?, ?, ?, ?)
     ON CONFLICT (config_key) DO UPDATE SET
       encrypted_payload = excluded.encrypted_payload,
       public_summary_json = excluded.public_summary_json,
       updated_at_ms = excluded.updated_at_ms`,
  )
    .bind(AI_CONFIG_KEY, encrypted, JSON.stringify(summary), nowMs)
    .run();

  const latestSeq = await getLatestSeq(env.DB);
  await broadcastSyncAvailable(env, latestSeq, originDeviceId, "config_updated");

  return jsonResponse({ ok: true, ai: summary });
}

export async function handlePutBarcodeConfig(
  request: Request,
  env: Env,
  originDeviceId: string,
): Promise<Response> {
  let body: Partial<BarcodeConfigSecretPayload> & {
    clearMxnzpSecret?: boolean;
    clearCustomAuthHeader?: boolean;
  };
  try {
    body = (await request.json()) as Partial<BarcodeConfigSecretPayload> & {
      clearMxnzpSecret?: boolean;
      clearCustomAuthHeader?: boolean;
    };
  } catch {
    return jsonResponse({ error: "配置 JSON 格式无效" }, 400);
  }

  const current = await loadDecryptedBarcodeConfig(env);
  const nextMxnzpSecret = body.clearMxnzpSecret
    ? ""
    : typeof body.mxnzpAppSecret === "string" && body.mxnzpAppSecret.trim().length > 0
      ? body.mxnzpAppSecret.trim()
      : current.config.mxnzpAppSecret;

  const nextCustomAuth = body.clearCustomAuthHeader
    ? ""
    : typeof body.customAuthHeader === "string" && body.customAuthHeader.trim().length > 0
      ? body.customAuthHeader.trim()
      : current.config.customAuthHeader;

  const merged: BarcodeConfigSecretPayload = {
    mxnzpAppId: (body.mxnzpAppId ?? current.config.mxnzpAppId).trim(),
    mxnzpAppSecret: nextMxnzpSecret,
    customURLTemplate: (body.customURLTemplate ?? current.config.customURLTemplate).trim(),
    customAuthHeader: nextCustomAuth,
    enableOpenFoodFactsCN:
      typeof body.enableOpenFoodFactsCN === "boolean"
        ? body.enableOpenFoodFactsCN
        : current.config.enableOpenFoodFactsCN,
    enableOpenFoodFactsGlobal:
      typeof body.enableOpenFoodFactsGlobal === "boolean"
        ? body.enableOpenFoodFactsGlobal
        : current.config.enableOpenFoodFactsGlobal,
    enableUPCItemDB:
      typeof body.enableUPCItemDB === "boolean"
        ? body.enableUPCItemDB
        : current.config.enableUPCItemDB,
  };

  const nowMs = Date.now();
  const summary = summarizeBarcodeConfig(merged, nowMs);
  const encrypted = await encryptJSON(merged, getAuthSecret(env));

  await env.DB.prepare(
    `INSERT INTO service_configs (config_key, encrypted_payload, public_summary_json, updated_at_ms)
     VALUES (?, ?, ?, ?)
     ON CONFLICT (config_key) DO UPDATE SET
       encrypted_payload = excluded.encrypted_payload,
       public_summary_json = excluded.public_summary_json,
       updated_at_ms = excluded.updated_at_ms`,
  )
    .bind(BARCODE_CONFIG_KEY, encrypted, JSON.stringify(summary), nowMs)
    .run();

  const latestSeq = await getLatestSeq(env.DB);
  await broadcastSyncAvailable(env, latestSeq, originDeviceId, "config_updated");

  return jsonResponse({ ok: true, barcode: summary });
}

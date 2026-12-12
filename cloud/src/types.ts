export interface Env {
  DB: D1Database;
  SYNC_HUB: DurableObjectNamespace;
  ASSETS?: Fetcher;
  HOUSEHOLD_PASSPHRASE: string;
  CONFIG_ENCRYPTION_KEY: string;
}

export const SYNC_ENTITY_TYPES = [
  "storage_zone",
  "inventory_item",
  "recipe",
  "meal_plan_entry",
  "cookware_item",
  "barcode_catalog",
  "user_profile",
  "activity_log",
  "consumable",
  "ingredient_alias",
  "app_preferences",
] as const;

export type SyncEntityType = (typeof SYNC_ENTITY_TYPES)[number];

export function isSyncEntityType(raw: string): raw is SyncEntityType {
  return (SYNC_ENTITY_TYPES as readonly string[]).includes(raw);
}

export type SyncOperation = "upsert" | "delete";

export interface SyncChangeInput {
  entityType: SyncEntityType;
  entityId: string;
  op: SyncOperation;
  payload?: Record<string, unknown> | null;
  updatedAtMs: number;
  deletedAtMs?: number | null;
}

export interface SyncChangeRecord {
  seq: number;
  entityType: SyncEntityType;
  entityId: string;
  op: SyncOperation;
  payload: Record<string, unknown> | null;
  updatedAtMs: number;
  deletedAtMs: number | null;
  originDeviceId: string;
}

export interface SyncPushRequest {
  deviceId: string;
  changes: SyncChangeInput[];
}

export interface SyncPushResponse {
  acceptedCount: number;
  skippedCount: number;
  remappedIds: Record<string, string>;
  latestSeq: number;
  serverTimeMs: number;
}

export interface SyncPullResponse {
  changes: SyncChangeRecord[];
  latestSeq: number;
  hasMore: boolean;
  serverTimeMs: number;
}

export type BootstrapMode = "merge" | "replace_cloud" | "replace_local";

export interface SyncBootstrapRequest {
  deviceId: string;
  mode: BootstrapMode;
  changes: SyncChangeInput[];
}

export interface SyncBootstrapResponse {
  mode: BootstrapMode;
  latestSeq: number;
  remappedIds: Record<string, string>;
  entities: SyncChangeRecord[];
  mediaFiles: Array<{ fileName: string; byteSize: number; sha256: string; updatedAtMs: number }>;
  serverTimeMs: number;
}

export interface AIConfigSecretPayload {
  baseURL: string;
  apiKey: string;
  textModel: string;
  visionModel: string;
  reuseTextModelForVision: boolean;
}

export interface AIConfigPublicSummary {
  baseURL: string;
  textModel: string;
  visionModel: string;
  reuseTextModelForVision: boolean;
  hasApiKey: boolean;
  apiKeyMask: string;
  isConfigured: boolean;
  updatedAtMs: number;
}

export interface BarcodeConfigSecretPayload {
  mxnzpAppId: string;
  mxnzpAppSecret: string;
  customURLTemplate: string;
  customAuthHeader: string;
  enableOpenFoodFactsCN: boolean;
  enableOpenFoodFactsGlobal: boolean;
  enableUPCItemDB: boolean;
}

export interface BarcodeConfigPublicSummary {
  mxnzpAppId: string;
  hasMxnzpSecret: boolean;
  customURLTemplate: string;
  hasCustomAuthHeader: boolean;
  enableOpenFoodFactsCN: boolean;
  enableOpenFoodFactsGlobal: boolean;
  enableUPCItemDB: boolean;
  summaryLabel: string;
  updatedAtMs: number;
}

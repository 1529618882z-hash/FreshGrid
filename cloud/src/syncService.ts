import {
  BootstrapMode,
  isSyncEntityType,
  SyncBootstrapRequest,
  SyncBootstrapResponse,
  SyncChangeInput,
  SyncChangeRecord,
  SyncEntityType,
  SyncPullResponse,
  SyncPushRequest,
  SyncPushResponse,
} from "./types";

interface EntityRow {
  entity_type: string;
  entity_id: string;
  natural_key: string | null;
  payload_json: string;
  updated_at_ms: number;
  deleted_at_ms: number | null;
  origin_device_id: string;
  server_seq: number;
}

interface ChangeRow {
  seq: number;
  entity_type: string;
  entity_id: string;
  op: "upsert" | "delete";
  payload_json: string | null;
  updated_at_ms: number;
  deleted_at_ms: number | null;
  origin_device_id: string;
}

/**
 * Computes deterministic natural deduplication keys for built-in seed records and singletons
 * so two clients that bootstrapped independently with random UUIDs merge cleanly without duplicates.
 */
export function computeNaturalKey(
  entityType: SyncEntityType,
  payload: Record<string, unknown> | null | undefined,
): string | null {
  if (!payload) return null;
  switch (entityType) {
    case "storage_zone": {
      const zoneType = String(payload.zoneTypeRaw ?? payload.zoneType ?? "").trim().toLowerCase();
      const name = String(payload.name ?? "").trim().toLowerCase();
      return zoneType && name ? `zone:${zoneType}:${name}` : null;
    }
    case "cookware_item": {
      const code = String(payload.code ?? "").trim().toLowerCase();
      if (code) return `cookware:code:${code}`;
      const name = String(payload.name ?? "").trim().toLowerCase();
      return name ? `cookware:name:${name}` : null;
    }
    case "recipe": {
      const source = String(payload.sourceRaw ?? payload.source ?? "").trim().toLowerCase();
      const title = String(payload.title ?? "").trim().toLowerCase();
      if (source === "seed" && title) {
        return `recipe:seed:${title}`;
      }
      return null;
    }
    case "barcode_catalog": {
      const barcode = String(payload.barcode ?? "").trim();
      return barcode ? `barcode:${barcode}` : null;
    }
    case "user_profile": {
      const key = String(payload.profileKey ?? "default").trim() || "default";
      return `profile:${key}`;
    }
    case "app_preferences": {
      return "prefs:default";
    }
    case "meal_plan_entry": {
      const dateKey = String(payload.dateKey ?? "").trim();
      const slot = String(payload.slotRaw ?? payload.slot ?? "").trim().toLowerCase();
      const recipeId = payload.recipeId;
      const customTitle = String(payload.customTitle ?? "").trim();
      const hasMeal = Boolean(recipeId) || customTitle.length > 0;
      if (!hasMeal && dateKey && slot) {
        return `meal_placeholder:${dateKey}:${slot}`;
      }
      return null;
    }
    default:
      return null;
  }
}

export function normalizePayloadIds(
  entityType: SyncEntityType,
  payload: Record<string, unknown>,
  canonicalId: string,
  remappedIds: Record<string, string>,
): Record<string, unknown> {
  const copy: Record<string, unknown> = { ...payload, id: canonicalId };
  if (entityType === "inventory_item" && typeof copy.zoneId === "string" && remappedIds[copy.zoneId]) {
    copy.zoneId = remappedIds[copy.zoneId];
  }
  if (entityType === "meal_plan_entry" && typeof copy.recipeId === "string" && remappedIds[copy.recipeId]) {
    copy.recipeId = remappedIds[copy.recipeId];
  }
  if (entityType === "activity_log" && typeof copy.itemId === "string" && remappedIds[copy.itemId]) {
    copy.itemId = remappedIds[copy.itemId];
  }
  return copy;
}

export async function getLatestSeq(db: D1Database): Promise<number> {
  const row = await db
    .prepare("SELECT COALESCE(MAX(seq), 0) AS latest FROM sync_changes")
    .first<{ latest: number }>();
  return Number(row?.latest ?? 0);
}

export async function pullChanges(
  db: D1Database,
  sinceSeq: number,
  limit = 500,
): Promise<SyncPullResponse> {
  const clampedLimit = Math.max(1, Math.min(1000, limit));
  const safeSince = Math.max(0, Math.floor(sinceSeq));

  const rows = await db
    .prepare(
      `SELECT seq, entity_type, entity_id, op, payload_json, updated_at_ms, deleted_at_ms, origin_device_id
       FROM sync_changes
       WHERE seq > ?
       ORDER BY seq ASC
       LIMIT ?`,
    )
    .bind(safeSince, clampedLimit + 1)
    .all<ChangeRow>();

  const list = rows.results ?? [];
  const hasMore = list.length > clampedLimit;
  const page = hasMore ? list.slice(0, clampedLimit) : list;

  // Deduplicate repeated mutations for the same entity within one batch while preserving latest seq
  const latestByEntity = new Map<string, SyncChangeRecord>();
  for (const row of page) {
    if (!isSyncEntityType(row.entity_type)) continue;
    let payload: Record<string, unknown> | null = null;
    if (row.payload_json) {
      try {
        payload = JSON.parse(row.payload_json) as Record<string, unknown>;
      } catch {
        payload = null;
      }
    }
    const rec: SyncChangeRecord = {
      seq: Number(row.seq),
      entityType: row.entity_type,
      entityId: row.entity_id,
      op: row.op,
      payload,
      updatedAtMs: Number(row.updated_at_ms),
      deletedAtMs: row.deleted_at_ms === null ? null : Number(row.deleted_at_ms),
      originDeviceId: row.origin_device_id,
    };
    latestByEntity.set(`${rec.entityType}:${rec.entityId}`, rec);
  }

  const deduped = Array.from(latestByEntity.values()).sort((a, b) => a.seq - b.seq);
  const latestSeq =
    page.length > 0 ? Number(page[page.length - 1].seq) : await getLatestSeq(db);

  return {
    changes: deduped,
    latestSeq,
    hasMore,
    serverTimeMs: Date.now(),
  };
}

/**
 * Ensures dependency order during multi-entity pushes so storage_zone and recipe IDs remap
 * before inventory_item and meal_plan_entry foreign keys are rewritten.
 */
function entityOrderRank(t: SyncEntityType): number {
  switch (t) {
    case "storage_zone":
      return 0;
    case "cookware_item":
      return 1;
    case "recipe":
      return 2;
    case "user_profile":
      return 3;
    case "app_preferences":
      return 4;
    case "barcode_catalog":
      return 5;
    case "inventory_item":
      return 6;
    case "meal_plan_entry":
      return 7;
    case "consumable":
      return 8;
    case "ingredient_alias":
      return 9;
    case "activity_log":
      return 10;
  }
}

const D1_BATCH_CHUNK_SIZE = 100;

async function runStatementsInBatches(
  db: D1Database,
  statements: D1PreparedStatement[],
): Promise<void> {
  for (let i = 0; i < statements.length; i += D1_BATCH_CHUNK_SIZE) {
    const chunk = statements.slice(i, i + D1_BATCH_CHUNK_SIZE);
    await db.batch(chunk);
  }
}

export async function applyPushChanges(
  db: D1Database,
  req: SyncPushRequest,
  enableNaturalKeyMerge = true,
  forceOverwrite = false,
): Promise<SyncPushResponse> {
  const deviceId = (req.deviceId || "unknown").trim().slice(0, 64) || "unknown";
  const nowMs = Date.now();
  const validChanges = (req.changes ?? [])
    .filter((c) => c && isSyncEntityType(c.entityType) && typeof c.entityId === "string" && c.entityId.trim().length > 0)
    .sort((a, b) => entityOrderRank(a.entityType) - entityOrderRank(b.entityType));

  if (validChanges.length === 0) {
    return {
      acceptedCount: 0,
      skippedCount: 0,
      remappedIds: {},
      latestSeq: await getLatestSeq(db),
      serverTimeMs: Date.now(),
    };
  }

  // Load current household entity index in a single D1 round-trip instead of per-row SELECTs
  const existingRows = await db
    .prepare(
      `SELECT entity_type, entity_id, natural_key, payload_json, updated_at_ms, deleted_at_ms, origin_device_id, server_seq
       FROM sync_entities`,
    )
    .all<EntityRow>();

  const byId = new Map<string, EntityRow>();
  const byNatural = new Map<string, EntityRow>();
  for (const row of existingRows.results ?? []) {
    byId.set(`${row.entity_type}:${row.entity_id}`, row);
    if (row.natural_key && row.deleted_at_ms === null) {
      byNatural.set(`${row.entity_type}:${row.natural_key}`, row);
    }
  }

  let acceptedCount = 0;
  let skippedCount = 0;
  const remappedIds: Record<string, string> = {};
  const statements: D1PreparedStatement[] = [];

  for (const incoming of validChanges) {
    const rawId = incoming.entityId.trim();
    const incomingUpdatedMs = Math.max(0, Math.floor(Number(incoming.updatedAtMs) || nowMs));
    const naturalKey =
      incoming.op === "upsert" ? computeNaturalKey(incoming.entityType, incoming.payload) : null;

    let existing = byId.get(`${incoming.entityType}:${rawId}`);
    let canonicalId = rawId;

    if (!existing && enableNaturalKeyMerge && naturalKey) {
      const matchedNatural = byNatural.get(`${incoming.entityType}:${naturalKey}`);
      if (matchedNatural) {
        existing = matchedNatural;
        canonicalId = matchedNatural.entity_id;
        if (canonicalId !== rawId) {
          remappedIds[rawId] = canonicalId;
        }
      }
    }

    if (incoming.op === "delete") {
      const deletedAtMs = Math.max(
        incomingUpdatedMs,
        Math.floor(Number(incoming.deletedAtMs) || incomingUpdatedMs),
      );
      if (existing && !forceOverwrite) {
        const existingStamp = Math.max(
          Number(existing.updated_at_ms),
          Number(existing.deleted_at_ms ?? 0),
        );
        if (existing.deleted_at_ms !== null && existingStamp >= deletedAtMs) {
          skippedCount += 1;
          continue;
        }
        if (existing.deleted_at_ms === null && existingStamp > deletedAtMs) {
          skippedCount += 1;
          continue;
        }
      }

      statements.push(
        db
          .prepare(
            `INSERT INTO sync_changes (entity_type, entity_id, op, payload_json, updated_at_ms, deleted_at_ms, origin_device_id, created_at_ms)
             VALUES (?, ?, 'delete', NULL, ?, ?, ?, ?)`,
          )
          .bind(incoming.entityType, canonicalId, deletedAtMs, deletedAtMs, deviceId, nowMs),
        db
          .prepare(
            `INSERT INTO sync_entities (entity_type, entity_id, natural_key, payload_json, updated_at_ms, deleted_at_ms, origin_device_id, server_seq)
             VALUES (?, ?, NULL, '{}', ?, ?, ?, last_insert_rowid())
             ON CONFLICT (entity_type, entity_id) DO UPDATE SET
               natural_key = NULL,
               updated_at_ms = excluded.updated_at_ms,
               deleted_at_ms = excluded.deleted_at_ms,
               origin_device_id = excluded.origin_device_id,
               server_seq = excluded.server_seq`,
          )
          .bind(incoming.entityType, canonicalId, deletedAtMs, deletedAtMs, deviceId),
      );

      if (existing?.natural_key) {
        byNatural.delete(`${incoming.entityType}:${existing.natural_key}`);
      }
      byId.set(`${incoming.entityType}:${canonicalId}`, {
        entity_type: incoming.entityType,
        entity_id: canonicalId,
        natural_key: null,
        payload_json: "{}",
        updated_at_ms: deletedAtMs,
        deleted_at_ms: deletedAtMs,
        origin_device_id: deviceId,
        server_seq: 0,
      });

      acceptedCount += 1;
      continue;
    }

    // Upsert path
    if (!incoming.payload || typeof incoming.payload !== "object") {
      skippedCount += 1;
      continue;
    }

    const normalizedPayload = normalizePayloadIds(
      incoming.entityType,
      incoming.payload,
      canonicalId,
      remappedIds,
    );
    const payloadJson = JSON.stringify(normalizedPayload);

    if (existing && !forceOverwrite) {
      const existingStamp = Math.max(
        Number(existing.updated_at_ms),
        Number(existing.deleted_at_ms ?? 0),
      );
      if (existingStamp > incomingUpdatedMs) {
        skippedCount += 1;
        continue;
      }
      if (
        existingStamp === incomingUpdatedMs &&
        existing.deleted_at_ms === null &&
        existing.payload_json === payloadJson
      ) {
        skippedCount += 1;
        continue;
      }
    }

    statements.push(
      db
        .prepare(
          `INSERT INTO sync_changes (entity_type, entity_id, op, payload_json, updated_at_ms, deleted_at_ms, origin_device_id, created_at_ms)
           VALUES (?, ?, 'upsert', ?, ?, NULL, ?, ?)`,
        )
        .bind(incoming.entityType, canonicalId, payloadJson, incomingUpdatedMs, deviceId, nowMs),
      db
        .prepare(
          `INSERT INTO sync_entities (entity_type, entity_id, natural_key, payload_json, updated_at_ms, deleted_at_ms, origin_device_id, server_seq)
           VALUES (?, ?, ?, ?, ?, NULL, ?, last_insert_rowid())
           ON CONFLICT (entity_type, entity_id) DO UPDATE SET
             natural_key = excluded.natural_key,
             payload_json = excluded.payload_json,
             updated_at_ms = excluded.updated_at_ms,
             deleted_at_ms = NULL,
             origin_device_id = excluded.origin_device_id,
             server_seq = excluded.server_seq`,
        )
        .bind(
          incoming.entityType,
          canonicalId,
          naturalKey,
          payloadJson,
          incomingUpdatedMs,
          deviceId,
        ),
    );

    const updatedRow: EntityRow = {
      entity_type: incoming.entityType,
      entity_id: canonicalId,
      natural_key: naturalKey,
      payload_json: payloadJson,
      updated_at_ms: incomingUpdatedMs,
      deleted_at_ms: null,
      origin_device_id: deviceId,
      server_seq: 0,
    };
    byId.set(`${incoming.entityType}:${canonicalId}`, updatedRow);
    if (naturalKey) {
      byNatural.set(`${incoming.entityType}:${naturalKey}`, updatedRow);
    }

    acceptedCount += 1;
  }

  if (statements.length > 0) {
    await runStatementsInBatches(db, statements);
  }

  const latestSeq = await getLatestSeq(db);
  return {
    acceptedCount,
    skippedCount,
    remappedIds,
    latestSeq,
    serverTimeMs: Date.now(),
  };
}

export async function fetchAllActiveSnapshot(db: D1Database): Promise<SyncChangeRecord[]> {
  const rows = await db
    .prepare(
      `SELECT entity_type, entity_id, payload_json, updated_at_ms, deleted_at_ms, origin_device_id, server_seq
       FROM sync_entities
       WHERE deleted_at_ms IS NULL
       ORDER BY server_seq ASC`,
    )
    .all<EntityRow>();

  const out: SyncChangeRecord[] = [];
  for (const row of rows.results ?? []) {
    if (!isSyncEntityType(row.entity_type)) continue;
    let payload: Record<string, unknown> | null = null;
    try {
      payload = JSON.parse(row.payload_json) as Record<string, unknown>;
    } catch {
      payload = null;
    }
    out.push({
      seq: Number(row.server_seq),
      entityType: row.entity_type,
      entityId: row.entity_id,
      op: "upsert",
      payload,
      updatedAtMs: Number(row.updated_at_ms),
      deletedAtMs: null,
      originDeviceId: row.origin_device_id,
    });
  }
  return out;
}

export async function handleBootstrap(
  db: D1Database,
  req: SyncBootstrapRequest,
): Promise<SyncBootstrapResponse> {
  const mode: BootstrapMode =
    req.mode === "replace_cloud" || req.mode === "replace_local" ? req.mode : "merge";
  const deviceId = (req.deviceId || "unknown").trim().slice(0, 64) || "unknown";
  const nowMs = Date.now();
  let remappedIds: Record<string, string> = {};

  if (mode === "replace_cloud") {
    const activeRows = await db
      .prepare(
        `SELECT entity_type, entity_id, updated_at_ms FROM sync_entities WHERE deleted_at_ms IS NULL`,
      )
      .all<{ entity_type: string; entity_id: string; updated_at_ms: number }>();

    const incomingKeys = new Set(
      (req.changes ?? []).map((c) => `${c.entityType}:${c.entityId.trim()}`),
    );

    let maxExistingTs = nowMs;
    for (const row of activeRows.results ?? []) {
      const ts = Number(row.updated_at_ms) || 0;
      if (ts > maxExistingTs) maxExistingTs = ts;
    }
    const forceDeleteStamp = maxExistingTs + 1;
    const forceUpsertStamp = forceDeleteStamp + 1;

    const combined: SyncChangeInput[] = [];
    for (const row of activeRows.results ?? []) {
      if (!isSyncEntityType(row.entity_type)) continue;
      if (!incomingKeys.has(`${row.entity_type}:${row.entity_id}`)) {
        combined.push({
          entityType: row.entity_type,
          entityId: row.entity_id,
          op: "delete",
          updatedAtMs: forceDeleteStamp,
          deletedAtMs: forceDeleteStamp,
        });
      }
    }
    for (const c of req.changes ?? []) {
      if (c.op === "upsert") {
        combined.push({
          ...c,
          updatedAtMs: Math.max(forceUpsertStamp, Math.floor(Number(c.updatedAtMs) || forceUpsertStamp)),
        });
      }
    }
    if (combined.length > 0) {
      const pushRes = await applyPushChanges(db, { deviceId, changes: combined }, false, true);
      remappedIds = pushRes.remappedIds;
    }
  } else if (mode === "merge") {
    if ((req.changes ?? []).length > 0) {
      const pushRes = await applyPushChanges(db, { deviceId, changes: req.changes }, true);
      remappedIds = pushRes.remappedIds;
    }
  }

  const [entitiesRes, seqRes, mediaRes] = await db.batch([
    db.prepare(
      `SELECT entity_type, entity_id, payload_json, updated_at_ms, deleted_at_ms, origin_device_id, server_seq
       FROM sync_entities
       WHERE deleted_at_ms IS NULL
       ORDER BY server_seq ASC`,
    ),
    db.prepare(`SELECT COALESCE(MAX(seq), 0) AS latest FROM sync_changes`),
    db.prepare(
      `SELECT file_name, byte_size, sha256, updated_at_ms
       FROM media_blobs
       WHERE deleted_at_ms IS NULL`,
    ),
  ]);

  const entities: SyncChangeRecord[] = [];
  for (const row of (entitiesRes.results ?? []) as EntityRow[]) {
    if (!isSyncEntityType(row.entity_type)) continue;
    let payload: Record<string, unknown> | null = null;
    try {
      payload = JSON.parse(row.payload_json) as Record<string, unknown>;
    } catch {
      payload = null;
    }
    entities.push({
      seq: Number(row.server_seq),
      entityType: row.entity_type,
      entityId: row.entity_id,
      op: "upsert",
      payload,
      updatedAtMs: Number(row.updated_at_ms),
      deletedAtMs: null,
      originDeviceId: row.origin_device_id,
    });
  }

  const latestSeq = Number(((seqRes.results ?? [])[0] as { latest?: number } | undefined)?.latest ?? 0);
  const mediaFiles = ((mediaRes.results ?? []) as Array<{
    file_name: string;
    byte_size: number;
    sha256: string;
    updated_at_ms: number;
  }>).map((m) => ({
    fileName: m.file_name,
    byteSize: Number(m.byte_size),
    sha256: m.sha256,
    updatedAtMs: Number(m.updated_at_ms),
  }));

  return {
    mode,
    latestSeq,
    remappedIds,
    entities,
    mediaFiles,
    serverTimeMs: Date.now(),
  };
}

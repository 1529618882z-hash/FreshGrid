-- FreshGrid Unified Two-Way Sync Schema (Cloudflare D1 SQLite)
-- All 12 synced entity types share a unified entity store with LWW timestamps,
-- tombstones, natural-key metadata, and a monotonic server_seq change feed.

CREATE TABLE IF NOT EXISTS sync_entities (
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    natural_key TEXT,
    payload_json TEXT NOT NULL,
    updated_at_ms INTEGER NOT NULL,
    deleted_at_ms INTEGER,
    origin_device_id TEXT NOT NULL,
    server_seq INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (entity_type, entity_id)
);

CREATE INDEX IF NOT EXISTS idx_sync_entities_type_seq
    ON sync_entities (entity_type, server_seq);

CREATE INDEX IF NOT EXISTS idx_sync_entities_natural
    ON sync_entities (entity_type, natural_key)
    WHERE natural_key IS NOT NULL AND deleted_at_ms IS NULL;

CREATE TABLE IF NOT EXISTS sync_changes (
    seq INTEGER PRIMARY KEY AUTOINCREMENT,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    op TEXT NOT NULL CHECK (op IN ('upsert', 'delete')),
    payload_json TEXT,
    updated_at_ms INTEGER NOT NULL,
    deleted_at_ms INTEGER,
    origin_device_id TEXT NOT NULL,
    created_at_ms INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_sync_changes_seq
    ON sync_changes (seq);

CREATE TABLE IF NOT EXISTS media_blobs (
    file_name TEXT PRIMARY KEY,
    mime_type TEXT NOT NULL,
    byte_size INTEGER NOT NULL,
    sha256 TEXT NOT NULL,
    data BLOB NOT NULL,
    updated_at_ms INTEGER NOT NULL,
    deleted_at_ms INTEGER
);

CREATE TABLE IF NOT EXISTS service_configs (
    config_key TEXT PRIMARY KEY,
    encrypted_payload TEXT NOT NULL,
    public_summary_json TEXT NOT NULL,
    updated_at_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS sync_meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL,
    updated_at_ms INTEGER NOT NULL
);

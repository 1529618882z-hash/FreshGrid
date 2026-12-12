import { jsonResponse } from "./auth";
import { sha256Hex } from "./crypto";
import type { Env } from "./types";

const MAX_MEDIA_BYTES = 350 * 1024;
const SAFE_FILENAME_RE = /^[A-Za-z0-9._-]{4,120}$/;

function sanitizeFileName(raw: string): string | null {
  const trimmed = decodeURIComponent(raw).trim();
  if (!SAFE_FILENAME_RE.test(trimmed) || trimmed.includes("..")) {
    return null;
  }
  return trimmed;
}

export async function handleMediaGet(fileNameParam: string, env: Env): Promise<Response> {
  const fileName = sanitizeFileName(fileNameParam);
  if (!fileName) return jsonResponse({ error: "文件名格式无效" }, 400);

  const row = await env.DB.prepare(
    `SELECT mime_type, data, sha256, updated_at_ms
     FROM media_blobs
     WHERE file_name = ? AND deleted_at_ms IS NULL`,
  )
    .bind(fileName)
    .first<{
      mime_type: string;
      data: ArrayBuffer | number[] | Uint8Array;
      sha256: string;
      updated_at_ms: number;
    }>();

  if (!row) {
    return jsonResponse({ error: "图片不存在" }, 404);
  }

  let bodyBytes: Uint8Array;
  if (row.data instanceof Uint8Array) {
    bodyBytes = row.data;
  } else if (row.data instanceof ArrayBuffer) {
    bodyBytes = new Uint8Array(row.data);
  } else {
    bodyBytes = new Uint8Array(row.data);
  }

  return new Response(bodyBytes as unknown as BodyInit, {
    status: 200,
    headers: {
      "content-type": row.mime_type || "image/webp",
      "etag": `"${row.sha256}"`,
      "cache-control": "public, max-age=31536000, immutable",
    },
  });
}

export async function handleMediaPut(
  fileNameParam: string,
  request: Request,
  env: Env,
): Promise<Response> {
  const fileName = sanitizeFileName(fileNameParam);
  if (!fileName) return jsonResponse({ error: "文件名格式无效" }, 400);

  const mimeType =
    (request.headers.get("content-type") || "image/webp").split(";")[0].trim().toLowerCase();
  if (!mimeType.startsWith("image/")) {
    return jsonResponse({ error: "仅支持上传图片内容" }, 415);
  }

  const rawBuf = await request.arrayBuffer();
  const bytes = new Uint8Array(rawBuf);
  if (bytes.byteLength === 0) {
    return jsonResponse({ error: "图片内容为空" }, 400);
  }
  if (bytes.byteLength > MAX_MEDIA_BYTES) {
    return jsonResponse(
      { error: `图片超过单张上限 ${Math.round(MAX_MEDIA_BYTES / 1024)}KB，请压缩后上传` },
      413,
    );
  }

  const hash = await sha256Hex(bytes);
  const nowMs = Date.now();

  await env.DB.prepare(
    `INSERT INTO media_blobs (file_name, mime_type, byte_size, sha256, data, updated_at_ms, deleted_at_ms)
     VALUES (?, ?, ?, ?, ?, ?, NULL)
     ON CONFLICT (file_name) DO UPDATE SET
       mime_type = excluded.mime_type,
       byte_size = excluded.byte_size,
       sha256 = excluded.sha256,
       data = excluded.data,
       updated_at_ms = excluded.updated_at_ms,
       deleted_at_ms = NULL`,
  )
    .bind(fileName, mimeType, bytes.byteLength, hash, bytes, nowMs)
    .run();

  return jsonResponse({
    ok: true,
    fileName,
    mimeType,
    byteSize: bytes.byteLength,
    sha256: hash,
    updatedAtMs: nowMs,
  });
}

export async function handleMediaDelete(fileNameParam: string, env: Env): Promise<Response> {
  const fileName = sanitizeFileName(fileNameParam);
  if (!fileName) return jsonResponse({ error: "文件名格式无效" }, 400);

  const nowMs = Date.now();
  await env.DB.prepare(
    `UPDATE media_blobs SET deleted_at_ms = ?, updated_at_ms = ? WHERE file_name = ?`,
  )
    .bind(nowMs, nowMs, fileName)
    .run();

  return jsonResponse({ ok: true, fileName, deletedAtMs: nowMs });
}

export async function handleMediaList(env: Env): Promise<Response> {
  const rows = await env.DB.prepare(
    `SELECT file_name, mime_type, byte_size, sha256, updated_at_ms
     FROM media_blobs
     WHERE deleted_at_ms IS NULL
     ORDER BY updated_at_ms DESC`,
  ).all<{
    file_name: string;
    mime_type: string;
    byte_size: number;
    sha256: string;
    updated_at_ms: number;
  }>();

  return jsonResponse({
    files: (rows.results ?? []).map((r) => ({
      fileName: r.file_name,
      mimeType: r.mime_type,
      byteSize: Number(r.byte_size),
      sha256: r.sha256,
      updatedAtMs: Number(r.updated_at_ms),
    })),
  });
}

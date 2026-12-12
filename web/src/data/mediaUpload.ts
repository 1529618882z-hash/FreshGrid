import { makeId } from "../domain/types";
import { apiClient } from "./apiClient";

/**
 * Compresses any uploaded/pasted image down to <= 640px longest side and ~50-120KB WebP/JPEG
 * before storing in Cloudflare D1 media_blobs.
 */
export async function compressImageForCover(
  file: Blob,
  maxSide = 640,
  targetMaxBytes = 120 * 1024,
): Promise<{ blob: Blob; ext: "webp" | "jpg" }> {
  const bitmap = await createImageBitmap(file);
  const longest = Math.max(bitmap.width, bitmap.height);
  const scale = longest > maxSide ? maxSide / longest : 1;
  const width = Math.max(1, Math.round(bitmap.width * scale));
  const height = Math.max(1, Math.round(bitmap.height * scale));

  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("浏览器不支持图片压缩画布");
  ctx.drawImage(bitmap, 0, 0, width, height);
  bitmap.close();

  const tryEncode = (mime: string, quality: number) =>
    new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, mime, quality));

  let mime: "image/webp" | "image/jpeg" = "image/webp";
  let ext: "webp" | "jpg" = "webp";
  let blob = await tryEncode(mime, 0.8);
  if (!blob || blob.type !== "image/webp") {
    mime = "image/jpeg";
    ext = "jpg";
    blob = await tryEncode(mime, 0.8);
  }
  if (!blob) throw new Error("图片压缩失败");

  for (const q of [0.68, 0.55, 0.42]) {
    if (blob.size <= targetMaxBytes) break;
    const smaller = await tryEncode(mime, q);
    if (smaller) blob = smaller;
  }
  return { blob, ext };
}

export async function uploadCompressedCover(file: Blob): Promise<string> {
  const { blob, ext } = await compressImageForCover(file);
  const fileName = `${makeId()}.${ext}`;
  await apiClient.uploadMedia(fileName, blob);
  return fileName;
}

export async function fileToCompressedDataUrl(file: Blob, maxSide = 1280): Promise<string> {
  const { blob } = await compressImageForCover(file, maxSide, 360 * 1024);
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(new Error("读取图片失败"));
    reader.readAsDataURL(blob);
  });
}

export function mediaUrlForFileName(fileName: string | null | undefined): string | null {
  if (!fileName) return null;
  return `/api/media/${encodeURIComponent(fileName)}`;
}

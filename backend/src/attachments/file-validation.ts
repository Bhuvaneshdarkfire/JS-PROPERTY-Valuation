import FileType from 'file-type';
import { AttachmentCategory } from '../generated/prisma/enums';

export const MAX_UPLOAD_BYTES_DEFAULT = 15 * 1024 * 1024;
export const maxUploadBytes = () => (Number(process.env.MAX_UPLOAD_MB) || 15) * 1024 * 1024;

const IMAGE_MIME = ['image/jpeg', 'image/png', 'image/webp'] as const;
export const ALLOWED_UPLOAD_MIME = [...IMAGE_MIME, 'application/pdf'] as const;
const EXT: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'application/pdf': 'pdf' };

const PHOTO_CATEGORIES: AttachmentCategory[] = ['EXTERIOR_PHOTO', 'INTERIOR_PHOTO', 'SITE_PHOTO', 'DOCUMENT_PHOTO', 'DRAWING_EXPORT'];

export type FileCheck = { ok: true; mime: string; ext: string } | { ok: false; reason: string };

/**
 * Determines the real type from the file's magic bytes (never trusting the
 * client-declared MIME type or extension) and checks it suits the category.
 */
export async function checkUpload(buf: Buffer, category: AttachmentCategory): Promise<FileCheck> {
  if (!buf.length) return { ok: false, reason: 'File is empty' };
  if (buf.length > maxUploadBytes()) return { ok: false, reason: `File exceeds ${maxUploadBytes() / 1024 / 1024} MB` };
  const detected = await FileType.fromBuffer(buf);
  if (!detected || !(ALLOWED_UPLOAD_MIME as readonly string[]).includes(detected.mime))
    return { ok: false, reason: 'Unsupported file type. Allowed: JPEG, PNG, WebP images and PDF documents' };
  if (PHOTO_CATEGORIES.includes(category) && !(IMAGE_MIME as readonly string[]).includes(detected.mime))
    return { ok: false, reason: `Category ${category} requires an image` };
  if (detected.mime === 'application/pdf' && /\/(JavaScript|JS|Launch|EmbeddedFile)\b/.test(buf.toString('latin1')))
    return { ok: false, reason: 'PDF contains active content and was rejected' };
  return { ok: true, mime: detected.mime, ext: EXT[detected.mime] };
}

/** Keeps a display-safe original filename (no paths, control chars or quotes). */
export function safeOriginalName(name: string | undefined): string {
  const base = (name ?? 'file').split(/[\\/]/).pop()!;
  const cleaned = base.replace(/[\u0000-\u001f\u007f"<>|:*?]/g, '_').trim().slice(0, 150);
  return cleaned || 'file';
}

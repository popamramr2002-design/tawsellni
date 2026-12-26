'use client';

import type { SupabaseClient } from '@supabase/supabase-js';

export const MAX_UPLOAD_BYTES = 15 * 1024 * 1024;
export const ALLOWED_BUCKETS = ['service-images', 'vehicle-images', 'school-logos'] as const;
export type UploadBucket = (typeof ALLOWED_BUCKETS)[number];

/** Client-side mirror of the bucket rule: image/* only, 15 MB max. */
export function validateImage(file: File): string | null {
  if (!file.type.startsWith('image/')) return 'الملف ليس صورة. المسموح: PNG أو JPG أو WebP.';
  if (file.size > MAX_UPLOAD_BYTES) {
    const limit = MAX_UPLOAD_BYTES / 1024 / 1024;
    return `حجم الصورة ${(file.size / 1024 / 1024).toFixed(1)} ميجابايت — الحد الأقصى ${limit} ميجابايت.`;
  }
  return null;
}

const extOf = (file: File): string => {
  const fromName = file.name.split('.').pop()?.toLowerCase();
  if (fromName && /^[a-z0-9]{2,5}$/.test(fromName)) return fromName;
  if (file.type === 'image/png') return 'png';
  if (file.type === 'image/webp') return 'webp';
  return 'jpg';
};

/** Uploads to a public bucket and returns the public URL to store in the row. */
export async function uploadPublicImage(
  sb: SupabaseClient,
  bucket: UploadBucket,
  file: File,
  prefix = 'image',
): Promise<string> {
  const problem = validateImage(file);
  if (problem) throw new Error(problem);

  const path = `${prefix}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${extOf(file)}`;
  const { error } = await sb.storage.from(bucket).upload(path, file, {
    cacheControl: '3600',
    upsert: false,
    contentType: file.type,
  });
  if (error) throw new Error(`تعذّر رفع الصورة: ${error.message}`);

  const { data } = sb.storage.from(bucket).getPublicUrl(path);
  if (!data.publicUrl) throw new Error('تم الرفع لكن تعذّر بناء رابط الصورة.');
  return data.publicUrl;
}

/** Best-effort delete of a previously uploaded object (never blocks the save). */
export async function removePublicImage(
  sb: SupabaseClient,
  bucket: UploadBucket,
  url: string | null | undefined,
): Promise<void> {
  if (!url) return;
  const marker = `/storage/v1/object/public/${bucket}/`;
  const at = url.indexOf(marker);
  if (at < 0) return;
  const path = decodeURIComponent(url.slice(at + marker.length).split('?')[0]);
  if (!path) return;
  await sb.storage.from(bucket).remove([path]);
}

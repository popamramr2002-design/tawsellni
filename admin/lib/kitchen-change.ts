import { number } from '@/lib/format';

/**
 * The rules behind the change-request queue, out of the page module.
 *
 * Next's page type check refuses any export from a `page.tsx` that is not part
 * of its own contract, so the diff and the waited-for wording live here where
 * the page and its tests can both import them.
 */

export type Change = { key: string; label: string; from: unknown; to: unknown };

export type KitchenRow = {
  id: string;
  name: string | null;
  description: string | null;
  area: string | null;
  city: string | null;
  cover_url: string | null;
  cook_portrait_url: string | null;
  cook_name: string | null;
  min_order: number | null;
  prep_minutes: number | null;
  photo_urls: string[] | null;
};

export type PickupRow = { kitchen_id: string; street_address: string | null; lat: number | null; lng: number | null };

export type ChangeRequest = {
  id: string;
  kitchen_id: string;
  submitted_by: string;
  payload: Record<string, unknown>;
  status: string;
  created_at: string;
};

export const FIELD_LABELS: Record<string, string> = {
  name: 'اسم المطبخ',
  cook_name: 'اسمك',
  description: 'الوصف',
  area: 'المنطقة',
  city: 'المدينة',
  min_order: 'أقل طلب',
  prep_minutes: 'وقت التجهيز',
  street_address: 'عنوان الاستلام',
  lat: 'خط العرض',
  lng: 'خط الطول',
  cover_url: 'صورة الغلاف',
  photo_urls: 'صور الأكل',
  cook_portrait_url: 'صورتك',
};

const same = (left: unknown, right: unknown): boolean => {
  if (Array.isArray(left) || Array.isArray(right)) {
    return JSON.stringify(left ?? []) === JSON.stringify(right ?? []);
  }
  if (typeof left === 'number' || typeof right === 'number') {
    return Number(left ?? NaN) === Number(right ?? NaN);
  }
  const a = typeof left === 'string' ? left.trim() : left;
  const b = typeof right === 'string' ? right.trim() : right;
  return (a ?? null) === (b ?? null);
};

const currentValue = (key: string, kitchen: KitchenRow | null, pickup: PickupRow | null): unknown => {
  if (key === 'street_address') return pickup?.street_address ?? null;
  if (key === 'lat') return pickup?.lat ?? null;
  if (key === 'lng') return pickup?.lng ?? null;
  if (!kitchen) return null;
  return (kitchen as unknown as Record<string, unknown>)[key] ?? null;
};

/** Only what the request changes, so the one real edit is not lost in noise. */
export function diffOf(request: ChangeRequest, kitchen: KitchenRow | null, pickup: PickupRow | null): Change[] {
  return Object.keys(FIELD_LABELS)
    .filter((key) => Object.prototype.hasOwnProperty.call(request.payload, key))
    .map((key) => ({
      key,
      label: FIELD_LABELS[key],
      from: currentValue(key, kitchen, pickup),
      to: request.payload[key],
    }))
    .filter((change) => !same(change.from, change.to));
}

/** «من ٣ دقايق» — how long it has waited, in words rather than a timestamp. */
export function waitedFor(createdAt: string, now: number = Date.now()): string {
  const minutes = Math.max(0, Math.floor((now - new Date(createdAt).getTime()) / 60000));
  if (minutes < 1) return 'حالًا';
  if (minutes === 1) return 'من دقيقة';
  if (minutes === 2) return 'من دقيقتين';
  if (minutes < 60) return `من ${number(minutes)} دقايق`;
  const hours = Math.floor(minutes / 60);
  if (hours === 1) return 'من ساعة';
  if (hours === 2) return 'من ساعتين';
  if (hours < 24) return `من ${number(hours)} ساعات`;
  const days = Math.floor(hours / 24);
  if (days === 1) return 'من يوم';
  if (days === 2) return 'من يومين';
  return `من ${number(days)} أيام`;
}

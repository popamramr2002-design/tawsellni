'use client';

import { useCallback, useMemo, useState } from 'react';

import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  Modal,
  PageHeader,
  SkeletonTable,
} from '@/components/kit';
import { useToast } from '@/components/toast';
import { dateTime, number } from '@/lib/format';
import { getSupabase } from '@/lib/supabase';
import { useAsync } from '@/lib/use-async';

/**
 * Her store edits, waiting for a decision.
 *
 * A cook never writes `kitchens` directly: every edit is a request, and this is
 * where it is judged. The page exists because the table and its functions went
 * live before anything read them, so a request landed where nobody could see it.
 *
 * The heart of the page is the diff: current value beside proposed value, and
 * only the fields the request actually touches. A wall of identical values is
 * how the one real change gets missed.
 */

type ChangeRequest = {
  id: string;
  kitchen_id: string;
  submitted_by: string;
  payload: Record<string, unknown>;
  status: string;
  created_at: string;
};

type KitchenRow = {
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

type PickupRow = { kitchen_id: string; street_address: string | null; lat: number | null; lng: number | null };
type Person = { id: string; name: string | null; phone: string | null };

type QueueItem = {
  request: ChangeRequest;
  kitchen: KitchenRow | null;
  pickup: PickupRow | null;
  submitter: Person | null;
  changes: Change[];
};

type Change = { key: string; label: string; from: unknown; to: unknown };

/** The allow-list, in the order a cook thinks of her store. */
const FIELD_LABELS: Record<string, string> = {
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

const IMAGE_KEYS = new Set(['cover_url', 'cook_portrait_url', 'photo_urls']);

/** Every refusal the functions can return, in the words the operator reads. */
const RPC_ERRORS: Record<string, string> = {
  unauthorized: 'مش مسموح لك بالإجراء ده.',
  request_not_found: 'الطلب مش موجود — يمكن حد تاني راجعه.',
  not_pending: 'الطلب ده اتراجع خلاص، مش مستني.',
  missing_street_address: 'أول تعديل لعنوان الاستلام لازم يكون فيه اسم الشارع.',
  unknown_key: 'الطلب فيه حقل مش مسموح بيه.',
  empty_payload: 'الطلب فاضي، مفيش حاجة تتطبق.',
  invalid_payload: 'الطلب مش مظبوط.',
  pending_exists: 'فيه طلب تاني مستني لنفس المطبخ.',
};

const rpcMessage = (error: unknown): string => {
  const code = typeof error === 'string' ? error : '';
  if (code && RPC_ERRORS[code]) return RPC_ERRORS[code];
  if (code) return `الخادم رفض الطلب (${code}).`;
  return 'تعذّر تنفيذ الطلب. جرّب تاني.';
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

const showValue = (key: string, value: unknown): string => {
  if (value == null || value === '') return '— فاضي —';
  if (Array.isArray(value)) return `${number(value.length)} صورة`;
  return String(value);
};

function Value({ fieldKey, value }: { fieldKey: string; value: unknown }) {
  if (IMAGE_KEYS.has(fieldKey)) {
    const urls = Array.isArray(value) ? value.map(String) : value ? [String(value)] : [];
    if (urls.length === 0) return <span style={{ color: 'var(--muted)' }}>— فاضي —</span>;
    return (
      <span className="thumbs">
        {urls.slice(0, 6).map((url) => (
          // A plain img: these are already-uploaded public URLs and the panel
          // ships as a static export, so next/image's loader buys nothing.
          // eslint-disable-next-line @next/next/no-img-element
          <img key={url} src={url} alt="" width={44} height={44} className="thumb" />
        ))}
      </span>
    );
  }
  return <span>{showValue(fieldKey, value)}</span>;
}

async function loadQueue(): Promise<QueueItem[]> {
  const sb = getSupabase();
  if (!sb) throw new Error('الإعدادات ناقصة: مش متصل بقاعدة البيانات.');

  const { data: rows, error } = await sb
    .from('kitchen_change_requests')
    .select('id, kitchen_id, submitted_by, payload, status, created_at')
    .eq('status', 'pending')
    .order('created_at', { ascending: false });
  if (error) throw new Error(error.message);

  const requests = (rows ?? []) as ChangeRequest[];
  if (requests.length === 0) return [];

  const kitchenIds = Array.from(new Set(requests.map((r) => r.kitchen_id)));
  const personIds = Array.from(new Set(requests.map((r) => r.submitted_by)));

  const [kitchens, pickups, people] = await Promise.all([
    sb
      .from('kitchens')
      .select('id, name, description, area, city, cover_url, cook_portrait_url, cook_name, min_order, prep_minutes, photo_urls')
      .in('id', kitchenIds),
    sb.from('kitchen_pickup').select('kitchen_id, street_address, lat, lng').in('kitchen_id', kitchenIds),
    sb.from('users').select('id, name, phone').in('id', personIds),
  ]);

  const kitchenById = new Map<string, KitchenRow>(
    ((kitchens.data ?? []) as KitchenRow[]).map((row) => [row.id, row]),
  );
  const pickupById = new Map<string, PickupRow>(
    ((pickups.data ?? []) as PickupRow[]).map((row) => [row.kitchen_id, row]),
  );
  const personById = new Map<string, Person>(((people.data ?? []) as Person[]).map((row) => [row.id, row]));

  return requests.map((request) => {
    const kitchen = kitchenById.get(request.kitchen_id) ?? null;
    const pickup = pickupById.get(request.kitchen_id) ?? null;
    return {
      request,
      kitchen,
      pickup,
      submitter: personById.get(request.submitted_by) ?? null,
      changes: diffOf(request, kitchen, pickup),
    };
  });
}

export default function KitchenChangeRequestsPage() {
  const toast = useToast();
  const queue = useAsync<QueueItem[]>(loadQueue);
  const [busy, setBusy] = useState<string | null>(null);
  const [rejecting, setRejecting] = useState<QueueItem | null>(null);
  const [note, setNote] = useState('');
  const [noteError, setNoteError] = useState<string | null>(null);

  const items = queue.data ?? [];
  const pendingCount = items.length;
  const meta = useMemo(
    () => (queue.loading ? 'بنقرأ الطلبات…' : pendingCount === 0 ? 'مفيش طلبات مستنية' : `${number(pendingCount)} طلب مستني`),
    [queue.loading, pendingCount],
  );

  const drop = useCallback(
    (id: string) => {
      queue.setData((queue.data ?? []).filter((item) => item.request.id !== id));
    },
    [queue],
  );

  const decide = useCallback(
    async (item: QueueItem, action: 'approve' | 'reject', text: string | null) => {
      const sb = getSupabase();
      if (!sb) {
        toast.error('الإعدادات ناقصة: مش متصل بقاعدة البيانات.');
        return;
      }
      setBusy(item.request.id);
      try {
        const name = action === 'approve' ? 'approve_kitchen_change' : 'reject_kitchen_change';
        const { data, error } = await sb.rpc(name, { p_request_id: item.request.id, p_note: text });
        if (error) {
          toast.error(error.message);
          return;
        }
        const payload = (data ?? {}) as { error?: string; ok?: boolean };
        if (payload.error) {
          toast.error(rpcMessage(payload.error));
          // A request that is no longer pending must leave the queue: the row is
          // stale, and leaving it invites a second tap on a decided request.
          if (payload.error === 'not_pending' || payload.error === 'request_not_found') drop(item.request.id);
          return;
        }
        drop(item.request.id);
        toast.success(
          action === 'approve'
            ? `تم اعتماد تعديلات «${item.kitchen?.name ?? 'المطبخ'}» وتطبيقها على المتجر.`
            : `تم رفض الطلب، وملاحظتك وصلت لـ«${item.kitchen?.name ?? 'المطبخ'}».`,
        );
      } catch (err) {
        toast.error(err instanceof Error ? err.message : 'تعذّر تنفيذ الطلب. جرّب تاني.');
      } finally {
        setBusy(null);
      }
    },
    [drop, toast],
  );

  const openReject = (item: QueueItem) => {
    setRejecting(item);
    setNote('');
    setNoteError(null);
  };

  const submitReject = async () => {
    if (!rejecting) return;
    if (note.trim().length === 0) {
      // The note is what the cook reads. An empty one is a rejection with no
      // reason, which is how a cook ends up asking the same question twice.
      setNoteError('لازم تكتب سبب الرفض — ده اللي المطبخ هيقرأه.');
      return;
    }
    await decide(rejecting, 'reject', note.trim());
    setRejecting(null);
  };

  return (
    <div style={{ display: 'grid', gap: 12 }}>
      <PageHeader
        title="تعديلات المطابخ"
        subtitle="كل تعديل بتطلبه صاحبة المطبخ بيتعرض هنا قبل ما يوصل للمتجر."
        meta={meta}
      />

      {queue.loading ? (
        <SkeletonTable rows={3} cols={3} />
      ) : queue.error ? (
        <ErrorState message={queue.error} onRetry={queue.reload} />
      ) : items.length === 0 ? (
        <EmptyState
          title="مفيش تعديلات مستنية"
          message="كل طلبات المطابخ اتراجعت. أول ما صاحبة مطبخ تبعت تعديل هيظهر هنا."
          icon="✅"
        />
      ) : (
        <div style={{ display: 'grid', gap: 12 }}>
          {items.map((item) => (
            <div key={item.request.id} className="decision-card">
              <div className="decision-head">
                <div className="decision-who">
                  <div className="decision-name">{item.kitchen?.name ?? 'مطبخ محذوف'}</div>
                  <div className="decision-meta">
                    {item.submitter?.name ?? 'مستخدم محذوف'}
                    {item.submitter?.phone ? (
                      <>
                        {' · '}
                        <span className="num">{item.submitter.phone}</span>
                      </>
                    ) : null}
                  </div>
                  <div className="decision-meta">
                    <Badge tone="warn">{waitedFor(item.request.created_at)}</Badge>
                    <span>{dateTime(item.request.created_at)}</span>
                  </div>
                </div>
              </div>

              {item.changes.length === 0 ? (
                <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)' }}>
                  الطلب مش بيغيّر أي حقل معروف.
                </p>
              ) : (
                <ul className="change-list">
                  {item.changes.map((change) => (
                    <li key={change.key} className="change-row">
                      <span className="change-label">{change.label}</span>
                      <span className="change-from">
                        <Value fieldKey={change.key} value={change.from} />
                      </span>
                      <span className="change-arrow" aria-hidden>
                        ←
                      </span>
                      <span className="change-to">
                        <Value fieldKey={change.key} value={change.to} />
                      </span>
                    </li>
                  ))}
                </ul>
              )}

              <div className="decision-actions">
                <button
                  type="button"
                  disabled={busy === item.request.id}
                  onClick={() => void decide(item, 'approve', null)}
                >
                  {busy === item.request.id ? 'جارٍ…' : 'اعتماد وتطبيق'}
                </button>
                <button
                  type="button"
                  className="ghost"
                  disabled={busy === item.request.id}
                  onClick={() => openReject(item)}
                >
                  رفض
                </button>
              </div>
            </div>
          ))}
        </div>
      )}

      <Modal
        open={rejecting !== null}
        title="رفض التعديل"
        subtitle={rejecting?.kitchen?.name ?? undefined}
        onClose={() => setRejecting(null)}
        footer={
          <>
            <button type="button" className="ghost" onClick={() => setRejecting(null)}>
              إلغاء
            </button>
            <button type="button" onClick={() => void submitReject()}>
              ارفض وابعت الملاحظة
            </button>
          </>
        }
      >
        <Field
          label="سبب الرفض"
          hint="المطبخ هيقرأ الكلام ده زي ما هو، فقولها تعمل إيه."
          error={noteError ?? undefined}
        >
          <textarea
            className="input"
            rows={4}
            value={note}
            aria-label="سبب الرفض"
            onChange={(event) => {
              setNote(event.target.value);
              if (noteError) setNoteError(null);
            }}
          />
        </Field>
      </Modal>
    </div>
  );
}

'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { loadVehicleTypes } from '@/lib/catalogue';
import { Badge, Empty, Notice, PageHead, Stat, date } from '@/components/ui';

type Vehicle = {
  id: string;
  captain_id: string;
  type: string | null;
  brand: string | null;
  model: string | null;
  plate: string | null;
  color: string | null;
  year: number | null;
  verified: boolean;
  reject_reason: string | null;
  is_active: boolean;
  photo_front_url: string | null;
  photo_back_url: string | null;
  photo_plate_url: string | null;
  created_at: string;
};

type Captain = { id: string; name: string | null; phone: string | null };

type Row = Vehicle & { captain: Captain | null };

type Filter = 'pending' | 'rejected' | 'approved' | 'all';

// A class is named by its row. The map that used to live here carried «كيوت»
// for a class the owner deleted, so a record of that type printed a name that
// no longer exists anywhere.

export default function VehicleReviewPage() {
  const [rows, setRows] = useState<Row[]>([]);
  const [classNames, setClassNames] = useState<Record<string, string>>({});
  // One read of the class rows: a record's type is a key, its name is data.
  useEffect(() => {
    let live = true;
    loadVehicleTypes()
      .then((list) => {
        if (live) setClassNames(Object.fromEntries(list.map((row) => [row.key, row.name_ar])));
      })
      .catch(() => {
        // A failed read prints the key; it never invents a name.
      });
    return () => {
      live = false;
    };
  }, []);
  const classNameOf = (key: string | null | undefined) => (key ? classNames[key] ?? key : 'مركبة');
  const [photos, setPhotos] = useState<Record<string, string>>({});
  const [filter, setFilter] = useState<Filter>('pending');
  const [loading, setLoading] = useState(true);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const { data, error } = await sb
      .from('vehicles')
      .select(
        'id, captain_id, type, brand, model, plate, color, year, verified, reject_reason, is_active, photo_front_url, photo_back_url, photo_plate_url, created_at',
      )
      .order('created_at', { ascending: false });
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تحميل المركبات: ${error.message}` });
      setLoading(false);
      return;
    }
    const vehicles = (data ?? []) as Vehicle[];
    const ids = Array.from(new Set(vehicles.map((v) => v.captain_id)));
    let captains: Captain[] = [];
    if (ids.length > 0) {
      const users = await sb.from('users').select('id, name, phone').in('id', ids);
      captains = (users.data ?? []) as Captain[];
    }
    const byId = new Map(captains.map((captain) => [captain.id, captain]));
    setRows(vehicles.map((vehicle) => ({ ...vehicle, captain: byId.get(vehicle.captain_id) ?? null })));

    const signed: Record<string, string> = {};
    for (const vehicle of vehicles) {
      for (const path of [vehicle.photo_front_url, vehicle.photo_back_url, vehicle.photo_plate_url]) {
        if (!path) continue;
        if (signed[path]) continue;
        const { data: url } = await sb.storage.from('documents').createSignedUrl(path, 3600);
        if (url?.signedUrl) signed[path] = url.signedUrl;
      }
    }
    setPhotos(signed);
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const counts = useMemo(
    () => ({
      pending: rows.filter((vehicle) => !vehicle.verified && !vehicle.reject_reason).length,
      rejected: rows.filter((vehicle) => !vehicle.verified && vehicle.reject_reason).length,
      approved: rows.filter((vehicle) => vehicle.verified).length,
      all: rows.length,
    }),
    [rows],
  );

  const visible = useMemo(
    () =>
      rows.filter((vehicle) => {
        if (filter === 'all') return true;
        if (filter === 'approved') return vehicle.verified;
        if (filter === 'rejected') return !vehicle.verified && Boolean(vehicle.reject_reason);
        return !vehicle.verified && !vehicle.reject_reason;
      }),
    [filter, rows],
  );

  const review = async (vehicle: Row, approved: boolean) => {
    const reason = approved
      ? null
      : window.prompt('سبب رفض المركبة (يظهر للكابتن):', 'صورة أو بيانات المركبة غير واضحة');
    if (!approved && reason === null) return;
    const sb = getSupabase();
    if (!sb) return;
    setBusyId(vehicle.id);
    const { error } = await sb
      .from('vehicles')
      .update({
        verified: approved,
        reject_reason: approved ? null : reason,
        is_active: approved ? vehicle.is_active : false,
        updated_at: new Date().toISOString(),
      })
      .eq('id', vehicle.id);
    setBusyId(null);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تحديث المركبة: ${error.message}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text: approved
        ? `تم اعتماد مركبة ${vehicle.brand ?? ''} ${vehicle.model ?? ''} — ${vehicle.captain?.name ?? 'كابتن'}`
        : `تم رفض المركبة وإبلاغ الكابتن بالسبب.`,
    });
    void load();
  };

  return (
    <>
      <PageHead
        title="مراجعة مركبات الكباتن"
        subtitle="كل مركبة يرسلها كابتن التوصيل أو المندوب تظهر هنا للمراجعة: البيانات والصور، ثم اعتماد أو رفض مع سبب واضح."
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      <div className="grid stats">
        <Stat label="بانتظار المراجعة" value={loading ? '…' : counts.pending} />
        <Stat label="مرفوضة" value={loading ? '…' : counts.rejected} />
        <Stat label="معتمدة" value={loading ? '…' : counts.approved} />
        <Stat label="كل المركبات" value={loading ? '…' : counts.all} />
      </div>

      <div className="row" style={{ marginTop: 14, marginBottom: 12, flexWrap: 'wrap' }}>
        <select value={filter} onChange={(e) => setFilter(e.target.value as Filter)} style={{ maxWidth: 220 }}>
          <option value="pending">بانتظار المراجعة</option>
          <option value="rejected">مرفوضة</option>
          <option value="approved">معتمدة</option>
          <option value="all">الكل</option>
        </select>
        <div className="spacer" />
        <button className="ghost" onClick={() => void load()}>
          تحديث
        </button>
      </div>

      {loading ? (
        <Empty>جارٍ تحميل المركبات…</Empty>
      ) : visible.length === 0 ? (
        <Empty>لا توجد مركبات بهذه الحالة.</Empty>
      ) : (
        <div style={{ display: 'grid', gap: 12 }}>
          {visible.map((vehicle) => {
            const pending = !vehicle.verified && !vehicle.reject_reason;
            const photoPaths = [
              ['أمامية', vehicle.photo_front_url],
              ['خلفية', vehicle.photo_back_url],
              ['اللوحة', vehicle.photo_plate_url],
            ] as const;
            return (
              <div key={vehicle.id} className="card">
                <div className="row" style={{ alignItems: 'flex-start', flexWrap: 'wrap', gap: 12 }}>
                  <div style={{ flex: 1, minWidth: 240 }}>
                    <div style={{ fontWeight: 700 }}>
                      {vehicle.captain?.name ?? 'كابتن'} — {classNameOf(vehicle.type)}
                    </div>
                    <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', marginTop: 4 }}>
                      {vehicle.brand ?? ''} {vehicle.model ?? ''} • {vehicle.plate ?? 'بدون لوحة'} •{' '}
                      {vehicle.color ?? 'بدون لون'} • {vehicle.year ?? '—'}
                    </div>
                    <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
                      <span dir="ltr">{vehicle.captain?.phone ?? ''}</span> • أُرسلت {date(vehicle.created_at)}
                    </div>
                    <div style={{ marginTop: 6, display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                      <Badge tone={vehicle.verified ? 'ok' : pending ? 'warn' : 'danger'}>
                        {vehicle.verified ? 'معتمدة' : pending ? 'بانتظار المراجعة' : 'مرفوضة'}
                      </Badge>
                      {vehicle.is_active ? <Badge tone="ok">نشطة للعمل</Badge> : null}
                    </div>
                    {vehicle.reject_reason ? (
                      <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--danger, var(--danger))', marginTop: 6 }}>
                        سبب الرفض: {vehicle.reject_reason}
                      </div>
                    ) : null}
                    <div style={{ display: 'flex', gap: 8, marginTop: 8, flexWrap: 'wrap' }}>
                      {photoPaths.map(([label, path]) =>
                        path && photos[path] ? (
                          <a key={label} href={photos[path]} target="_blank" rel="noreferrer">
                            {/* eslint-disable-next-line @next/next/no-img-element */}
                            <img
                              src={photos[path]}
                              alt={`صورة ${label}`}
                              style={{ width: 92, height: 68, objectFit: 'cover', borderRadius: 8 }}
                            />
                          </a>
                        ) : (
                          <span key={label} style={{ fontSize: 'var(--fs-2xs)', color: 'var(--muted)' }}>
                            صورة {label}: غير مرفوعة
                          </span>
                        ),
                      )}
                    </div>
                  </div>
                  <div className="row" style={{ gap: 6, flexWrap: 'wrap', justifyContent: 'flex-end' }}>
                    {!vehicle.verified ? (
                      <button disabled={busyId === vehicle.id} onClick={() => void review(vehicle, true)}>
                        اعتماد المركبة
                      </button>
                    ) : null}
                    {!vehicle.verified && pending ? (
                      <button
                        className="ghost"
                        disabled={busyId === vehicle.id}
                        onClick={() => void review(vehicle, false)}
                      >
                        رفض
                      </button>
                    ) : null}
                    {vehicle.verified ? (
                      <button
                        className="ghost"
                        disabled={busyId === vehicle.id}
                        onClick={() => void review(vehicle, false)}
                      >
                        إلغاء الاعتماد
                      </button>
                    ) : null}
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      )}
    </>
  );
}

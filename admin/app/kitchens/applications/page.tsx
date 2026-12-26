'use client';

import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import { Suspense, useCallback, useEffect, useState } from 'react';

import { Badge, EmptyState, ErrorState, PageHeader, Panel, SkeletonTable } from '@/components/kit';
import { PhotoOriginal } from '@/components/photo-original';
import { dateTime } from '@/lib/format';
import { useAsync } from '@/lib/use-async';
import { getSupabase } from '@/lib/supabase';

/**
 * One application, everything she submitted, in one place.
 *
 * It exists because the operator was approving kitchens from a list that showed
 * a name and a phone, and then typing her street address himself — data she owns
 * and he cannot know. Her address and her pin come from this page now, and the
 * approval refuses without them.
 *
 * The map is one OpenStreetMap tile centred on the pin: no key, no library, and
 * it is enough to see which side of the street she is on. The link opens the
 * same point in a full map for anything finer.
 */

type Application = {
  id: string;
  full_name: string;
  phone: string;
  area: string;
  city: string;
  cooks: string;
  photo_urls: string[] | null;
  street_address: string | null;
  lat: number | null;
  lng: number | null;
  status: string;
  admin_note: string | null;
  created_at: string;
};

/** The OSM tile containing a point, at zoom 16 — a few hundred metres across. */
function tileFor(lat: number, lng: number, zoom = 16): { url: string; x: number; y: number } {
  const n = 2 ** zoom;
  const x = Math.floor(((lng + 180) / 360) * n);
  const rad = (lat * Math.PI) / 180;
  const y = Math.floor(
    ((1 - Math.log(Math.tan(rad) + 1 / Math.cos(rad)) / Math.PI) / 2) * n,
  );
  return { url: `https://tile.openstreetmap.org/${zoom}/${x}/${y}.png`, x, y };
}

export default function KitchenApplicationPage() {
  return (
    <Suspense fallback={<SkeletonTable rows={4} cols={2} />}>
      <ApplicationView />
    </Suspense>
  );
}

/**
 * The id comes from the query string, not from a path segment: the panel is a
 * static export on Pages, and a static export cannot prerender a route whose
 * segment it does not know at build time. `applications?id=<uuid>` is the same
 * page with nothing to prerender.
 */
function ApplicationView() {
  const search = useSearchParams();
  const id = search?.get('id') ?? '';
  const [reloadKey, setReloadKey] = useState(0);
  void setReloadKey;

  const load = useCallback(async () => {
    // No id is a page the sidebar can reach on its own, and it is not an error:
    // it is the list. Querying with an empty string asked Postgres for
    // `id = ''` and got «invalid input syntax for type uuid», which the operator
    // read as a broken panel.
    if (!id) return null;
    const sb = getSupabase();
    if (!sb) throw new Error('مفيش اتصال بقاعدة البيانات.');
    const { data, error } = await sb
      .from('kitchen_applications')
      .select(
        'id, full_name, phone, area, city, cooks, photo_urls, street_address, lat, lng, status, admin_note, created_at',
      )
      .eq('id', id)
      .maybeSingle();
    if (error) throw new Error(error.message);
    return (data ?? null) as Application | null;
  }, [id]);

  const state = useAsync(load, [id, reloadKey]);

  const loadList = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) throw new Error('مفيش اتصال بقاعدة البيانات.');
    const { data, error } = await sb
      .from('kitchen_applications')
      .select('id, full_name, phone, area, city, cooks, photo_urls, street_address, lat, lng, status, admin_note, created_at')
      .order('created_at', { ascending: false })
      .limit(200);
    if (error) throw new Error(error.message);
    return (data ?? []) as Application[];
  }, []);

  const list = useAsync(loadList, [reloadKey]);

  const missingPoint = (a: Application) => a.lat == null || a.lng == null;
  const missingAddress = (a: Application) => !a.street_address?.trim();

  return (
    <>
      <PageHeader
        title="طلب فتح مطبخ"
        subtitle="كل اللي بعتته، في صفحة واحدة — والعنوان والنقطة بتاعتها هي اللي بتوصل الكابتن."
        actions={
          <Link href="/kitchens" className="btn btn-ghost">
            رجوع للمطابخ
          </Link>
        }
      />

      {!id ? (
        <Panel title="طلبات المطابخ">
          <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', marginBottom: 10 }}>
            اختار طلب تشوف عنوان صاحبة المطبخ ودبوسها على الخريطة.
          </p>
          {list.loading ? <SkeletonTable rows={5} cols={4} /> : null}
          {list.error ? <ErrorState message={list.error} onRetry={() => list.reload()} /> : null}
          {!list.loading && !list.error && (list.data ?? []).length === 0 ? (
            <EmptyState title="مفيش طلبات" message="أول ما حد يبعت طلب فتح مطبخ، هيظهر هنا." />
          ) : null}
          {(list.data ?? []).length > 0 ? (
            <table className="table">
              <thead>
                <tr>
                  <th>الاسم</th>
                  <th>الرقم</th>
                  <th>المنطقة</th>
                  <th>الحالة</th>
                  <th>الوقت</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {(list.data ?? []).map((application) => (
                  <tr key={application.id}>
                    <td>{application.full_name}</td>
                    <td>{application.phone}</td>
                    <td>{application.area}</td>
                    <td>
                      <Badge
                        tone={
                          application.status === 'pending'
                            ? 'warn'
                            : application.status === 'approved'
                              ? 'ok'
                              : 'danger'
                        }
                      >
                        {application.status === 'pending'
                          ? 'قيد المراجعة'
                          : application.status === 'approved'
                            ? 'مقبول'
                            : 'مرفوض'}
                      </Badge>
                    </td>
                    <td style={{ whiteSpace: 'nowrap' }}>
                      <time dateTime={application.created_at}>{dateTime(application.created_at)}</time>
                    </td>
                    <td>
                      <Link
                        className="btn-link"
                        href={`/kitchens/applications?id=${application.id}`}
                      >
                        افتح الطلب
                      </Link>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : null}
        </Panel>
      ) : null}

      {id ? (
      <Panel>
        {state.loading ? <SkeletonTable rows={4} /> : null}
        {state.error ? (
          <ErrorState message={state.error} onRetry={() => state.reload()} />
        ) : null}
        {!state.loading && !state.error && !state.data ? (
          <EmptyState title="الطلب مش موجود" message="يمكن اللينك قديم أو الطلب اتشال." />
        ) : null}

        {state.data ? (
          <div style={{ display: 'grid', gap: 16 }}>
            <div style={{ display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap' }}>
              <strong style={{ fontSize: 'var(--fs-lg)' }}>{state.data.full_name}</strong>
              <Badge tone={state.data.status === 'pending' ? 'warn' : 'ok'}>
                {state.data.status === 'pending' ? 'قيد المراجعة' : state.data.status === 'approved' ? 'مقبول' : 'مرفوض'}
              </Badge>
              {missingAddress(state.data) || missingPoint(state.data) ? (
                <Badge tone="danger">ناقص عنوان أو مكان</Badge>
              ) : null}
            </div>

            <dl style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: 12 }}>
              <div>
                <dt style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>واتساب</dt>
                <dd dir="ltr" style={{ margin: 0 }}>{state.data.phone}</dd>
              </div>
              <div>
                <dt style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>المنطقة</dt>
                <dd style={{ margin: 0 }}>{state.data.area} — {state.data.city}</dd>
              </div>
              <div>
                <dt style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>بتطبخ إيه</dt>
                <dd style={{ margin: 0 }}>{state.data.cooks}</dd>
              </div>
              <div>
                <dt style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>العنوان (لك وللكابتن بس)</dt>
                <dd style={{ margin: 0 }}>
                  {missingAddress(state.data) ? (
                    <span style={{ color: 'var(--danger, #b3261e)' }}>مفيش عنوان — الطلب مش هينفع يتقبل</span>
                  ) : (
                    state.data.street_address
                  )}
                </dd>
              </div>
            </dl>

            <div>
              <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', marginBottom: 6 }}>
                مكان المطبخ على الخريطة
              </p>
              {missingPoint(state.data) ? (
                <p style={{ color: 'var(--danger, #b3261e)', fontSize: 'var(--fs-sm)' }}>
                  مفيش نقطة على الخريطة — الطلب مش هينفع يتقبل.
                </p>
              ) : (
                <div>
                  <img
                    src={tileFor(state.data.lat!, state.data.lng!).url}
                    alt="خريطة مكان المطبخ"
                    width={320}
                    height={320}
                    style={{ borderRadius: 12, border: '1px solid var(--border, #ddd)' }}
                  />
                  <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', marginTop: 6 }}>
                    <span dir="ltr">
                      {state.data.lat!.toFixed(5)} , {state.data.lng!.toFixed(5)}
                    </span>{' '}
                    —{' '}
                    <a
                      href={`https://www.google.com/maps?q=${state.data.lat},${state.data.lng}`}
                      target="_blank"
                      rel="noreferrer"
                    >
                      افتح في خريطة كاملة
                    </a>
                  </p>
                  <p style={{ fontSize: 'var(--fs-2xs)', color: 'var(--muted)' }}>© OpenStreetMap contributors</p>
                </div>
              )}
            </div>

            <div>
              <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', marginBottom: 6 }}>صورها</p>
              {(state.data.photo_urls ?? []).length === 0 ? (
                <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)' }}>مفيش صور مرفوعة.</p>
              ) : (
                <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                  {(state.data.photo_urls ?? []).map((url) => (
                    <div key={url} style={{ width: 160 }}>
                      {/* eslint-disable-next-line @next/next/no-img-element */}
                      <img
                        src={url}
                        alt="صورة من أكلها"
                        width={160}
                        height={160}
                        style={{ objectFit: 'cover', borderRadius: 12 }}
                      />
                      <PhotoOriginal publicUrl={url} />
                    </div>
                  ))}
                </div>
              )}
            </div>

            <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
              القبول من صفحة المطابخ: بياخد العنوان والنقطة من الطلب، ومش بيقبل طلب ناقص.
            </p>
          </div>
        ) : null}
      </Panel>
      ) : null}
    </>
  );
}

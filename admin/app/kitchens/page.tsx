'use client';

import Link from 'next/link';
import { useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { dateTime, money } from '@/lib/format';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { useAsync } from '@/lib/use-async';
import { MapPick, type LatLng } from '@/components/map-pick';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  Modal,
  PageHeader,
  Panel,
  SkeletonTable,
  Tabs,
  Toggle,
  btnCls,
  ghostCls,
  linkBtnCls,
  quietCls,
} from '@/components/kit';

type Application = {
  id: string;
  full_name: string;
  phone: string;
  area: string;
  city: string;
  cooks: string;
  photo_urls: string[] | null;
  status: 'pending' | 'approved' | 'rejected';
  admin_note: string | null;
  created_at: string;
  // Read from the application, not typed in the dialog: the address and the
  // pin are what she gave us when she applied, and approval copies them.
  street_address: string | null;
  lat: number | null;
  lng: number | null;
};

type Kitchen = {
  id: string;
  name: string;
  cook_name: string;
  area: string;
  status: 'draft' | 'active' | 'paused' | 'blocked';
  is_open: boolean;
  min_order: number;
  delivery_fee: number;
  service_fee: number;
  commission_pct: number;
  prep_minutes: number;
  sort_order: number;
  photo_urls: string[] | null;
};

type Pickup = { kitchen_id: string; street_address: string; lat: number | null; lng: number | null };

type Feed = { applications: Application[]; kitchens: Kitchen[]; pickups: Pickup[] };

export default function KitchensPage() {
  const [tab, setTab] = useState<'pending' | 'approved' | 'rejected' | 'kitchens'>('pending');
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [approveFor, setApproveFor] = useState<Application | null>(null);
  const [pointFor, setPointFor] = useState<Kitchen | null>(null);
  const [pointStreet, setPointStreet] = useState('');
  const [pointPin, setPointPin] = useState<LatLng | null>(null);
  const [form, setForm] = useState({
    name: '',
    commission: '0',
    delivery: '15',
    address: '',
    description: '',
    point: '',
  });

  const feed = useAsync<Feed>(async () => {
    const sb = getSupabase();
    if (!sb) throw new Error('لم يتم ضبط اتصال قاعدة البيانات.');
    const [apps, kitchens, pickups] = await Promise.all([
      sb
        .from('kitchen_applications')
        .select(
          'id, full_name, phone, area, city, cooks, photo_urls, status, admin_note, created_at, street_address, lat, lng',
        )
        .order('created_at', { ascending: false })
        .limit(200),
      sb
        .from('kitchens')
        .select(
          'id, name, cook_name, area, status, is_open, min_order, delivery_fee, service_fee, commission_pct, prep_minutes, sort_order, photo_urls',
        )
        .order('sort_order'),
      sb.from('kitchen_pickup').select('kitchen_id, street_address, lat, lng'),
    ]);
    if (apps.error) throw apps.error;
    if (kitchens.error) throw kitchens.error;
    return {
      applications: (apps.data ?? []) as Application[],
      kitchens: (kitchens.data ?? []) as Kitchen[],
      pickups: (pickups.data ?? []) as Pickup[],
    };
  });

  const applications = feed.data?.applications ?? [];
  const kitchens = feed.data?.kitchens ?? [];
  const pickups = feed.data?.pickups ?? [];
  const pending = applications.filter((a) => a.status === 'pending');
  // A draft kitchen is hers and not the customers': it exists from the moment she
  // applies (20270250), it shows here so he can verify her papers, and it is not
  // in the app until they are approved. Counted, because a queue nobody sees is
  // a queue that does not exist.
  const drafts = kitchens.filter((k) => k.status === 'draft');
  const approved = applications.filter((a) => a.status === 'approved');
  const rejected = applications.filter((a) => a.status === 'rejected');

  const openApprove = (application: Application) => {
    setApproveFor(application);
    setForm({
      name: application.full_name,
      commission: '0',
      delivery: '15',
      address: '',
      description: application.cooks,
      point: '',
    });
  };

  const approve = async () => {
    const sb = getSupabase();
    if (!sb || !approveFor) return;
    // The address and the pin come from the application row, not from here.
    // The override parameters exist for a correction, and an approval is not
    // the place to invent one.
    if (!approveFor?.street_address || approveFor?.lat == null || approveFor?.lng == null) {
      setMessage({
        tone: 'error',
        text: 'الطلب مش فيه عنوان أو مكان على الخريطة. عدّليه من صفحة الطلب قبل الموافقة.',
      });
      return;
    }
    const { data, error } = await sb.rpc('approve_kitchen_application', {
      p_application_id: approveFor.id,
      p_name: form.name.trim(),
      p_commission_pct: Number(form.commission || 0),
      p_delivery_fee: Number(form.delivery || 15),
      p_street_address: null,
      p_description: form.description.trim() || null,
      p_lat: null,
      p_lng: null,
    });
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر القبول: ${error.message}` });
      return;
    }
    const result = (data ?? {}) as {
      error?: string;
      kitchen_id?: string;
      kitchen_status?: string;
      documents_pending?: boolean;
    };
    if (result.error) {
      // This one has a cause the operator can fix, so it gets its own sentence
      // instead of "approval failed" followed by a code.
      setMessage({
        tone: 'error',
        text:
          result.error === 'missing_pickup_point'
            ? 'محتاجة عنوان ودبوس على الخريطة قبل الموافقة — اطلب منها العنوان وحدد النقطة، وبعدها اقبل الطلب.'
            : `تعذّر القبول: ${result.error}`,
      });
      return;
    }
    setApproveFor(null);
    // A kitchen goes public when her papers are verified, not when this button
    // is pressed (20270250), so the toast says which of the two happened.
    setMessage({
      tone: 'ok',
      text:
        result.kitchen_status === 'draft'
          ? 'تم قبول الطلب. المطبخ بيظهر للعملاء أول ما أوراقها تتوثّق — ضيف أكلاته من «أكل المطابخ» في أي وقت.'
          : 'تم قبول المطبخ. أوراقها متوثّقة، فهو ظاهر للعملاء — ضيف أكلاته من «أكل المطابخ».',
    });
    feed.reload();
  };

  const reject = async (application: Application) => {
    const sb = getSupabase();
    if (!sb) return;
    const note = window.prompt('سبب الرفض (يظهر لك انت بس):') ?? '';
    const { error } = await sb.rpc('reject_kitchen_application', {
      p_application_id: application.id,
      p_note: note.trim() || null,
    });
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الرفض: ${error.message}` });
      return;
    }
    setMessage({ tone: 'ok', text: 'تم رفض الطلب.' });
    feed.reload();
  };

  /**
   * Adds or corrects a kitchen's pickup point after approval.
   *
   * It opens a map with a pin on it, not a box asking for a pasted link: a short
   * Google Maps link carries no coordinates, so the paste was refused or skipped
   * and the kitchen stayed without a point — and a kitchen without a point
   * refuses every order dispatch sends it. The street and the pin are saved
   * together because the captain needs both: one to drive to, one to knock on.
   */
  const openPoint = (kitchen: Kitchen) => {
    const existing = pickups.find((p) => p.kitchen_id === kitchen.id);
    setPointStreet(existing?.street_address ?? '');
    setPointPin(
      existing?.lat != null && existing?.lng != null
        ? { lat: existing.lat, lng: existing.lng }
        : null,
    );
    setPointFor(kitchen);
  };

  const savePoint = async () => {
    const sb = getSupabase();
    if (!sb || !pointFor) return;
    const street = pointStreet.trim();
    if (street.length < 5) {
      setMessage({ tone: 'error', text: 'اكتب عنوان المطبخ الأول — الكابتن بيدور عليه.' });
      return;
    }
    if (!pointPin) {
      setMessage({ tone: 'error', text: 'حط الدبوس على الخريطة — من غيره الطلبات هتترفض.' });
      return;
    }
    const { data: written, error } = await sb
      .from('kitchen_pickup')
      .upsert(
        { kitchen_id: pointFor.id, street_address: street, lat: pointPin.lat, lng: pointPin.lng },
        { onConflict: 'kitchen_id' },
      )
      .select('kitchen_id');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر حفظ النقطة: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر حفظ النقطة: ${NOT_WRITTEN}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text: `تم حفظ نقطة ${pointFor.name}: ${pointPin.lat.toFixed(5)} , ${pointPin.lng.toFixed(5)}`,
    });
    setPointFor(null);
    feed.reload();
  };

  const patchKitchen = async (kitchen: Kitchen, changes: Partial<Kitchen>) => {
    const sb = getSupabase();
    if (!sb) return;
    const { data: written, error } = await sb.from('kitchens').update(changes).eq('id', kitchen.id).select('id');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${NOT_WRITTEN}` });
      return;
    }
    setMessage({ tone: 'ok', text: 'تم الحفظ.' });
    feed.reload();
  };

  return (
    <>
      <PageHeader
        title="المطابخ البيتية"
        subtitle="طلبات فتح المطابخ البيتية، وكل مطبخ اتقبل وشغال دلوقتي. العنوان الكامل بيظهر لك انت بس."
        actions={
          <Link href="/kitchens/menu" className={ghostCls}>
            أكل المطابخ ←
          </Link>
        }
      />

      {message ? (
        <div className={`alert ${message.tone === 'ok' ? 'ok' : 'error'}`}>{message.text}</div>
      ) : null}

      <Tabs
        items={[
          { id: 'pending', label: 'طلبات جديدة', count: pending.length },
          { id: 'approved', label: 'مقبولة', count: approved.length },
          { id: 'rejected', label: 'مرفوضة', count: rejected.length },
          { id: 'kitchens', label: 'المطابخ', count: kitchens.length },
        ]}
        active={tab}
        onChange={(id) => setTab(id as typeof tab)}
      />

      {feed.loading ? <SkeletonTable rows={4} cols={5} /> : null}
      {feed.error ? <ErrorState message="مش قادرين نحمّل المطابخ دلوقتي." onRetry={feed.reload} /> : null}

      {!feed.loading && !feed.error && tab !== 'kitchens' ? (
        <Panel title="الطلبات" description="اسم ورقم ومنطقة وأكل — من غير عنوان.">
          {(() => {
            const rows = tab === 'pending' ? pending : tab === 'approved' ? approved : rejected;
            if (rows.length === 0) {
              return (
                <EmptyState
                  title={tab === 'pending' ? 'مفيش طلبات جديدة' : 'مفيش طلبات هنا'}
                  message="الطلبات بتوصل من التطبيق لما الست تضغط «افتحي مطبخك»، وتستنى هنا لحد ما تراجعها."
                  icon="🍲"
                />
              );
            }
            return (
              <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>الاسم</th>
                    <th>الرقم</th>
                    <th>المنطقة</th>
                    <th>بتطبخ إيه</th>
                    <th>الصور</th>
                    <th>الوقت</th>
                    <th>الحالة</th>
                    <th />
                  </tr>
                </thead>
                <tbody>
                  {rows.map((application) => (
                    <tr key={application.id}>
                      <td>{application.full_name}</td>
                      <td dir="ltr">{application.phone}</td>
                      <td>{application.area}</td>
                      <td style={{ maxWidth: 240 }}>{application.cooks}</td>
                      <td>
                        {(application.photo_urls ?? []).length === 0 ? (
                          <span style={{ color: 'var(--muted)' }}>—</span>
                        ) : (
                          <div style={{ display: 'flex', gap: 4 }}>
                            {(application.photo_urls ?? []).slice(0, 3).map((url) => (
                              // eslint-disable-next-line @next/next/no-img-element
                              <img
                                key={url}
                                src={url}
                                alt=""
                                style={{ width: 34, height: 34, objectFit: 'cover', borderRadius: 8 }}
                              />
                            ))}
                          </div>
                        )}
                      </td>
                      <td style={{ whiteSpace: 'nowrap' }}>{dateTime(application.created_at)}</td>
                      <td>
                        {application.status === 'pending' ? (
                          <Badge tone="warn">جديد</Badge>
                        ) : application.status === 'approved' ? (
                          <Badge tone="ok">مقبول</Badge>
                        ) : (
                          <Badge tone="danger">مرفوض</Badge>
                        )}
                      </td>
                      <td>
                        {application.status === 'pending' ? (
                          <div style={{ display: 'flex', gap: 6 }}>
                            <Link
                              className={linkBtnCls}
                              href={`/kitchens/applications?id=${application.id}`}
                            >
                              افتح الطلب
                            </Link>
                            <button
                              type="button"
                              className={btnCls}
                              onClick={() => openApprove(application)}
                            >
                              قبول
                            </button>
                            <button
                              type="button"
                              className={quietCls}
                              onClick={() => void reject(application)}
                            >
                              رفض
                            </button>
                          </div>
                        ) : (
                          <Link
                            className={linkBtnCls}
                            href={`/kitchens/applications?id=${application.id}`}
                          >
                            افتح الطلب
                          </Link>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
              </div>
            );
          })()}
        </Panel>
      ) : null}

      {!feed.loading && !feed.error && tab === 'kitchens' ? (
        <Panel
          title="المطابخ"
          description={
            drafts.length > 0
              ? `${drafts.length} مطبخ مستني توثيق الأوراق — ظاهر هنا، ومش ظاهر للعملاء لسه.`
              : 'العمولة والتوصيل وأقل طلب تتعدل هنا، وبتتطبق على كل طلب جديد.'
          }
        >
          {kitchens.length === 0 ? (
            <EmptyState
              title="مفيش مطابخ لسه"
              message="اقبل طلب من تبويب «طلبات جديدة» والمطبخ يظهر هنا."
              icon="🏠"
            />
          ) : (
            <div className="table-wrap">
              <table className="table">
              <thead>
                <tr>
                  <th>المطبخ</th>
                  <th>المنطقة</th>
                  <th>عمولة %</th>
                  <th>التوصيل</th>
                  <th>أقل طلب</th>
                  <th>خدمة التطبيق</th>
                  <th>التجهيز (دقيقة)</th>
                  <th>مفتوح</th>
                  <th>النقطة</th>
                  <th>الحالة</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {kitchens.map((kitchen) => (
                  <tr key={kitchen.id}>
                    <td>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                        {kitchen.name}
                        {kitchen.status === 'draft' ? (
                          <Badge tone="warn">مستني الأوراق</Badge>
                        ) : null}
                      </div>
                    </td>
                    <td>{kitchen.area}</td>
                    <td>
                      <input
                        type="number"
                        defaultValue={kitchen.commission_pct}
                        style={{ width: 70 }}
                        onBlur={(event) => {
                          const value = Number(event.target.value);
                          if (value !== Number(kitchen.commission_pct)) {
                            void patchKitchen(kitchen, { commission_pct: value });
                          }
                        }}
                      />
                    </td>
                    <td>
                      <input
                        type="number"
                        defaultValue={kitchen.delivery_fee}
                        style={{ width: 80 }}
                        onBlur={(event) => {
                          const value = Number(event.target.value);
                          if (value !== Number(kitchen.delivery_fee)) {
                            void patchKitchen(kitchen, { delivery_fee: value });
                          }
                        }}
                      />
                    </td>
                    <td>
                      <input
                        type="number"
                        defaultValue={kitchen.min_order}
                        style={{ width: 80 }}
                        onBlur={(event) => {
                          const value = Number(event.target.value);
                          if (value !== Number(kitchen.min_order)) {
                            void patchKitchen(kitchen, { min_order: value });
                          }
                        }}
                      />
                    </td>
                    <td>{money(kitchen.service_fee)}</td>
                    <td>
                      <input
                        type="number"
                        defaultValue={kitchen.prep_minutes}
                        style={{ width: 70 }}
                        onBlur={(event) => {
                          const value = Number(event.target.value);
                          if (value !== Number(kitchen.prep_minutes)) {
                            void patchKitchen(kitchen, { prep_minutes: value });
                          }
                        }}
                      />
                    </td>
                    <td>
                      <Toggle
                        checked={kitchen.is_open}
                        label="مفتوح"
                        onChange={(next) => void patchKitchen(kitchen, { is_open: next })}
                      />
                    </td>
                    <td>
                      {(() => {
                        const pickup = pickups.find((p) => p.kitchen_id === kitchen.id);
                        const ready = Boolean(pickup?.lat && pickup?.lng);
                        return (
                          <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                            {ready ? <Badge tone="ok">محددة</Badge> : <Badge tone="danger">ناقصة</Badge>}
                            <button
                              type="button"
                              className={quietCls}
                              onClick={() => openPoint(kitchen)}
                            >
                              {ready ? 'تعديل' : 'إضافة'}
                            </button>
                          </div>
                        );
                      })()}
                    </td>
                    <td>
                      <select
                        defaultValue={kitchen.status}
                        onChange={(event) =>
                          void patchKitchen(kitchen, {
                            status: event.target.value as Kitchen['status'],
                          })
                        }
                      >
                        <option value="draft">مستني الأوراق</option>
                        <option value="active">ظاهر</option>
                        <option value="paused">موقوف مؤقتًا</option>
                        <option value="blocked">محجوب</option>
                      </select>
                    </td>
                    <td>
                      <Link href={`/kitchens/menu?kitchen=${kitchen.id}`} className={quietCls}>
                        الأكل
                      </Link>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
              </div>
          )}
        </Panel>
      ) : null}

      <Modal
        open={approveFor != null}
        title={`قبول ${approveFor?.full_name ?? ''}`}
        onClose={() => setApproveFor(null)}
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setApproveFor(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} onClick={() => void approve()}>
              قبول وفتح المطبخ
            </button>
          </>
        }
      >
        <Field label="اسم المطبخ في التطبيق" hint="ده اللي العميل هيشوفه">
          <input value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
        </Field>
        <Field label="عمولة المنصة %" hint="من إجمالي الأكل، مش من التوصيل">
          <input
            type="number"
            value={form.commission}
            onChange={(e) => setForm({ ...form, commission: e.target.value })}
          />
        </Field>
        <Field label="رسوم التوصيل">
          <input
            type="number"
            value={form.delivery}
            onChange={(e) => setForm({ ...form, delivery: e.target.value })}
          />
        </Field>
        <Field label="عنوان المطبخ (من الطلب)" hint="بيتحفظ في جدول مقفول — العميل مش بيشوفه ولا بيقدر يقراه">
          <input
            value={approveFor?.street_address ?? 'مفيش عنوان في الطلب'}
            readOnly
            style={{ opacity: 0.85 }}
          />
        </Field>
        <Field
          label="الكلام اللي هيظهر للعميل تحت اسم المطبخ"
          hint="دي كلامها هي — عدّله لو فيه عنوان أو تفاصيل مش المفروض تبقى علنية"
        >
          <textarea
            rows={3}
            value={form.description}
            onChange={(e) => setForm({ ...form, description: e.target.value })}
          />
        </Field>

        <Field
          label="نقطة المطبخ (من الطلب)"
          hint="الدبوس اللي حطته وقت التقديم. من غيره الموافقة هتُرفض، لأن الكابتن مش هيعرف يوصل."
        >
          <input
            dir="ltr"
            readOnly
            style={{ opacity: 0.85 }}
            value={
              approveFor?.lat != null && approveFor?.lng != null
                ? `${approveFor!.lat!.toFixed(5)}, ${approveFor!.lng!.toFixed(5)}`
                : 'مفيش دبوس في الطلب'
            }
          />
        </Field>

        {approveFor ? (
          <div style={{ marginTop: 4 }}>
            <p style={{ fontSize: 'var(--fs-xs)', marginBottom: 6 }}>
              <strong>صورها</strong> — بص عليها قبل القبول: رقم عمارة أو لافتة شارع في
              الصورة بيبقى علني زي الكلام بالظبط.
            </p>
            {(approveFor.photo_urls ?? []).length === 0 ? (
              <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)' }}>مفيش صور مرفوعة.</p>
            ) : (
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                {(approveFor.photo_urls ?? []).map((url) => (
                  <a key={url} href={url} target="_blank" rel="noreferrer">
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img
                      src={url}
                      alt=""
                      style={{
                        width: 132,
                        height: 132,
                        objectFit: 'cover',
                        borderRadius: 10,
                        border: '1px solid var(--border)',
                      }}
                    />
                  </a>
                ))}
              </div>
            )}
            <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 10 }}>
              المنطقة اللي هتظهر للعميل: {approveFor.area} · الرقم: {approveFor.phone} ·
              العنوان اللي كتبته فوق بيتحفظ لك انت والسواق بس
            </p>
          </div>
        ) : null}
      </Modal>

      <Modal
        open={pointFor != null}
        title={`نقطة ${pointFor?.name ?? 'المطبخ'} على الخريطة`}
        onClose={() => setPointFor(null)}
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setPointFor(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} onClick={() => void savePoint()}>
              احفظ النقطة
            </button>
          </>
        }
      >
        <Field
          label="عنوان المطبخ (لك انت والسواق بس)"
          hint="العميل بيشوف المنطقة بس. العنوان ده اللي الكابتن بيدور عليه."
        >
          <input
            value={pointStreet}
            onChange={(event) => setPointStreet(event.target.value)}
            placeholder="مثال: ١٢ شارع البلف، فيصل"
          />
        </Field>

        <Field
          label="مكان الباب على الخريطة"
          hint="قرّب على المكان (＋ و −) وبعدين دوس على الخريطة عند باب المطبخ."
        >
          <MapPick value={pointPin} onChange={setPointPin} />
        </Field>

        <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
          من غير نقطة، الطلبات بتترفض والكابتن مش هيعرف يوصل — ده اللي كان بيحصل مع
          «مطبخ الوعد».
        </p>
      </Modal>
    </>
  );
}

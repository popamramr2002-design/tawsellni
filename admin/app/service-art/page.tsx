'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import catalog from '../../../shared/service_art_catalog.json';
import { getSupabase, isConfigured } from '@/lib/supabase';
import { Notice, PageHead } from '@/components/ui';

type Service = {
  code: string;
  name: string;
  icon: string | null;
  variants: string[] | null;
  sort_order: number | null;
};

type CatalogTab = {
  code: string;
  title: string;
  icon: string;
  art: string;
  services: string[];
  variantSources: string[];
  baseWhenNoVariants: boolean;
  opensMarket: boolean;
  // Each tab ranks only the labels it shows, so the map is partial.
  rank: Record<string, number | undefined>;
};

type Catalog = { tabs: CatalogTab[]; icons: { name: string; label: string; glyph: string }[] };

type Entry = { key: string; label: string; group: string };
type Art = { image: string; icon: string };
type Card = { key: string; label: string };

/** Rider-facing description and load limits, shared by app and dashboard. */
type Detail = {
  description: string;
  minWeight: string;
  maxWeight: string;
  seats: string;
  note: string;
};

const EMPTY_DETAIL: Detail = { description: '', minWeight: '', maxWeight: '', seats: '', note: '' };

/**
 * The tabs, the vehicles under each one and the icon list live in
 * `shared/service_art_catalog.json`, the same file the Flutter app loads, so the
 * keys saved here are exactly `inside_city` / `intercity:ملاكي` / `pickup` …
 * the app looks up.
 */
const CATALOG = catalog as Catalog;

const ICON_CHOICES: { value: string; label: string; glyph: string }[] = [
  { value: '', label: 'بدون أيقونة — الرسم الافتراضي', glyph: '🎨' },
  ...CATALOG.icons.map((icon) => ({ value: icon.name, label: icon.label, glyph: icon.glyph })),
];

/** Same candidates, label de-duplication and order the app applies. */
function tabCards(tab: CatalogTab, byCode: Map<string, Service>, base: Service): Card[] {
  const seen = new Set<string>();
  const cards: Card[] = [];
  const add = (key: string, label: string) => {
    if (seen.has(label)) return;
    seen.add(label);
    cards.push({ key, label });
  };

  for (const code of tab.services) {
    const service = byCode.get(code);
    if (service) add(code, service.name);
  }
  for (const source of tab.variantSources) {
    for (const variant of byCode.get(source)?.variants ?? []) add(`${source}:${variant}`, variant);
  }

  const firstSeen = new Map(cards.map((card, index) => [card.label, index]));
  const rank = (label: string) => tab.rank?.[label] ?? 50;
  cards.sort(
    (a, b) => rank(a.label) - rank(b.label) || (firstSeen.get(a.label) ?? 0) - (firstSeen.get(b.label) ?? 0),
  );
  if (cards.length === 0 && tab.baseWhenNoVariants) cards.push({ key: tab.code, label: base.name });
  return cards;
}

/** Vehicles of the `/ride` passenger booking screen (keys `ride:<vehicle key>`). */
const RIDE_VEHICLES: Entry[] = [
  { key: 'ride:scooter', label: 'موتوسيكل', group: 'مركبات توصيل الركاب' },
  { key: 'ride:private', label: 'ملاكي', group: 'مركبات توصيل الركاب' },
  { key: 'ride:tricycle', label: 'توك توك', group: 'مركبات توصيل الركاب' },
  { key: 'ride:van', label: 'فان', group: 'مركبات توصيل الركاب' },
  { key: 'ride:bus', label: 'أتوبيس', group: 'مركبات توصيل الركاب' },
];

function buildEntries(services: Service[]): Entry[] {
  const byCode = new Map(services.map((service) => [service.code, service]));
  const entries: Entry[] = [];

  for (const tab of CATALOG.tabs) {
    const base = byCode.get(tab.code);
    if (!base) continue;
    const group = base.name || tab.title;
    entries.push({ key: tab.code, label: group, group: 'التبويبات الرئيسية' });
    if (tab.opensMarket) continue;
    for (const card of tabCards(tab, byCode, base)) {
      entries.push({ key: card.key, label: card.label, group });
    }
  }
  return [...entries, ...RIDE_VEHICLES];
}

export default function ServiceArtPage() {
  const [entries, setEntries] = useState<Entry[]>([]);
  const [arts, setArts] = useState<Record<string, Art>>({});
  const [options, setOptions] = useState<Record<string, { visible: boolean; hourlyRate: string }>>({});
  const [details, setDetails] = useState<Record<string, Detail>>({});
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [uploading, setUploading] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [missingTable, setMissingTable] = useState(false);
  const fileInputs = useRef<Record<string, HTMLInputElement | null>>({});

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setLoading(false);
      setMessage({
        tone: 'error',
        text: 'إعدادات Supabase غير مهيّأة في لوحة الإدارة: أضف NEXT_PUBLIC_SUPABASE_URL و NEXT_PUBLIC_SUPABASE_ANON_KEY في admin/.env.local ثم أعد التشغيل.',
      });
      return;
    }
    setLoading(true);
    const [services, settings, vehicleRows, detailRows] = await Promise.all([
      sb.from('service_types').select('code,name,icon,variants,sort_order').order('sort_order'),
      sb.from('app_settings').select('value').eq('key', 'service_art').maybeSingle(),
      sb.from('app_settings').select('value').eq('key', 'vehicle_options').maybeSingle(),
      sb.from('app_settings').select('value').eq('key', 'vehicle_details').maybeSingle(),
    ]);

    if (services.error) {
      setMessage({ tone: 'error', text: `تعذّر تحميل الخدمات: ${services.error.message}` });
      setLoading(false);
      return;
    }
    if (settings.error) {
      setMissingTable(true);
      setMessage({
        tone: 'error',
        text: 'تعذّر تحميل الصور — تأكّد من تطبيق الترحيل 0013_service_art.sql على قاعدة البيانات.',
      });
    } else {
      setMissingTable(false);
      const raw = (settings.data?.value ?? {}) as Record<string, Partial<Art>>;
      const parsed: Record<string, Art> = {};
      for (const [key, value] of Object.entries(raw)) {
        parsed[key] = {
          image: typeof value?.image === 'string' ? value.image : '',
          icon: typeof value?.icon === 'string' ? value.icon : '',
        };
      }
      setArts(parsed);
    }

    const rawOptions = (vehicleRows.data?.value ?? {}) as Record<
      string,
      { visible?: boolean; hourly_rate?: number }
    >;
    const parsedOptions: Record<string, { visible: boolean; hourlyRate: string }> = {};
    for (const [key, value] of Object.entries(rawOptions)) {
      parsedOptions[key] = {
        visible: value?.visible !== false,
        hourlyRate: value?.hourly_rate ? String(value.hourly_rate) : '',
      };
    }
    setOptions(parsedOptions);

    const rawDetails = (detailRows.data?.value ?? {}) as Record<
      string,
      { description?: string; min_weight_kg?: number; max_weight_kg?: number; seats?: number; note?: string }
    >;
    const parsedDetails: Record<string, Detail> = {};
    for (const [key, value] of Object.entries(rawDetails)) {
      parsedDetails[key] = {
        description: value?.description ?? '',
        minWeight: value?.min_weight_kg ? String(value.min_weight_kg) : '',
        maxWeight: value?.max_weight_kg ? String(value.max_weight_kg) : '',
        seats: value?.seats ? String(value.seats) : '',
        note: value?.note ?? '',
      };
    }
    setDetails(parsedDetails);

    setEntries(buildEntries((services.data ?? []) as Service[]));
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const grouped = useMemo(() => {
    const groups = new Map<string, Entry[]>();
    for (const entry of entries) {
      groups.set(entry.group, [...(groups.get(entry.group) ?? []), entry]);
    }
    return Array.from(groups.entries());
  }, [entries]);

  const artOf = (entry: Entry): Art => arts[entry.key] ?? { image: '', icon: '' };
  const optionOf = (entry: Entry) => options[entry.key] ?? { visible: true, hourlyRate: '' };
  const detailOf = (entry: Entry): Detail => details[entry.key] ?? EMPTY_DETAIL;
  const patchDetail = (entry: Entry, changes: Partial<Detail>) =>
    setDetails((prev) => ({
      ...prev,
      [entry.key]: { ...(prev[entry.key] ?? EMPTY_DETAIL), ...changes },
    }));

  const patch = (entry: Entry, changes: Partial<Art>) => {
    setArts((prev) => ({
      ...prev,
      [entry.key]: { ...(prev[entry.key] ?? { image: '', icon: '' }), ...changes },
    }));
  };

  const upload = async (entry: Entry, file: File) => {
    const sb = getSupabase();
    if (!sb) return;
    setUploading(entry.key);
    setMessage(null);
    const ext = (file.name.split('.').pop() ?? 'png').toLowerCase();
    const path = `art/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;
    const { error } = await sb.storage
      .from('service-art')
      .upload(path, file, { upsert: true, contentType: file.type || 'image/png' });
    setUploading(null);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر رفع الصورة: ${error.message}` });
      return;
    }
    const { data } = sb.storage.from('service-art').getPublicUrl(path);
    patch(entry, { image: data.publicUrl });
    setMessage({ tone: 'ok', text: `تم رفع صورة «${entry.label}» — اضغط حفظ لتطبيقها في التطبيق.` });
  };

  const save = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const vehicleValue: Record<string, { visible: boolean; hourly_rate: number }> = {};
    for (const [key, option] of Object.entries(options)) {
      const rate = Number(option.hourlyRate || 0);
      if (option.visible && rate <= 0) continue;
      vehicleValue[key] = { visible: option.visible, hourly_rate: rate > 0 ? rate : 0 };
    }

    const detailValue: Record<string, Record<string, string | number>> = {};
    for (const [key, detail] of Object.entries(details)) {
      const entry = { description: detail.description.trim(), note: detail.note.trim() };
      const minWeight = Number(detail.minWeight || 0);
      const maxWeight = Number(detail.maxWeight || 0);
      const seats = Number(detail.seats || 0);
      if (maxWeight > 0 && minWeight > maxWeight) {
        setMessage({
          tone: 'error',
          text: 'أقل وزن لا يمكن أن يكون أكبر من أقصى وزن — راجع قيمة المركبة قبل الحفظ.',
        });
        return;
      }
      if (!entry.description && !entry.note && maxWeight <= 0 && seats <= 0) continue;
      detailValue[key] = {
        description: entry.description,
        min_weight_kg: minWeight,
        max_weight_kg: maxWeight,
        seats,
        note: entry.note,
      };
    }

    const value: Record<string, Art> = {};
    for (const [key, art] of Object.entries(arts)) {
      const image = art.image.trim();
      const icon = art.icon.trim();
      if (!image && !icon) continue;
      if (image && !/^https?:\/\//.test(image)) {
        setMessage({
          tone: 'error',
          text: 'رابط الصورة يجب أن يبدأ بـ http:// أو https:// — أو ارفع الصورة من الزر بجانب الحقل.',
        });
        return;
      }
      value[key] = { image, icon };
    }
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const [artSave, optionSave, detailSave] = await Promise.all([
      sb.from('app_settings').upsert({
        key: 'service_art',
        value,
        updated_at: new Date().toISOString(),
        updated_by: auth.user?.id ?? null,
      }),
      sb.from('app_settings').upsert({
        key: 'vehicle_options',
        value: vehicleValue,
        updated_at: new Date().toISOString(),
        updated_by: auth.user?.id ?? null,
      }),
      sb.from('app_settings').upsert({
        key: 'vehicle_details',
        value: detailValue,
        updated_at: new Date().toISOString(),
        updated_by: auth.user?.id ?? null,
      }),
    ]);
    setBusy(false);
    const error = artSave.error ?? optionSave.error ?? detailSave.error;
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text: 'تم الحفظ. يجلب التطبيق التغييرات عند التشغيل التالي أو فور سحب الشاشة الرئيسية للتحديث.',
    });
  };

  return (
    <>
      <PageHead
        title="المركبات: الصور والتفاصيل والأسعار"
        subtitle="لكل تبويب وكل مركبة: الصورة أو الأيقونة، إظهارها للراكب، سعر الساعة، ووصف المركبة مع أقل وأقصى وزن وعدد الركاب. يقرأ التطبيق هذه القيم نفسها عند اختيار الراكب للمركبة، فما تراه هنا هو ما يراه الراكب بالحرف."
      />
      {!isConfigured() ? (
        <Notice tone="warn">
          أضف <code>NEXT_PUBLIC_SUPABASE_URL</code> و<code>NEXT_PUBLIC_SUPABASE_ANON_KEY</code> في{' '}
          <code>admin/.env.local</code> لعرض التبويبات والمركبات من قاعدة البيانات.
        </Notice>
      ) : null}
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}
      {missingTable ? (
        <Notice tone="warn">
          جدول الإعدادات غير مهيّأ لهذا الخيار بعد. طبّق الترحيل <code>0013_service_art.sql</code> ثم أعد
          تحميل الصفحة.
        </Notice>
      ) : null}

      {loading ? (
        <div className="card">جارٍ تحميل الخدمات…</div>
      ) : (
        <>
          {grouped.map(([group, groupEntries]) => (
            <section key={group} style={{ marginBottom: 22 }}>
              <h2 style={{ fontSize: 16, margin: '0 0 10px' }}>{group}</h2>
              <div
                style={{
                  display: 'grid',
                  gap: 14,
                  gridTemplateColumns: 'repeat(auto-fill, minmax(300px, 1fr))',
                }}
              >
                {groupEntries.map((entry) => {
                  const art = artOf(entry);
                  const selectedIcon = ICON_CHOICES.find((choice) => choice.value === art.icon) ?? ICON_CHOICES[0];
                  return (
                    <div key={entry.key} className="card">
                      <div style={{ display: 'flex', gap: 12, alignItems: 'center', marginBottom: 10 }}>
                        <div
                          style={{
                            width: 58,
                            height: 58,
                            borderRadius: 16,
                            overflow: 'hidden',
                            flexShrink: 0,
                            background: 'linear-gradient(135deg, #3CBDF2, #0C77AD)',
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            fontSize: 26,
                          }}
                        >
                          {art.image ? (
                            // eslint-disable-next-line @next/next/no-img-element
                            <img
                              src={art.image}
                              alt={entry.label}
                              style={{ width: '100%', height: '100%', objectFit: 'cover' }}
                            />
                          ) : (
                            <span>{art.icon ? selectedIcon.glyph : '🎨'}</span>
                          )}
                        </div>
                        <div style={{ minWidth: 0 }}>
                          <div style={{ fontWeight: 700 }}>{entry.label}</div>
                          <div style={{ color: '#64798b', fontSize: 11, direction: 'ltr', textAlign: 'right' }}>
                            {entry.key}
                          </div>
                        </div>
                      </div>

                      <div className="field">
                        <label>رابط الصورة</label>
                        <input
                          dir="ltr"
                          placeholder="https://…"
                          value={art.image}
                          onChange={(e) => patch(entry, { image: e.target.value })}
                        />
                      </div>

                      <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap' }}>
                        <input
                          ref={(node) => {
                            fileInputs.current[entry.key] = node;
                          }}
                          type="file"
                          accept="image/png,image/jpeg,image/webp"
                          style={{ display: 'none' }}
                          onChange={(e) => {
                            const file = e.target.files?.[0];
                            if (file) void upload(entry, file);
                            e.target.value = '';
                          }}
                        />
                        <button
                          type="button"
                          className="ghost"
                          disabled={uploading === entry.key}
                          onClick={() => fileInputs.current[entry.key]?.click()}
                        >
                          {uploading === entry.key ? 'جارٍ الرفع…' : 'رفع صورة'}
                        </button>
                        {art.image ? (
                          <button type="button" className="ghost" onClick={() => patch(entry, { image: '' })}>
                            إزالة الصورة
                          </button>
                        ) : null}
                      </div>

                      <div
                        style={{
                          display: 'flex',
                          gap: 12,
                          alignItems: 'center',
                          marginTop: 10,
                          flexWrap: 'wrap',
                        }}
                      >
                        <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 13 }}>
                          <input
                            type="checkbox"
                            checked={optionOf(entry).visible}
                            onChange={(e) =>
                              setOptions((prev) => ({
                                ...prev,
                                [entry.key]: { ...optionOf(entry), visible: e.target.checked },
                              }))
                            }
                          />
                          متاحة للطلب (إظهار / إخفاء)
                        </label>
                        <div className="field" style={{ margin: 0, minWidth: 150 }}>
                          <label>سعر الساعة (ج.م)</label>
                          <input
                            type="number"
                            min={0}
                            placeholder="مثال: 180"
                            value={optionOf(entry).hourlyRate}
                            onChange={(e) =>
                              setOptions((prev) => ({
                                ...prev,
                                [entry.key]: { ...optionOf(entry), hourlyRate: e.target.value },
                              }))
                            }
                          />
                        </div>
                      </div>
                      <div style={{ color: '#64798b', fontSize: 11, marginTop: 4 }}>
                        سعر الساعة يُطبّق عندما يختار الراكب «أكثر من وجهة» لهذه المركبة.
                      </div>

                      <div
                        style={{
                          borderTop: '1px dashed #dbe6ef',
                          marginTop: 12,
                          paddingTop: 12,
                          display: 'grid',
                          gap: 10,
                        }}
                      >
                        <strong style={{ fontSize: 13 }}>تفاصيل المركبة للراكب</strong>
                        <div className="field" style={{ margin: 0 }}>
                          <label>الوصف</label>
                          <textarea
                            rows={2}
                            placeholder="اكتب وصفًا قصيرًا لما تصلح له المركبة"
                            value={detailOf(entry).description}
                            onChange={(e) => patchDetail(entry, { description: e.target.value })}
                          />
                        </div>
                        <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                          <div className="field" style={{ margin: 0, flex: 1, minWidth: 110 }}>
                            <label>أقل وزن (كجم)</label>
                            <input
                              type="number"
                              min={0}
                              placeholder="0"
                              value={detailOf(entry).minWeight}
                              onChange={(e) => patchDetail(entry, { minWeight: e.target.value })}
                            />
                          </div>
                          <div className="field" style={{ margin: 0, flex: 1, minWidth: 110 }}>
                            <label>أقصى وزن (كجم)</label>
                            <input
                              type="number"
                              min={0}
                              placeholder="400"
                              value={detailOf(entry).maxWeight}
                              onChange={(e) => patchDetail(entry, { maxWeight: e.target.value })}
                            />
                          </div>
                          <div className="field" style={{ margin: 0, flex: 1, minWidth: 90 }}>
                            <label>عدد الركاب</label>
                            <input
                              type="number"
                              min={0}
                              placeholder="1"
                              value={detailOf(entry).seats}
                              onChange={(e) => patchDetail(entry, { seats: e.target.value })}
                            />
                          </div>
                        </div>
                        <div className="field" style={{ margin: 0 }}>
                          <label>ملاحظة التحميل</label>
                          <input
                            placeholder="مثال: يفضل تغليف الأجهزة القابلة للكسر"
                            value={detailOf(entry).note}
                            onChange={(e) => patchDetail(entry, { note: e.target.value })}
                          />
                        </div>
                      </div>

                      <div className="field" style={{ marginTop: 10 }}>
                        <label>الأيقونة</label>
                        <select
                          value={art.icon}
                          onChange={(e) => patch(entry, { icon: e.target.value })}
                        >
                          {ICON_CHOICES.map((choice) => (
                            <option key={choice.value || 'none'} value={choice.value}>
                              {choice.glyph} {choice.label}
                            </option>
                          ))}
                        </select>
                        <div style={{ color: '#64798b', fontSize: 11, marginTop: 4 }}>
                          الأيقونة تُستخدم فقط عندما لا توجد صورة. غيّرها و«حفظ» لتظهر بدل الرسم الافتراضي.
                        </div>
                      </div>
                    </div>
                  );
                })}
              </div>
            </section>
          ))}

          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginBottom: 24 }}>
            <button onClick={() => void save()} disabled={busy || loading}>
              {busy ? 'جارٍ الحفظ…' : 'حفظ الصور والتفاصيل والأسعار'}
            </button>
            <button className="ghost" disabled={busy} onClick={() => void load()}>
              إعادة التحميل من قاعدة البيانات
            </button>
            <button
              className="ghost"
              disabled={busy}
              onClick={() => {
                setArts({});
                setMessage({ tone: 'ok', text: 'تمت استعادة الرسومات الافتراضية — اضغط حفظ لتطبيقها.' });
              }}
            >
              استعادة الرسومات الافتراضية
            </button>
          </div>
        </>
      )}
    </>
  );
}

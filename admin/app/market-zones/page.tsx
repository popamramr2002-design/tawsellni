'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase, isConfigured } from '@/lib/supabase';
import { Notice, PageHead } from '@/components/ui';
import { NOT_WRITTEN, wrote } from '@/lib/write';

/**
 * طازة regions. The app only shows the طازة tab when the rider's pickup point
 * falls inside one of these circles, and the cart refuses any delivery point
 * outside the same circle. Everything is saved in `app_settings` under
 * `market_zones`, so a change applies on the next app start / pull-to-refresh.
 */
type Zone = {
  name: string;
  lat: string;
  lng: string;
  radiusKm: string;
  deliveryFee: string;
  minOrder: string;
  active: boolean;
};

const DEFAULT_MIN_ORDER = '50';
const DEFAULT_FEE = '15';

const emptyZone = (): Zone => ({
  name: '',
  lat: '',
  lng: '',
  radiusKm: '4',
  deliveryFee: DEFAULT_FEE,
  minOrder: DEFAULT_MIN_ORDER,
  active: true,
});

const SUGGESTIONS: { name: string; lat: string; lng: string }[] = [
  { name: 'وسط البلد', lat: '30.0444', lng: '31.2357' },
  { name: 'مدينة نصر', lat: '30.1092', lng: '31.3138' },
  { name: 'مصر الجديدة', lat: '30.0815', lng: '31.2876' },
  { name: 'المهندسين', lat: '30.0131', lng: '31.2089' },
  { name: 'المعادي', lat: '29.9602', lng: '31.2569' },
  { name: 'فيصل', lat: '30.0067', lng: '31.1746' },
  { name: 'الهرم', lat: '29.9792', lng: '31.1342' },
];

export default function MarketZonesPage() {
  const [zones, setZones] = useState<Zone[]>([]);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setLoading(false);
      setMessage({
        tone: 'error',
        text: 'إعدادات Supabase غير مهيّأة: أضف NEXT_PUBLIC_SUPABASE_URL و NEXT_PUBLIC_SUPABASE_ANON_KEY في admin/.env.local.',
      });
      return;
    }
    setLoading(true);
    const { data, error } = await sb
      .from('app_settings')
      .select('value')
      .eq('key', 'market_zones')
      .maybeSingle();
    if (error) {
      setMessage({
        tone: 'error',
        text: 'تعذّر تحميل مناطق طازة — تأكّد من تطبيق الترحيل 0017_market_zones.sql.',
      });
    } else {
      const raw = (data?.value ?? {}) as { zones?: unknown };
      const list = Array.isArray(raw.zones) ? raw.zones : [];
      setZones(
        list.map((zone) => {
          const item = zone as Record<string, unknown>;
          return {
            name: String(item.name ?? ''),
            lat: String(item.lat ?? ''),
            lng: String(item.lng ?? ''),
            radiusKm: String(item.radius_km ?? item.radiusKm ?? '4'),
            deliveryFee: String(item.delivery_fee ?? item.deliveryFee ?? DEFAULT_FEE),
            minOrder: String(item.min_order ?? item.minOrder ?? DEFAULT_MIN_ORDER),
            active: item.active !== false,
          };
        }),
      );
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const patch = (index: number, changes: Partial<Zone>) =>
    setZones((prev) => prev.map((zone, i) => (i === index ? { ...zone, ...changes } : zone)));

  const save = async () => {
    const sb = getSupabase();
    if (!sb) return;
    if (zones.length === 0) {
      setMessage({ tone: 'error', text: 'أضف منطقة واحدة على الأقل، وإلا ستُخفى خدمة طازة بالكامل.' });
      return;
    }
    const seen = new Set<string>();
    const payload: Record<string, unknown>[] = [];
    for (const zone of zones) {
      const name = zone.name.trim();
      const lat = Number(zone.lat);
      const lng = Number(zone.lng);
      const radius = Number(zone.radiusKm);
      const fee = Number(zone.deliveryFee);
      const minOrder = Number(zone.minOrder);
      if (!name) {
        setMessage({ tone: 'error', text: 'كل منطقة تحتاج اسمًا.' });
        return;
      }
      if (seen.has(name)) {
        setMessage({ tone: 'error', text: `المنطقة «${name}» مكررة — استخدم اسمًا مختلفًا.` });
        return;
      }
      seen.add(name);
      if (!Number.isFinite(lat) || !Number.isFinite(lng) || lat < 22 || lat > 32 || lng < 24 || lng > 36) {
        setMessage({
          tone: 'error',
          text: `إحداثيات «${name}» غير صحيحة — خط العرض بين 22 و32 وخط الطول بين 24 و36 (مصر).`,
        });
        return;
      }
      if (!Number.isFinite(radius) || radius <= 0 || radius > 50) {
        setMessage({ tone: 'error', text: `نطاق التوصيل في «${name}» يجب أن يكون بين 0.5 و50 كم.` });
        return;
      }
      if (!Number.isFinite(fee) || fee < 0 || !Number.isFinite(minOrder) || minOrder < 0) {
        setMessage({ tone: 'error', text: `مصاريف التوصيل والحد الأدنى في «${name}» يجب أن يكونا صفرًا أو أكثر.` });
        return;
      }
      payload.push({
        name,
        lat,
        lng,
        radius_km: radius,
        delivery_fee: fee,
        min_order: minOrder,
        active: zone.active,
      });
    }

    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const { data: written, error } = await sb
      .from('app_settings')
      .upsert({
        key: 'market_zones',
        value: { zones: payload },
        updated_at: new Date().toISOString(),
        updated_by: auth.user?.id ?? null,
      })
      .select('key');
    setBusy(false);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${NOT_WRITTEN}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text: 'تم حفظ مناطق طازة. تظهر للراكب عند التشغيل التالي أو عند سحب الشاشة الرئيسية للتحديث.',
    });
  };

  const activeCount = zones.filter((zone) => zone.active && zone.name.trim()).length;

  return (
    <>
      <PageHead
        title="مناطق طازة"
        subtitle="طازة يظهر للعميل فقط إذا كانت نقطة الالتقاء داخل إحدى المناطق المفعّلة، والتوصيل لا يخرج عن نفس المنطقة. المنطقة دائرة: مركز + نطاق بالكيلومتر + مصاريف توصيل وحد أدنى خاص بها."
      />
      {!isConfigured() ? (
        <Notice tone="warn">
          أضف <code>NEXT_PUBLIC_SUPABASE_URL</code> و<code>NEXT_PUBLIC_SUPABASE_ANON_KEY</code> في{' '}
          <code>admin/.env.local</code> لتحميل المناطق من قاعدة البيانات.
        </Notice>
      ) : null}
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      <div className="card" style={{ marginBottom: 16 }}>
        <strong>{activeCount}</strong> منطقة مفعّلة من أصل {zones.length}. المناطق غير المفعّلة تبقى محفوظة
        لكن لا تظهر للعملاء.
      </div>

      {loading ? (
        <div className="card">جارٍ تحميل المناطق…</div>
      ) : (
        <div style={{ display: 'grid', gap: 14 }}>
          {zones.map((zone, index) => (
            <div key={`${zone.name}-${index}`} className="card">
              <div style={{ display: 'flex', gap: 12, alignItems: 'center', marginBottom: 10, flexWrap: 'wrap' }}>
                <div style={{ fontWeight: 700 }}>{zone.name || `منطقة ${index + 1}`}</div>
                <label style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 'var(--fs-sm)', marginInlineStart: 'auto' }}>
                  <input
                    type="checkbox"
                    checked={zone.active}
                    onChange={(e) => patch(index, { active: e.target.checked })}
                  />
                  مفعّلة لطازة
                </label>
                <button
                  type="button"
                  className="ghost"
                  onClick={() => setZones((prev) => prev.filter((_, i) => i !== index))}
                >
                  حذف
                </button>
              </div>

              <div style={{ display: 'grid', gap: 10, gridTemplateColumns: 'repeat(auto-fit, minmax(140px, 1fr))' }}>
                <div className="field" style={{ margin: 0 }}>
                  <label>اسم المنطقة</label>
                  <input
                    value={zone.name}
                    placeholder="مثال: فيصل"
                    onChange={(e) => patch(index, { name: e.target.value })}
                  />
                </div>
                <div className="field" style={{ margin: 0 }}>
                  <label>خط العرض (lat)</label>
                  <input
                    dir="ltr"
                    value={zone.lat}
                    placeholder="30.0067"
                    onChange={(e) => patch(index, { lat: e.target.value })}
                  />
                </div>
                <div className="field" style={{ margin: 0 }}>
                  <label>خط الطول (lng)</label>
                  <input
                    dir="ltr"
                    value={zone.lng}
                    placeholder="31.1746"
                    onChange={(e) => patch(index, { lng: e.target.value })}
                  />
                </div>
                <div className="field" style={{ margin: 0 }}>
                  <label>نطاق التوصيل (كم)</label>
                  <input
                    type="number"
                    min={0.5}
                    step={0.5}
                    value={zone.radiusKm}
                    onChange={(e) => patch(index, { radiusKm: e.target.value })}
                  />
                </div>
                <div className="field" style={{ margin: 0 }}>
                  <label>مصاريف التوصيل (ج.م)</label>
                  <input
                    type="number"
                    min={0}
                    value={zone.deliveryFee}
                    onChange={(e) => patch(index, { deliveryFee: e.target.value })}
                  />
                </div>
                <div className="field" style={{ margin: 0 }}>
                  <label>الحد الأدنى للطلب (ج.م)</label>
                  <input
                    type="number"
                    min={0}
                    value={zone.minOrder}
                    onChange={(e) => patch(index, { minOrder: e.target.value })}
                  />
                </div>
              </div>
            </div>
          ))}

          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            <button
              type="button"
              className="ghost"
              onClick={() => setZones((prev) => [...prev, emptyZone()])}
            >
              + إضافة منطقة
            </button>
            {SUGGESTIONS.filter((s) => !zones.some((z) => z.name.trim() === s.name)).map((s) => (
              <button
                key={s.name}
                type="button"
                className="ghost"
                onClick={() =>
                  setZones((prev) => [
                    ...prev,
                    { ...emptyZone(), name: s.name, lat: s.lat, lng: s.lng },
                  ])
                }
              >
                + {s.name}
              </button>
            ))}
          </div>

          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            <button onClick={() => void save()} disabled={busy || loading}>
              {busy ? 'جارٍ الحفظ…' : 'حفظ مناطق طازة'}
            </button>
            <button className="ghost" disabled={busy} onClick={() => void load()}>
              إعادة التحميل من قاعدة البيانات
            </button>
          </div>
        </div>
      )}
    </>
  );
}

'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Notice, PageHead } from '@/components/ui';
import { AdvancedSettings } from '@/components/settings-advanced';

type Field = { key: string; label: string; hint: string };

const FIELDS: Field[] = [
  { key: 'primary', label: 'اللون الأساسي', hint: 'الشريط العلوي، الأزرار، التبويبات النشطة' },
  { key: 'accent', label: 'لون النجاح', hint: 'التأكيد، التسليم، الحالات المكتملة' },
  { key: 'warning', label: 'لون التحذير', hint: 'التنبيهات، المستويات، انتظار الوثائق' },
  { key: 'danger', label: 'لون الخطر والإلغاء', hint: 'الإلغاء، الشكاوى، حظر الحساب' },
  { key: 'background', label: 'خلفية الشاشات', hint: 'الخلفية العامة لكل الشاشات' },
  { key: 'surface', label: 'خلفية الكروت', hint: 'البطاقات والقوائم وأوراق الخيارات' },
  { key: 'text_primary', label: 'لون النص الأساسي', hint: 'العناوين والنصوص الأساسية' },
  { key: 'text_secondary', label: 'لون النص الثانوي', hint: 'الوصف والتفاصيل الباهتة' },
];

// Brand palette (Phase A tokens): navy primary, orange accent.
// Keep in sync with lib/core/theme/app_colors.dart and migration 0023.
const DEFAULTS: Record<string, string> = {
  primary: '#1B3A5C',
  accent: '#FF6B35',
  warning: '#F5A524',
  danger: '#E5484D',
  background: '#F5F8FB',
  surface: '#FFFFFF',
  text_primary: '#1B3A5C',
  text_secondary: '#64798B',
};

type Rules = {
  shipmentNotesMinChars: string;
  maxExtraStops: string;
  defaultPaymentMethod: 'cash' | 'wallet';
};

const RULES_DEFAULTS: Rules = {
  shipmentNotesMinChars: '10',
  maxExtraStops: '5',
  defaultPaymentMethod: 'cash',
};

type Payments = {
  vodafoneNumber: string;
  etisalatNumber: string;
  instaPayAddress: string;
  minTopUp: string;
  minWithdrawal: string;
  vodafoneEnabled: boolean;
  etisalatEnabled: boolean;
  instaPayEnabled: boolean;
};

const PAYMENTS_DEFAULTS: Payments = {
  vodafoneNumber: '01012345678',
  etisalatNumber: '01112345678',
  instaPayAddress: 'platform@instapay',
  minTopUp: '50',
  minWithdrawal: '100',
  vodafoneEnabled: true,
  etisalatEnabled: true,
  instaPayEnabled: true,
};

export default function SettingsPage() {
  const [colors, setColors] = useState<Record<string, string>>(DEFAULTS);
  const [rules, setRules] = useState<Rules>(RULES_DEFAULTS);
  const [payments, setPayments] = useState<Payments>(PAYMENTS_DEFAULTS);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const [themeRow, rulesRow, paymentsRow] = await Promise.all([
      sb.from('app_settings').select('value').eq('key', 'theme').maybeSingle(),
      sb.from('app_settings').select('value').eq('key', 'booking_rules').maybeSingle(),
      sb.from('app_settings').select('value').eq('key', 'payments').maybeSingle(),
    ]);
    if (themeRow.error) {
      setMessage({
        tone: 'error',
        text: 'تعذّر تحميل الألوان — تأكّد من تطبيق الترحيل 0012_app_settings.sql على قاعدة البيانات.',
      });
    } else if (themeRow.data?.value) {
      setColors({ ...DEFAULTS, ...(themeRow.data.value as Record<string, string>) });
    }

    const raw = (rulesRow.data?.value ?? {}) as Record<string, unknown>;
    setRules({
      shipmentNotesMinChars:
        raw.shipment_notes_min_chars != null ? String(raw.shipment_notes_min_chars) : RULES_DEFAULTS.shipmentNotesMinChars,
      maxExtraStops:
        raw.max_extra_stops != null ? String(raw.max_extra_stops) : RULES_DEFAULTS.maxExtraStops,
      defaultPaymentMethod: raw.default_payment_method === 'wallet' ? 'wallet' : 'cash',
    });
    const rawPayments = (paymentsRow.data?.value ?? {}) as Record<string, unknown>;
    const enabled = Array.isArray(rawPayments.enabled)
      ? (rawPayments.enabled as string[])
      : ['vodafone_cash', 'etisalat_cash', 'instapay'];
    setPayments({
      vodafoneNumber: String(rawPayments.vodafone_number ?? PAYMENTS_DEFAULTS.vodafoneNumber),
      etisalatNumber: String(rawPayments.etisalat_number ?? PAYMENTS_DEFAULTS.etisalatNumber),
      instaPayAddress: String(rawPayments.instapay_address ?? PAYMENTS_DEFAULTS.instaPayAddress),
      minTopUp: rawPayments.min_topup != null ? String(rawPayments.min_topup) : PAYMENTS_DEFAULTS.minTopUp,
      minWithdrawal:
        rawPayments.min_withdrawal != null
          ? String(rawPayments.min_withdrawal)
          : PAYMENTS_DEFAULTS.minWithdrawal,
      vodafoneEnabled: enabled.includes('vodafone_cash'),
      etisalatEnabled: enabled.includes('etisalat_cash'),
      instaPayEnabled: enabled.includes('instapay'),
    });
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const saveColors = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const invalid = FIELDS.filter((f) => !/^#[0-9a-fA-F]{6}$/.test(colors[f.key] ?? ''));
    if (invalid.length > 0) {
      setMessage({ tone: 'error', text: 'كل لون يجب أن يكون بصيغة HEX مثل #12A5DC.' });
      return;
    }
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const { error } = await sb.from('app_settings').upsert({
      key: 'theme',
      value: colors,
      updated_at: new Date().toISOString(),
      updated_by: auth.user?.id ?? null,
    });
    setBusy(false);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    setMessage({ tone: 'ok', text: 'تم حفظ الألوان. تظهر في تطبيق العميل والكابتن عند التشغيل التالي.' });
  };

  const saveRules = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const minChars = Number(rules.shipmentNotesMinChars || 0);
    const maxStops = Number(rules.maxExtraStops || 0);
    if (!Number.isInteger(minChars) || minChars < 1 || minChars > 200) {
      setMessage({ tone: 'error', text: 'أقل عدد حروف لتفاصيل الشحنة يجب أن يكون بين 1 و200.' });
      return;
    }
    if (!Number.isInteger(maxStops) || maxStops < 0 || maxStops > 10) {
      setMessage({ tone: 'error', text: 'عدد المحطات الإضافية يجب أن يكون بين 0 و10.' });
      return;
    }
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const { error } = await sb.from('app_settings').upsert({
      key: 'booking_rules',
      value: {
        shipment_notes_min_chars: minChars,
        max_extra_stops: maxStops,
        default_payment_method: rules.defaultPaymentMethod,
      },
      updated_at: new Date().toISOString(),
      updated_by: auth.user?.id ?? null,
    });
    setBusy(false);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر حفظ قواعد الحجز: ${error.message}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text: 'تم حفظ قواعد الحجز. يسري التغيير عند التشغيل التالي أو عند سحب الشاشة الرئيسية للتحديث.',
    });
  };

  const savePayments = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const enabled = [
      ...(payments.vodafoneEnabled ? ['vodafone_cash'] : []),
      ...(payments.etisalatEnabled ? ['etisalat_cash'] : []),
      ...(payments.instaPayEnabled ? ['instapay'] : []),
    ];
    if (enabled.length === 0) {
      setMessage({ tone: 'error', text: 'فعّل طريقة دفع واحدة على الأقل.' });
      return;
    }
    setBusy(true);
    const { error } = await sb.from('app_settings').upsert({
      key: 'payments',
      value: {
        vodafone_number: payments.vodafoneNumber.trim(),
        etisalat_number: payments.etisalatNumber.trim(),
        instapay_address: payments.instaPayAddress.trim(),
        min_topup: Number(payments.minTopUp) || 0,
        min_withdrawal: Number(payments.minWithdrawal) || 0,
        enabled,
      },
      updated_at: new Date().toISOString(),
    });
    setBusy(false);
    setMessage(
      error
        ? { tone: 'error', text: 'تعذّر حفظ أرقام الدفع.' }
        : { tone: 'ok', text: 'تم حفظ إعدادات الدفع — التطبيق يقرأها فورًا.' },
    );
  };

  return (
    <>
      <PageHead
        title="إعدادات التطبيق"
        subtitle="ألوان الهوية وقواعد الحجز في مكان واحد. كل القيم تُقرأ من جدول app_settings عند بدء التشغيل، فلا تحتاج إعادة نشر التطبيق."
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      <div className="card" style={{ marginBottom: 16 }}>
        <div
          style={{
            background: colors.primary,
            color: '#FFFFFF',
            borderRadius: 14,
            padding: '18px 20px',
            display: 'flex',
            justifyContent: 'space-between',
            alignItems: 'center',
            gap: 12,
            flexWrap: 'wrap',
          }}
        >
          <strong style={{ fontSize: 18 }}>معاينة الشريط العلوي</strong>
          <span
            style={{
              background: colors.surface,
              color: colors.text_primary,
              borderRadius: 999,
              padding: '6px 14px',
              fontSize: 13,
            }}
          >
            توصّلني — كروت بلون {colors.surface}
          </span>
          <span
            style={{
              background: colors.accent,
              color: '#FFFFFF',
              borderRadius: 999,
              padding: '6px 14px',
              fontSize: 13,
            }}
          >
            نجاح
          </span>
          <span
            style={{
              background: colors.danger,
              color: '#FFFFFF',
              borderRadius: 999,
              padding: '6px 14px',
              fontSize: 13,
            }}
          >
            إلغاء
          </span>
        </div>
      </div>

      <div className="card" style={{ marginBottom: 16 }}>
        <h2 style={{ fontSize: 16, marginTop: 0 }}>الألوان</h2>
        {loading ? (
          <p>جارٍ تحميل الألوان…</p>
        ) : (
          <div style={{ display: 'grid', gap: 14 }}>
            {FIELDS.map((field) => (
              <div
                key={field.key}
                style={{ display: 'flex', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}
              >
                <input
                  type="color"
                  aria-label={field.label}
                  value={colors[field.key] ?? DEFAULTS[field.key]}
                  onChange={(e) => setColors((prev) => ({ ...prev, [field.key]: e.target.value.toUpperCase() }))}
                  style={{ width: 52, height: 38, borderRadius: 10, border: '1px solid #dbe6ef', background: 'transparent' }}
                />
                <input
                  value={colors[field.key] ?? ''}
                  dir="ltr"
                  onChange={(e) => setColors((prev) => ({ ...prev, [field.key]: e.target.value }))}
                  style={{ width: 130, fontFamily: 'monospace' }}
                />
                <div style={{ flex: 1, minWidth: 180 }}>
                  <div style={{ fontWeight: 600 }}>{field.label}</div>
                  <div style={{ color: '#64798b', fontSize: 12 }}>{field.hint}</div>
                </div>
              </div>
            ))}
          </div>
        )}
        <div style={{ display: 'flex', gap: 8, marginTop: 18, flexWrap: 'wrap' }}>
          <button onClick={() => void saveColors()} disabled={busy || loading}>
            {busy ? 'جارٍ الحفظ…' : 'حفظ الألوان'}
          </button>
          <button
            className="ghost"
            disabled={busy}
            onClick={() => {
              setColors(DEFAULTS);
              setMessage({ tone: 'ok', text: 'تمت استعادة الألوان الافتراضية — اضغط حفظ لتطبيقها.' });
            }}
          >
            استعادة الافتراضي
          </button>
        </div>
      </div>

      <div className="card">
        <h2 style={{ fontSize: 16, marginTop: 0 }}>قواعد الحجز</h2>
        <p style={{ color: '#64798b', fontSize: 12, marginTop: 0 }}>
          توصّلني يطبّق هذه القواعد على شاشة الرحلات قبل إرسال الطلب: تفاصيل الشحنة الإلزامية للشحن والطرود،
          وعدد المحطات الإضافية المسموح به، وطريقة الدفع الافتراضية.
        </p>
        {loading ? (
          <p>جارٍ تحميل القواعد…</p>
        ) : (
          <div style={{ display: 'grid', gap: 14 }}>
            <div className="field" style={{ margin: 0 }}>
              <label>أقل عدد حروف لتفاصيل الشحنة (للشحن والطرود)</label>
              <input
                type="number"
                min={1}
                max={200}
                value={rules.shipmentNotesMinChars}
                onChange={(e) => setRules((prev) => ({ ...prev, shipmentNotesMinChars: e.target.value }))}
              />
              <div style={{ color: '#64798b', fontSize: 11, marginTop: 4 }}>
                لا يمكن للراكب إرسال طلب شحن أو طرود قبل كتابة هذا العدد من الحروف، ويظهر النص للكابتن.
              </div>
            </div>
            <div className="field" style={{ margin: 0 }}>
              <label>أقصى عدد محطات إضافية في الرحلة</label>
              <input
                type="number"
                min={0}
                max={10}
                value={rules.maxExtraStops}
                onChange={(e) => setRules((prev) => ({ ...prev, maxExtraStops: e.target.value }))}
              />
              <div style={{ color: '#64798b', fontSize: 11, marginTop: 4 }}>
                من 0 إلى 10. عند اختيار أكثر من وجهة تُحسب الأجرة بالساعة بسعر المركبة.
              </div>
            </div>
            <div className="field" style={{ margin: 0 }}>
              <label>طريقة الدفع الافتراضية</label>
              <select
                value={rules.defaultPaymentMethod}
                onChange={(e) =>
                  setRules((prev) => ({
                    ...prev,
                    defaultPaymentMethod: e.target.value === 'wallet' ? 'wallet' : 'cash',
                  }))
                }
              >
                <option value="cash">كاش</option>
                <option value="wallet">المحفظة</option>
              </select>
            </div>
          </div>
        )}
        <div style={{ display: 'flex', gap: 8, marginTop: 18, flexWrap: 'wrap' }}>
          <button onClick={() => void saveRules()} disabled={busy || loading}>
            {busy ? 'جارٍ الحفظ…' : 'حفظ قواعد الحجز'}
          </button>
          <button
            className="ghost"
            disabled={busy}
            onClick={() => {
              setRules(RULES_DEFAULTS);
              setMessage({ tone: 'ok', text: 'تمت استعادة قواعد الحجز الافتراضية — اضغط حفظ لتطبيقها.' });
            }}
          >
            استعادة الافتراضي
          </button>
        </div>
      </div>

      <div className="card">
        <h2 style={{ fontSize: 16, marginTop: 0 }}>محافظ الكاش وحدود الإيداع والسحب</h2>
        <p style={{ color: '#64798b', fontSize: 12, marginTop: 0 }}>
          الأرقام التي يحوّل إليها العملاء والكباتن. تظهر داخل شاشة الإيداع مع خطوات التحويل وإرفاق
          صورة الإيصال. الإدارة تراجع كل طلب يدويًا قبل إضافة الرصيد. خانة «مفعّل» تُظهر أو تُخفي
          طريقة الدفع بالكامل في تطبيق الراكب والكابتن (الإيداع والسحب وأرقام المكافآت).
        </p>
        {loading ? (
          <p>جارٍ تحميل الإعدادات…</p>
        ) : (
          <div style={{ display: 'grid', gap: 14 }}>
            <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 220 }}>
                <label>رقم فودافون كاش</label>
                <input
                  dir="ltr"
                  value={payments.vodafoneNumber}
                  onChange={(e) => setPayments((p) => ({ ...p, vodafoneNumber: e.target.value }))}
                />
                <label style={{ display: 'flex', gap: 6, alignItems: 'center', marginTop: 8 }}>
                  <input
                    type="checkbox"
                    checked={payments.vodafoneEnabled}
                    onChange={(e) => setPayments((p) => ({ ...p, vodafoneEnabled: e.target.checked }))}
                  />
                  مفعّل
                </label>
              </div>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 220 }}>
                <label>رقم اتصالات كاش</label>
                <input
                  dir="ltr"
                  value={payments.etisalatNumber}
                  onChange={(e) => setPayments((p) => ({ ...p, etisalatNumber: e.target.value }))}
                />
                <label style={{ display: 'flex', gap: 6, alignItems: 'center', marginTop: 8 }}>
                  <input
                    type="checkbox"
                    checked={payments.etisalatEnabled}
                    onChange={(e) => setPayments((p) => ({ ...p, etisalatEnabled: e.target.checked }))}
                  />
                  مفعّل
                </label>
              </div>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 220 }}>
                <label>عنوان إنستا باي (IPA) أو رقم الموبايل</label>
                <input
                  dir="ltr"
                  value={payments.instaPayAddress}
                  onChange={(e) => setPayments((p) => ({ ...p, instaPayAddress: e.target.value }))}
                />
                <div style={{ color: '#64798b', fontSize: 11, marginTop: 4 }}>
                  مثال: platform@instapay أو 01012345678
                </div>
                <label style={{ display: 'flex', gap: 6, alignItems: 'center', marginTop: 8 }}>
                  <input
                    type="checkbox"
                    checked={payments.instaPayEnabled}
                    onChange={(e) => setPayments((p) => ({ ...p, instaPayEnabled: e.target.checked }))}
                  />
                  مفعّل
                </label>
              </div>
            </div>
            <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 160 }}>
                <label>الحد الأدنى للإيداع (ج.م)</label>
                <input
                  type="number"
                  min={1}
                  value={payments.minTopUp}
                  onChange={(e) => setPayments((p) => ({ ...p, minTopUp: e.target.value }))}
                />
              </div>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 160 }}>
                <label>الحد الأدنى للسحب (ج.م)</label>
                <input
                  type="number"
                  min={1}
                  value={payments.minWithdrawal}
                  onChange={(e) => setPayments((p) => ({ ...p, minWithdrawal: e.target.value }))}
                />
              </div>
            </div>
          </div>
        )}
        <div style={{ display: 'flex', gap: 8, marginTop: 18 }}>
          <button onClick={() => void savePayments()} disabled={busy || loading}>
            {busy ? 'جارٍ الحفظ…' : 'حفظ إعدادات الدفع'}
          </button>
        </div>
      </div>

      <div style={{ marginTop: 16 }}>
        <AdvancedSettings />
      </div>
    </>
  );
}

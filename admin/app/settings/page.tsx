'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Notice, PageHead } from '@/components/ui';
import { AdvancedSettings } from '@/components/settings-advanced';
import { NegotiationSettingsPanel } from '@/components/settings-negotiation';
import { ServiceOrderSettings } from '@/components/settings-service-order';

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
  primary: 'var(--surface)',
  accent: 'var(--brand)',
  warning: 'var(--warning)',
  danger: 'var(--danger)',
  background: '#F5F8FB',
  surface: 'var(--on-primary)',
  text_primary: 'var(--surface)',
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

/// The three shipment settings migration 0054/0055 stores as scalars.
/// They used to be editable only with a hand-written SQL update, which made
/// «مهلة الدفع» and «نسبة المنصة» the one part of the money path an operator
/// could not change from the dashboard.
type ShipmentSettings = {
  graceMinutes: string;
  autoAssignMinutes: string;
  platformFeePercent: string;
};

const SHIPMENT_DEFAULTS: ShipmentSettings = {
  graceMinutes: '30',
  autoAssignMinutes: '5',
  platformFeePercent: '15',
};

/// `app_settings.ride_zones` — the limits that decide whether a trip is inside
/// the city, between neighbourhoods or between governorates, plus the schedule
/// window. The app reads the same row (`RideZoneSettings`).
type RideZones = {
  insideCityKm: string;
  interCityKm: string;
  intraLabel: string;
  interLabel: string;
  travelLabel: string;
  minScheduleMinutes: string;
  maxScheduleDays: string;
};

const RIDE_ZONES_DEFAULTS: RideZones = {
  insideCityKm: '25',
  interCityKm: '120',
  intraLabel: 'داخل المدينة',
  interLabel: 'بين الأحياء',
  travelLabel: 'بين المحافظات',
  minScheduleMinutes: '10',
  maxScheduleDays: '30',
};

/// `app_settings` stores these scalars as JSON numbers (`30`); a hand-written
/// row may hold a JSON string (`"30"`). Both must land in the input as `30`.
const scalar = (value: unknown, fallback: string): string => {
  if (value == null) return fallback;
  const text = String(value).trim();
  return text === '' ? fallback : text;
};

export default function SettingsPage() {
  const [colors, setColors] = useState<Record<string, string>>(DEFAULTS);
  const [rules, setRules] = useState<Rules>(RULES_DEFAULTS);
  const [payments, setPayments] = useState<Payments>(PAYMENTS_DEFAULTS);
  const [shipment, setShipment] = useState<ShipmentSettings>(SHIPMENT_DEFAULTS);
  const [rideZones, setRideZones] = useState<RideZones>(RIDE_ZONES_DEFAULTS);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const [themeRow, rulesRow, paymentsRow, shipmentRows] = await Promise.all([
      sb.from('app_settings').select('value').eq('key', 'theme').maybeSingle(),
      sb.from('app_settings').select('value').eq('key', 'booking_rules').maybeSingle(),
      sb.from('app_settings').select('value').eq('key', 'payments').maybeSingle(),
      sb
        .from('app_settings')
        .select('key, value')
        .in('key', [
          'shipment_payment_grace_minutes',
          'shipment_auto_assign_deadline_minutes',
          'shipment_platform_fee_percent',
        ]),
    ]);
    const zonesRow = await sb
      .from('app_settings')
      .select('value')
      .eq('key', 'ride_zones')
      .maybeSingle();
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
      // Older rows hold the pre-0028 names (`vodafone_cash`); the catalogue and
      // «إعدادات متقدمة» use the plain codes. Accept both so the switch reads
      // correctly whichever writer touched the row last.
      vodafoneEnabled: enabled.includes('vodafone') || enabled.includes('vodafone_cash'),
      etisalatEnabled: enabled.includes('etisalat') || enabled.includes('etisalat_cash'),
      instaPayEnabled: enabled.includes('instapay'),
    });

    const shipmentValues: Record<string, unknown> = {};
    for (const row of (shipmentRows.data ?? []) as { key: string; value: unknown }[]) {
      shipmentValues[row.key] = row.value;
    }
    setShipment({
      graceMinutes: scalar(shipmentValues.shipment_payment_grace_minutes, SHIPMENT_DEFAULTS.graceMinutes),
      autoAssignMinutes: scalar(
        shipmentValues.shipment_auto_assign_deadline_minutes,
        SHIPMENT_DEFAULTS.autoAssignMinutes,
      ),
      platformFeePercent: scalar(
        shipmentValues.shipment_platform_fee_percent,
        SHIPMENT_DEFAULTS.platformFeePercent,
      ),
    });
    const zones = (zonesRow.data?.value ?? {}) as Record<string, unknown>;
    setRideZones({
      insideCityKm: scalar(zones.inside_city_km, RIDE_ZONES_DEFAULTS.insideCityKm),
      interCityKm: scalar(zones.inter_city_km, RIDE_ZONES_DEFAULTS.interCityKm),
      intraLabel: scalar(zones.intra_label, RIDE_ZONES_DEFAULTS.intraLabel),
      interLabel: scalar(zones.inter_label, RIDE_ZONES_DEFAULTS.interLabel),
      travelLabel: scalar(zones.travel_label, RIDE_ZONES_DEFAULTS.travelLabel),
      minScheduleMinutes: scalar(zones.min_schedule_minutes, RIDE_ZONES_DEFAULTS.minScheduleMinutes),
      maxScheduleDays: scalar(zones.max_schedule_days, RIDE_ZONES_DEFAULTS.maxScheduleDays),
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
    // Keep the fifteen methods managed by «إعدادات متقدمة» and only rewrite the
    // three manual-wallet switches this card owns.
    const { data: existingRow } = await sb
      .from('app_settings')
      .select('value')
      .eq('key', 'payments')
      .maybeSingle();
    const existingValue = (existingRow?.value ?? {}) as Record<string, unknown>;
    const existingEnabled = Array.isArray(existingValue.enabled)
      ? (existingValue.enabled as string[])
      : [];
    // This card owns three of the fifteen switches. It used to write the legacy
    // `vodafone_cash` / `etisalat_cash` names, which left the array holding both
    // the old and the new code for the same method while «إعدادات متقدمة» wrote
    // the plain ones. Normalise first, then flip only this card's three.
    const aliases: Record<string, string> = { vodafone_cash: 'vodafone', etisalat_cash: 'etisalat' };
    const enabledSet = new Set<string>(
      existingEnabled.map((code) => aliases[code] ?? code),
    );
    const setSwitch = (code: string, on: boolean) => {
      if (on) enabledSet.add(code);
      else enabledSet.delete(code);
    };
    setSwitch('vodafone', payments.vodafoneEnabled);
    setSwitch('etisalat', payments.etisalatEnabled);
    setSwitch('instapay', payments.instaPayEnabled);
    const enabled = [...enabledSet];
    setBusy(true);
    const { error } = await sb.from('app_settings').upsert({
      key: 'payments',
      value: {
        ...existingValue,
        vodafone_number: payments.vodafoneNumber.trim(),
        etisalat_number: payments.etisalatNumber.trim(),
        instapay_address: payments.instaPayAddress.trim(),
        min_topup: Number(payments.minTopUp) || 0,
        min_withdrawal: Number(payments.minWithdrawal) || 0,
        enabled,
      },
      // The app reads the payment_* columns first, so the three switches must
      // reach the mirror columns too or this card would stop working.
      payment_vodafone: payments.vodafoneEnabled,
      payment_etisalat: payments.etisalatEnabled,
      payment_instapay: payments.instaPayEnabled,
      updated_at: new Date().toISOString(),
    });
    setBusy(false);
    setMessage(
      error
        ? { tone: 'error', text: 'تعذّر حفظ أرقام الدفع.' }
        : { tone: 'ok', text: 'تم حفظ إعدادات الدفع — التطبيق يقرأها فورًا.' },
    );
  };

  const saveRideZones = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const inside = Number(rideZones.insideCityKm);
    const inter = Number(rideZones.interCityKm);
    const minMinutes = Number(rideZones.minScheduleMinutes);
    const maxDays = Number(rideZones.maxScheduleDays);
    if (!Number.isFinite(inside) || inside < 1 || inside > 200) {
      setMessage({ tone: 'error', text: 'حد داخل المدينة يجب أن يكون بين 1 و200 كم.' });
      return;
    }
    if (!Number.isFinite(inter) || inter <= inside || inter > 1000) {
      setMessage({ tone: 'error', text: 'حد بين المحافظات يجب أن يكون أكبر من حد داخل المدينة وحتى 1000 كم.' });
      return;
    }
    if (!Number.isInteger(minMinutes) || minMinutes < 1 || minMinutes > 180) {
      setMessage({ tone: 'error', text: 'أقل مهلة للجدولة يجب أن تكون بين 1 و180 دقيقة.' });
      return;
    }
    if (!Number.isInteger(maxDays) || maxDays < 1 || maxDays > 90) {
      setMessage({ tone: 'error', text: 'أقصى مدة للجدولة يجب أن تكون بين 1 و90 يومًا.' });
      return;
    }
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const { error } = await sb.from('app_settings').upsert({
      key: 'ride_zones',
      value: {
        inside_city_km: inside,
        inter_city_km: inter,
        intra_label: rideZones.intraLabel.trim() || RIDE_ZONES_DEFAULTS.intraLabel,
        inter_label: rideZones.interLabel.trim() || RIDE_ZONES_DEFAULTS.interLabel,
        travel_label: rideZones.travelLabel.trim() || RIDE_ZONES_DEFAULTS.travelLabel,
        min_schedule_minutes: minMinutes,
        max_schedule_days: maxDays,
      },
      updated_at: new Date().toISOString(),
      updated_by: auth.user?.id ?? null,
    });
    setBusy(false);
    setMessage(
      error
        ? { tone: 'error', text: `تعذّر حفظ نطاق الرحلات: ${error.message}` }
        : { tone: 'ok', text: 'تم حفظ نطاق الرحلات — يظهر في شاشة الحجز بعد التحديث.' },
    );
  };

  const saveShipment = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const grace = Number(shipment.graceMinutes);
    const autoAssign = Number(shipment.autoAssignMinutes);
    const fee = Number(shipment.platformFeePercent);
    if (!Number.isInteger(grace) || grace < 1 || grace > 1440) {
      setMessage({ tone: 'error', text: 'مهلة الدفع يجب أن تكون بين 1 و1440 دقيقة.' });
      return;
    }
    if (!Number.isInteger(autoAssign) || autoAssign < 1 || autoAssign > 120) {
      setMessage({ tone: 'error', text: 'مهلة الإسناد التلقائي يجب أن تكون بين 1 و120 دقيقة.' });
      return;
    }
    if (!Number.isFinite(fee) || fee < 0 || fee > 50) {
      setMessage({ tone: 'error', text: 'نسبة المنصة يجب أن تكون بين 0 و50٪.' });
      return;
    }
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const updatedAt = new Date().toISOString();
    const updatedBy = auth.user?.id ?? null;
    const rows = [
      { key: 'shipment_payment_grace_minutes', value: grace },
      { key: 'shipment_auto_assign_deadline_minutes', value: autoAssign },
      { key: 'shipment_platform_fee_percent', value: fee },
    ].map((row) => ({ ...row, updated_at: updatedAt, updated_by: updatedBy }));
    const { error } = await sb.from('app_settings').upsert(rows, { onConflict: 'key' });
    setBusy(false);
    setMessage(
      error
        ? { tone: 'error', text: `تعذّر حفظ إعدادات الشحن: ${error.message}` }
        : { tone: 'ok', text: 'تم حفظ إعدادات الشحن — تسري على الشحنات الجديدة.' },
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
          <h2 style={{ fontSize: 16, marginTop: 0 }}>إعدادات توصيل الركاب</h2>
          <p style={{ color: 'var(--muted)', fontSize: 12, marginTop: 0 }}>
            قواعد الحجز والركاب: عدد المحطات الإضافية، طريقة الدفع الافتراضية، والحد الأدنى لتفاصيل الشحنة.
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
              </div>
              <div className="field" style={{ margin: 0 }}>
                <label>عدد المحطات الإضافية المسموح بها</label>
                <input
                  type="number"
                  min={0}
                  max={10}
                  value={rules.maxExtraStops}
                  onChange={(e) => setRules((prev) => ({ ...prev, maxExtraStops: e.target.value }))}
                />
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
                  <option value="wallet">محفظة</option>
                </select>
              </div>
              <button type="button" onClick={() => void saveRules()} disabled={busy || loading}>
                {busy ? 'جارٍ الحفظ…' : 'حفظ قواعد الحجز'}
              </button>
            </div>
          )}
        </div>

        <>
          <div className="card" style={{ marginBottom: 16 }}>
        <div
          style={{
            background: colors.primary,
            color: 'var(--on-primary)',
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
            عمهم — كروت بلون {colors.surface}
          </span>
          <span
            style={{
              background: colors.accent,
              color: 'var(--on-primary)',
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
              color: 'var(--on-primary)',
              borderRadius: 999,
              padding: '6px 14px',
              fontSize: 13,
            }}
          >
            إلغاء
          </span>
        </div>
      </div>

      <ServiceOrderSettings />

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
                  style={{ width: 52, height: 38, borderRadius: 10, border: '1px solid var(--border)', background: 'transparent' }}
                />
                <input
                  value={colors[field.key] ?? ''}
                  dir="ltr"
                  onChange={(e) => setColors((prev) => ({ ...prev, [field.key]: e.target.value }))}
                  style={{ width: 130, fontFamily: 'monospace' }}
                />
                <div style={{ flex: 1, minWidth: 180 }}>
                  <div style={{ fontWeight: 600 }}>{field.label}</div>
                  <div style={{ color: 'var(--muted)', fontSize: 12 }}>{field.hint}</div>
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

      <div className="card" style={{ marginTop: 16 }} data-testid="ride-zones-card">
        <h2 style={{ fontSize: 16, marginTop: 0 }}>نطاق الرحلات والجدولة</h2>
        <p style={{ color: 'var(--muted)', fontSize: 12, marginTop: 0 }}>
          هذه القيم تحدد وصف المسار في شاشة الحجز وخيار «من الخريطة»: داخل المدينة، بين الأحياء، بين المحافظات.
          الحدود بالكيلومتر تُستخدم عندما لا تتوفر بيانات المنطقة، وتُقرأ من <code>ride_zones</code>.
        </p>
        {loading ? (
          <p>جارٍ تحميل القيم…</p>
        ) : (
          <div style={{ display: 'grid', gap: 14 }}>
            <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 200 }}>
                <label htmlFor="zones-inside">حد داخل المدينة (كم)</label>
                <input
                  id="zones-inside"
                  type="number"
                  min={1}
                  max={200}
                  value={rideZones.insideCityKm}
                  onChange={(e) => setRideZones((prev) => ({ ...prev, insideCityKm: e.target.value }))}
                />
                <div style={{ color: 'var(--muted)', fontSize: 11, marginTop: 4 }}>
                  المسافة حتى هذا الحد تُحسب «{(rideZones.intraLabel || RIDE_ZONES_DEFAULTS.intraLabel).trim()}».
                </div>
              </div>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 200 }}>
                <label htmlFor="zones-inter">حد بين المحافظات (كم)</label>
                <input
                  id="zones-inter"
                  type="number"
                  min={1}
                  max={1000}
                  value={rideZones.interCityKm}
                  onChange={(e) => setRideZones((prev) => ({ ...prev, interCityKm: e.target.value }))}
                />
                <div style={{ color: 'var(--muted)', fontSize: 11, marginTop: 4 }}>
                  ما بين الحدين «{(rideZones.interLabel || RIDE_ZONES_DEFAULTS.interLabel).trim()}»، وما فوقه «
                  {(rideZones.travelLabel || RIDE_ZONES_DEFAULTS.travelLabel).trim()}».
                </div>
              </div>
            </div>
            <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 180 }}>
                <label htmlFor="zones-intra-label">اسم نطاق داخل المدينة</label>
                <input
                  id="zones-intra-label"
                  value={rideZones.intraLabel}
                  onChange={(e) => setRideZones((prev) => ({ ...prev, intraLabel: e.target.value }))}
                />
              </div>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 180 }}>
                <label htmlFor="zones-inter-label">اسم نطاق بين الأحياء</label>
                <input
                  id="zones-inter-label"
                  value={rideZones.interLabel}
                  onChange={(e) => setRideZones((prev) => ({ ...prev, interLabel: e.target.value }))}
                />
              </div>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 180 }}>
                <label htmlFor="zones-travel-label">اسم نطاق بين المحافظات</label>
                <input
                  id="zones-travel-label"
                  value={rideZones.travelLabel}
                  onChange={(e) => setRideZones((prev) => ({ ...prev, travelLabel: e.target.value }))}
                />
              </div>
            </div>
            <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 200 }}>
                <label htmlFor="zones-min-schedule">أقل مهلة للجدولة (دقيقة)</label>
                <input
                  id="zones-min-schedule"
                  type="number"
                  min={1}
                  max={180}
                  value={rideZones.minScheduleMinutes}
                  onChange={(e) => setRideZones((prev) => ({ ...prev, minScheduleMinutes: e.target.value }))}
                />
              </div>
              <div className="field" style={{ margin: 0, flex: 1, minWidth: 200 }}>
                <label htmlFor="zones-max-days">أقصى مدة للجدولة (يوم)</label>
                <input
                  id="zones-max-days"
                  type="number"
                  min={1}
                  max={90}
                  value={rideZones.maxScheduleDays}
                  onChange={(e) => setRideZones((prev) => ({ ...prev, maxScheduleDays: e.target.value }))}
                />
              </div>
            </div>
          </div>
        )}
        <div style={{ display: 'flex', gap: 8, marginTop: 18, flexWrap: 'wrap' }}>
          <button
            type="button"
            data-testid="ride-zones-save"
            onClick={() => void saveRideZones()}
            disabled={busy || loading}
          >
            {busy ? 'جارٍ الحفظ…' : 'حفظ نطاق الرحلات'}
          </button>
          <button
            type="button"
            className="ghost"
            disabled={busy}
            onClick={() => {
              setRideZones(RIDE_ZONES_DEFAULTS);
              setMessage({ tone: 'ok', text: 'تمت استعادة القيم الافتراضية للنطاقات — اضغط حفظ لتطبيقها.' });
            }}
          >
            استعادة الافتراضي
          </button>
        </div>
      </div>

      <div className="card">
        <h2 style={{ fontSize: 16, marginTop: 0 }}>قواعد الحجز</h2>
        <p style={{ color: 'var(--muted)', fontSize: 12, marginTop: 0 }}>
          عمهم يطبّق هذه القواعد على شاشة الرحلات قبل إرسال الطلب: تفاصيل الشحنة الإلزامية للشحن والطرود،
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
              <div style={{ color: 'var(--muted)', fontSize: 11, marginTop: 4 }}>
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
              <div style={{ color: 'var(--muted)', fontSize: 11, marginTop: 4 }}>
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
        <p style={{ color: 'var(--muted)', fontSize: 12, marginTop: 0 }}>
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
                <div style={{ color: 'var(--muted)', fontSize: 11, marginTop: 4 }}>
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

      <div className="card" style={{ marginTop: 16 }}>
        <h2 style={{ fontSize: 16, marginTop: 0 }}>إعدادات الشحن</h2>
        <p style={{ color: 'var(--muted)', fontSize: 12, marginTop: 0 }}>
          القيم الثلاث التي تحكم مسار الشحنة: مهلة دفع الكابتن، مهلة الإسناد التلقائي، ونسبة
          منصة عمهم من كل شحنة. تُقرأ من <code>app_settings</code> وتُطبَّق داخل
          <code>captain_accept_shipment</code> و<code>captain_collect_cod</code>.
        </p>
        {loading ? (
          <p>جارٍ تحميل إعدادات الشحن…</p>
        ) : (
          <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
            <div className="field" style={{ margin: 0, flex: 1, minWidth: 200 }}>
              <label htmlFor="shipment-grace">مهلة دفع الكابتن (دقيقة)</label>
              <input
                id="shipment-grace"
                type="number"
                min={1}
                max={1440}
                value={shipment.graceMinutes}
                onChange={(e) => setShipment((prev) => ({ ...prev, graceMinutes: e.target.value }))}
              />
              <div style={{ color: 'var(--muted)', fontSize: 11, marginTop: 4 }}>
                بعد قبول الشحنة برصيد غير كافٍ، يُمنح الكابتن هذه المدة لتعبئة المحفظة قبل إلغاء
                الإسناد. الافتراضي 30.
              </div>
            </div>
            <div className="field" style={{ margin: 0, flex: 1, minWidth: 200 }}>
              <label htmlFor="shipment-auto-assign">مهلة الإسناد التلقائي (دقيقة)</label>
              <input
                id="shipment-auto-assign"
                type="number"
                min={1}
                max={120}
                value={shipment.autoAssignMinutes}
                onChange={(e) =>
                  setShipment((prev) => ({ ...prev, autoAssignMinutes: e.target.value }))
                }
              />
              <div style={{ color: 'var(--muted)', fontSize: 11, marginTop: 4 }}>
                المهلة قبل أن تُعاد الشحنة إلى المزاد بعد انتهاء مهلة الدفع. الافتراضي 5.
              </div>
            </div>
            <div className="field" style={{ margin: 0, flex: 1, minWidth: 200 }}>
              <label htmlFor="shipment-platform-fee">نسبة المنصة (٪)</label>
              <input
                id="shipment-platform-fee"
                type="number"
                min={0}
                max={50}
                step="0.5"
                value={shipment.platformFeePercent}
                onChange={(e) =>
                  setShipment((prev) => ({ ...prev, platformFeePercent: e.target.value }))
                }
              />
              <div style={{ color: 'var(--muted)', fontSize: 11, marginTop: 4 }}>
                تُخصم من تحصيل الدفع عند التسليم (COD). الافتراضي 15.
              </div>
            </div>
          </div>
        )}
        <div style={{ display: 'flex', gap: 8, marginTop: 18, flexWrap: 'wrap' }}>
          <button
            data-testid="shipment-settings-save"
            onClick={() => void saveShipment()}
            disabled={busy || loading}
          >
            {busy ? 'جارٍ الحفظ…' : 'حفظ إعدادات الشحن'}
          </button>
          <button
            className="ghost"
            disabled={busy}
            onClick={() => {
              setShipment(SHIPMENT_DEFAULTS);
              setMessage({ tone: 'ok', text: 'تمت استعادة إعدادات الشحن الافتراضية — اضغط حفظ لتطبيقها.' });
            }}
          >
            استعادة الافتراضي
          </button>
        </div>
      </div>

      <div style={{ marginTop: 16 }}>
        <AdvancedSettings />
      </div>

      <div style={{ marginTop: 16 }}>
        <NegotiationSettingsPanel />
      </div>
        </>
    </>
  );
}

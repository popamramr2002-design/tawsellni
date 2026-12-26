'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Notice, PageHead } from '@/components/ui';
import { AdvancedSettings } from '@/components/settings-advanced';
import { NegotiationSettingsPanel } from '@/components/settings-negotiation';
import { ServiceOrderSettings } from '@/components/settings-service-order';
import { PhotoArchive } from '@/components/photo-archive';

type ThemeChoice = { id: string; nameAr: string; nameEn: string; primary: string; background: string };

// The five themes the app ships, in the order its picker shows them.
// Keep in sync with lib/core/theme/theme_tokens.dart (ThemeRegistry.all).
const THEMES: ThemeChoice[] = [
  { id: 'green', nameAr: 'أخضر طازج', nameEn: 'Fresh Green', primary: '#1A6B49', background: '#F1F4EF' },
  { id: 'mocha', nameAr: 'موكا دافئة', nameEn: 'Warm Mocha', primary: '#52382A', background: '#F1EBE0' },
  { id: 'olive', nameAr: 'زيتون هادئ', nameEn: 'Calm Olive', primary: '#46542A', background: '#EDEBDE' },
  { id: 'aubergine', nameAr: 'ليل أرجواني', nameEn: 'Aubergine Night', primary: '#4C2A4A', background: '#F0EAEF' },
  { id: 'stone', nameAr: 'حجر بارد', nameEn: 'Cool Stone', primary: '#34404A', background: '#EAEEEF' },
];

// ThemeRegistry.defaultId in the app.
const THEME_DEFAULT = 'green';

/// The numeral system the whole app prints in. One value, one reader
/// (`Numbers` in the Flutter app); this card is the only place it is set.
const NUMBER_SYSTEMS = [
  { id: 'latin', nameAr: '12345', hint: 'أرقام إنجليزية — الفاصلة العشرية نقطة' },
  { id: 'arabic', nameAr: '١٢٣٤٥', hint: 'أرقام عربية — الفاصلة العشرية ٫' },
] as const;

const themeById = (id: string): ThemeChoice => THEMES.find((t) => t.id === id) ?? THEMES[0];

type Rules = {
  shipmentNotesMinChars: string;
  maxExtraStops: string;
  maxSavedAddresses: string;
  defaultPaymentMethod: 'cash' | 'wallet';
};

const RULES_DEFAULTS: Rules = {
  shipmentNotesMinChars: '10',
  maxExtraStops: '5',
  maxSavedAddresses: '3',
  defaultPaymentMethod: 'cash',
};

type Payments = {
  vodafoneNumber: string;
  etisalatNumber: string;
  instaPayAddress: string;
  minTopUp: string;
  vodafoneEnabled: boolean;
  etisalatEnabled: boolean;
  instaPayEnabled: boolean;
};

const PAYMENTS_DEFAULTS: Payments = {
  vodafoneNumber: '01012345678',
  etisalatNumber: '01112345678',
  instaPayAddress: 'platform@instapay',
  minTopUp: '50',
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
  const [themeId, setThemeId] = useState<string>(THEME_DEFAULT);
  const [themeValue, setThemeValue] = useState<Record<string, unknown>>({});
  const [numberSystem, setNumberSystem] = useState<string>('latin');
  const [rules, setRules] = useState<Rules>(RULES_DEFAULTS);
  const [payments, setPayments] = useState<Payments>(PAYMENTS_DEFAULTS);
  const [shipment, setShipment] = useState<ShipmentSettings>(SHIPMENT_DEFAULTS);
  const [rideZones, setRideZones] = useState<RideZones>(RIDE_ZONES_DEFAULTS);
  const [photoRetentionDays, setPhotoRetentionDays] = useState<string>('90');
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
    const numberRow = await sb
      .from('app_settings')
      .select('value')
      .eq('key', 'number_system')
      .maybeSingle();
    const retentionRow = await sb
      .from('app_settings')
      .select('value')
      .eq('key', 'photo_original_retention_days')
      .maybeSingle();
    setPhotoRetentionDays(scalar(retentionRow.data?.value, '90'));
    const storedSystem = (numberRow.data?.value ?? null) as unknown;
    const systemValue =
      typeof storedSystem === 'string'
        ? storedSystem
        : storedSystem && typeof storedSystem === 'object'
          ? String((storedSystem as Record<string, unknown>).system ?? '')
          : '';
    setNumberSystem(systemValue === 'arabic' ? 'arabic' : 'latin');

    if (themeRow.error) {
      setMessage({
        tone: 'error',
        text: 'تعذّر تحميل السمة — تأكّد من تطبيق الترحيل 0012_app_settings.sql على قاعدة البيانات.',
      });
    } else if (themeRow.data?.value) {
      const value = themeRow.data.value as Record<string, unknown>;
      setThemeValue(value);
      const stored = value.theme_id;
      setThemeId(
        typeof stored === 'string' && THEMES.some((t) => t.id === stored) ? stored : THEME_DEFAULT,
      );
    }

    const raw = (rulesRow.data?.value ?? {}) as Record<string, unknown>;
    setRules({
      shipmentNotesMinChars:
        raw.shipment_notes_min_chars != null ? String(raw.shipment_notes_min_chars) : RULES_DEFAULTS.shipmentNotesMinChars,
      maxExtraStops:
        raw.max_extra_stops != null ? String(raw.max_extra_stops) : RULES_DEFAULTS.maxExtraStops,
      maxSavedAddresses:
        raw.max_saved_addresses != null
          ? String(raw.max_saved_addresses)
          : RULES_DEFAULTS.maxSavedAddresses,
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

  const saveTheme = async () => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const { error } = await sb.from('app_settings').upsert({
      key: 'theme',
      // Spread first: a save must not drop keys another writer owns.
      value: { ...themeValue, theme_id: themeId },
      updated_at: new Date().toISOString(),
      updated_by: auth.user?.id ?? null,
    });
    setBusy(false);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    setThemeValue((prev) => ({ ...prev, theme_id: themeId }));
    setMessage({
      tone: 'ok',
      text: `تم حفظ السمة: ${themeById(themeId).nameAr}. تظهر في التطبيق عند التشغيل التالي.`,
    });
  };

  const saveNumberSystem = async () => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const { error } = await sb.from('app_settings').upsert({
      key: 'number_system',
      value: numberSystem,
      updated_at: new Date().toISOString(),
      updated_by: auth.user?.id ?? null,
    });
    setBusy(false);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text: `تم حفظ نظام الأرقام: ${numberSystem === 'arabic' ? '١٢٣٤٥' : '12345'}. يظهر في التطبيق عند التشغيل التالي.`,
    });
  };

  const saveRules = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const minChars = Number(rules.shipmentNotesMinChars || 0);
    const maxStops = Number(rules.maxExtraStops || 0);
    const maxAddresses = Number(rules.maxSavedAddresses || 0);
    if (!Number.isInteger(minChars) || minChars < 1 || minChars > 200) {
      setMessage({ tone: 'error', text: 'أقل عدد حروف لتفاصيل الشحنة يجب أن يكون بين 1 و200.' });
      return;
    }
    if (!Number.isInteger(maxStops) || maxStops < 0 || maxStops > 10) {
      setMessage({ tone: 'error', text: 'عدد المحطات الإضافية يجب أن يكون بين 0 و10.' });
      return;
    }
    if (!Number.isInteger(maxAddresses) || maxAddresses < 1 || maxAddresses > 20) {
      setMessage({ tone: 'error', text: 'أقصى عدد عناوين محفوظة يجب أن يكون بين 1 و20.' });
      return;
    }
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    // Read-modify-write, not replace: this card owns four keys of `booking_rules`
    // and used to overwrite the whole object, which silently dropped any key it
    // did not know about (`geocoder_host`, for one) every time it saved.
    const { data: currentRow } = await sb
      .from('app_settings')
      .select('value')
      .eq('key', 'booking_rules')
      .maybeSingle();
    const currentValue = (currentRow?.value ?? {}) as Record<string, unknown>;
    const { error } = await sb.from('app_settings').upsert({
      key: 'booking_rules',
      value: {
        ...currentValue,
        shipment_notes_min_chars: minChars,
        max_extra_stops: maxStops,
        max_saved_addresses: maxAddresses,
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
        ? { tone: 'error', text: `تعذّر حفظ أرقام الدفع: ${error.message}` }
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

  /// How long the private original of a kitchen photo is kept. 0 keeps it.
  const savePhotoRetention = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const days = Number(photoRetentionDays);
    if (!Number.isInteger(days) || days < 0 || days > 3650) {
      setMessage({ tone: 'error', text: 'مدة الاحتفاظ بالأصل يجب أن تكون بين 0 و3650 يوم (0 = من غير حذف).' });
      return;
    }
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const { error } = await sb.from('app_settings').upsert(
      {
        key: 'photo_original_retention_days',
        value: days,
        updated_at: new Date().toISOString(),
        updated_by: auth.user?.id ?? null,
      },
      { onConflict: 'key' },
    );
    setBusy(false);
    setMessage(
      error
        ? { tone: 'error', text: `تعذّر الحفظ: ${error.message}` }
        : {
            tone: 'ok',
            text:
              days === 0
                ? 'تم الحفظ — الأصول هتتحفظ من غير حذف.'
                : `تم الحفظ — الأصل هيتشال بعد ${days} يوم من الرفع، والنسخة العامة تفضل زي ما هي.`,
          },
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
        subtitle="سمة التطبيق وقواعد الحجز في مكان واحد. كل القيم تُقرأ من جدول app_settings عند بدء التشغيل، فلا تحتاج إعادة نشر التطبيق."
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      <div className="card" style={{ marginBottom: 16 }} data-testid="theme-picker-card">
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>سمة التطبيق</h2>
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
          السمة تحدد لوحة الألوان كاملة، الفاتحة والداكنة، في تطبيق العميل والكابتن. يحفظ الزر
          <code> theme_id </code> في صف <code>theme</code>، وهو المفتاح الوحيد الذي يقرأه التطبيق عند التشغيل.
        </p>
        {loading ? (
          <p>جارٍ تحميل السمة…</p>
        ) : (
          <div style={{ display: 'grid', gap: 10 }}>
            {THEMES.map((theme) => (
              <label
                key={theme.id}
                style={{
                  display: 'flex',
                  alignItems: 'center',
                  gap: 12,
                  cursor: 'pointer',
                  padding: '8px 10px',
                  borderRadius: 10,
                  border: themeId === theme.id ? '1px solid var(--brand)' : '1px solid var(--border)',
                }}
              >
                <input
                  type="radio"
                  name="theme_id"
                  value={theme.id}
                  checked={themeId === theme.id}
                  onChange={() => setThemeId(theme.id)}
                />
                <span
                  aria-hidden
                  style={{
                    display: 'inline-flex',
                    width: 46,
                    height: 28,
                    borderRadius: 8,
                    overflow: 'hidden',
                    border: '1px solid var(--border)',
                  }}
                >
                  <span style={{ flex: 1, background: theme.background }} />
                  <span style={{ flex: 1, background: theme.primary }} />
                </span>
                <span style={{ fontWeight: 600 }}>{theme.nameAr}</span>
                <span style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)' }}>
                  {theme.nameEn} · {theme.id}
                </span>
              </label>
            ))}
          </div>
        )}
        <div
          style={{
            marginTop: 16,
            background: themeById(themeId).primary,
            color: '#FFFFFF',
            borderRadius: 12,
            padding: '14px 18px',
            display: 'flex',
            justifyContent: 'space-between',
            alignItems: 'center',
            gap: 12,
            flexWrap: 'wrap',
          }}
        >
          <strong>معاينة: {themeById(themeId).nameAr}</strong>
          <span style={{ fontSize: 'var(--fs-xs)', opacity: 0.85 }}>الشريط العلوي والأزرار بهذا اللون</span>
        </div>
        <div style={{ display: 'flex', gap: 8, marginTop: 18, flexWrap: 'wrap' }}>
          <button onClick={() => void saveTheme()} disabled={busy || loading}>
            {busy ? 'جارٍ الحفظ…' : 'حفظ السمة'}
          </button>
        </div>
      </div>

      <ServiceOrderSettings />

      <div className="card" style={{ marginBottom: 16 }} data-testid="number-system-card">
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>نظام الأرقام</h2>
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
          الأرقام في التطبيق كله — المبالغ، المسافات، النسب، العدادات والتواريخ — تُكتب بنظام واحد.
          يحفظ الزر صف <code> number_system </code> في <code>app_settings</code>، وهو المفتاح الوحيد
          الذي يقرأه التطبيق. أرقام الهاتف وأكواد التحقق وأرقام الطلبات تبقى كما هي دائمًا.
        </p>
        {loading ? (
          <p>جارٍ تحميل النظام…</p>
        ) : (
          <div style={{ display: 'grid', gap: 10 }}>
            {NUMBER_SYSTEMS.map((system) => (
              <label
                key={system.id}
                style={{
                  display: 'flex',
                  alignItems: 'center',
                  gap: 12,
                  cursor: 'pointer',
                  padding: '8px 10px',
                  borderRadius: 10,
                  border:
                    numberSystem === system.id ? '1px solid var(--brand)' : '1px solid var(--border)',
                }}
              >
                <input
                  type="radio"
                  name="number_system"
                  value={system.id}
                  checked={numberSystem === system.id}
                  onChange={() => setNumberSystem(system.id)}
                />
                <strong style={{ fontSize: 'var(--fs-lg)' }}>{system.nameAr}</strong>
                <span style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)' }}>{system.hint}</span>
              </label>
            ))}
          </div>
        )}
        <div style={{ display: 'flex', gap: 8, marginTop: 18, flexWrap: 'wrap' }}>
          <button onClick={() => void saveNumberSystem()} disabled={busy || loading}>
            {busy ? 'جارٍ الحفظ…' : 'حفظ نظام الأرقام'}
          </button>
        </div>
      </div>

      <div className="card" style={{ marginTop: 16 }} data-testid="ride-zones-card">
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>نطاق الرحلات والجدولة</h2>
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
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
                <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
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
                <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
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
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>قواعد الحجز</h2>
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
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
              <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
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
              <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
                من 0 إلى 10. عند اختيار أكثر من وجهة تُحسب الأجرة بالساعة بسعر المركبة.
              </div>
            </div>
            <div className="field" style={{ margin: 0 }}>
              <label>أقصى عدد عناوين محفوظة للحساب</label>
              <input
                type="number"
                min={1}
                max={20}
                value={rules.maxSavedAddresses}
                onChange={(e) =>
                  setRules((prev) => ({ ...prev, maxSavedAddresses: e.target.value }))
                }
              />
              <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
                من 1 إلى 20. الرقم ده هو اللي بيظهر في «الحد الأقصى … عناوين» جوه التطبيق، ومفيش رقم
                مكتوب في الكود.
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
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>محافظ الكاش وحدود الإيداع والسحب</h2>
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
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
                <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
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
                <div className="text-xs text-muted" style={{ paddingTop: 8 }}>
                  يُدار من «إعدادات التطبيق» ← المحفظة: صف <code>min_withdrawal</code> الوحيد.
                  الحقل القديم هنا كان نسخة تانية — الرقم اللي كان بيتطبّق فعلًا هو رقم الإعدادات.
                </div>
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
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>إعدادات الشحن</h2>
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
          القيم الثلاث التي تحكم مسار الشحنة: مهلة دفع الكابتن، مهلة الإسناد التلقائي، ونسبة
          منصة عمهم من كل شحنة. تُقرأ من <code>app_settings</code> وتُطبَّق داخل
          {' '}<code>captain_accept_shipment</code> و<code>captain_collect_cod</code>.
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
              <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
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
              <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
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
              <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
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
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>أصول صور المطابخ</h2>
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
          كل صورة مطبخ أو صنف بتتحفظ مرتين: نسخة عامة العملاء بيشوفوها (1600 بكسل، من غير
          بيانات)، وأصل كامل بإحداثياته في bucket خاص الأدمن بس يفتحه. الأصل للتحقق، فبيتشال
          بعد المدة دي ويفضل الصف بيقول إنه اتمسح. <code>0</code> معناها من غير حذف.
        </p>
        {loading ? (
          <p>جارٍ تحميل المدة…</p>
        ) : (
          <div className="row" style={{ gap: 12, flexWrap: 'wrap' }}>
            <div className="field" style={{ margin: 0, flex: 1, minWidth: 200 }}>
              <label htmlFor="photo-retention-days">مدة الاحتفاظ بالأصل (يوم)</label>
              <input
                id="photo-retention-days"
                type="number"
                min={0}
                max={3650}
                value={photoRetentionDays}
                onChange={(e) => setPhotoRetentionDays(e.target.value)}
              />
              <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)', marginTop: 4 }}>
                الافتراضي 90. التنظيف بيشتغل كل يوم 3:30 صباحًا، والأصل بيتمسح من الـbucket
                نفسه مش الصف بس.
              </div>
            </div>
          </div>
        )}
        <div className="row" style={{ gap: 8, marginTop: 12 }}>
          <button
            className="btn"
            type="button"
            onClick={() => void savePhotoRetention()}
            disabled={busy || loading}
          >
            {busy ? 'جارٍ الحفظ…' : 'حفظ المدة'}
          </button>
        </div>

        <h3 style={{ fontSize: 'var(--fs-sm)', marginTop: 20, marginBottom: 4 }}>أرشيف الشهور</h3>
        <PhotoArchive />
      </div>

      <div style={{ marginTop: 16 }}>
        <AdvancedSettings />
      </div>

      <div style={{ marginTop: 16 }}>
        <NegotiationSettingsPanel />
      </div>
    </>
  );
}

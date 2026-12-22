'use client';

import { useEffect, useState } from 'react';
import {
  Badge,
  ErrorState,
  Field,
  NotWired,
  Panel,
  Skeleton,
  Toggle,
  btnCls,
  cx,
  ghostCls,
  inputCls,
} from '@/components/kit';
import { useToast } from '@/components/toast';
import {
  ADMIN_ACCENT_DEFAULT,
  FEATURE_FLAGS,
  FONT_FAMILIES,
  PAYMENT_METHODS,
  TIER_COLOR_DEFAULTS,
} from '@/lib/constants';
import { readSetting, requireClient, updateSettingsRow, writeSetting } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type Notifications = { sms: boolean; email: boolean; push: boolean };
const NOTIFICATIONS_DEFAULT: Notifications = { sms: true, email: false, push: true };

type Loaded = {
  theme: Record<string, unknown> | null;
  flags: Record<string, boolean>;
  methods: Record<string, boolean>;
  notifications: Notifications;
};

const loadAdvanced = async (): Promise<Loaded> => {
  const sb = requireClient();
  const [theme, flags, methods, notifications] = await Promise.all([
    sb
      .from('app_settings')
      .select(
        'key, value, font_family, font_scale, font_size_preset, tier_color_intra, tier_color_inter, tier_color_travel, admin_accent_color',
      )
      .eq('key', 'theme')
      .maybeSingle(),
    sb
      .from('app_settings')
      .select('key, value')
      .in('key', FEATURE_FLAGS.map((flag) => flag.key)),
    sb.from('payment_methods').select('code, active'),
    readSetting<Notifications>('notifications', NOTIFICATIONS_DEFAULT),
  ]);

  const flagMap: Record<string, boolean> = {};
  for (const flag of FEATURE_FLAGS) flagMap[flag.key] = flag.defaultOn;
  for (const row of (flags.data ?? []) as { key: string; value: unknown }[]) {
    const value = row.value as boolean | { enabled?: boolean } | null;
    if (typeof value === 'boolean') flagMap[row.key] = value;
    else if (value && typeof value === 'object' && typeof value.enabled === 'boolean') {
      flagMap[row.key] = value.enabled;
    }
  }

  const methodMap: Record<string, boolean> = {};
  for (const row of (methods.data ?? []) as { code: string; active: boolean }[]) {
    methodMap[row.code] = row.active;
  }

  return {
    theme: (theme.data as Record<string, unknown> | null) ?? null,
    flags: flagMap,
    methods: methodMap,
    notifications: { ...NOTIFICATIONS_DEFAULT, ...notifications },
  };
};

export function AdvancedSettings() {
  const toast = useToast();
  const { data, loading, error, reload } = useAsync(loadAdvanced, []);
  const [fontFamily, setFontFamily] = useState('Tajawal');
  const [fontScale, setFontScale] = useState('1');
  const [tiers, setTiers] = useState(TIER_COLOR_DEFAULTS);
  const [accent, setAccent] = useState(ADMIN_ACCENT_DEFAULT);
  const [flags, setFlags] = useState<Record<string, boolean>>({});
  const [methods, setMethods] = useState<Record<string, boolean>>({});
  const [notifications, setNotifications] = useState<Notifications>(NOTIFICATIONS_DEFAULT);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!data) return;
    const theme = data.theme ?? {};
    setFontFamily(String(theme.font_family ?? 'Tajawal'));
    setFontScale(String(theme.font_scale ?? 1));
    setTiers({
      intra: String(theme.tier_color_intra ?? TIER_COLOR_DEFAULTS.intra),
      inter: String(theme.tier_color_inter ?? TIER_COLOR_DEFAULTS.inter),
      travel: String(theme.tier_color_travel ?? TIER_COLOR_DEFAULTS.travel),
    });
    setAccent(String(theme.admin_accent_color ?? ADMIN_ACCENT_DEFAULT));
    setFlags(data.flags);
    setMethods(data.methods);
    setNotifications(data.notifications);
  }, [data]);

  if (loading) {
    return (
      <Panel title="المظهر والخطوط والرايات">
        <div className="flex flex-col gap-2">
          <Skeleton className="h-8" />
          <Skeleton className="h-8" />
          <Skeleton className="h-24" />
        </div>
      </Panel>
    );
  }

  if (error) {
    return (
      <Panel title="المظهر والخطوط والرايات">
        <ErrorState message={error} onRetry={reload} />
      </Panel>
    );
  }

  const groups = [...new Set(FEATURE_FLAGS.map((flag) => flag.group))];
  const hex = (value: string) => /^#[0-9A-Fa-f]{6}$/.test(value);

  const saveAll = async () => {
    if (![tiers.intra, tiers.inter, tiers.travel, accent].every(hex)) {
      toast.error('كل الألوان يجب أن تكون بصيغة HEX مثل var(--brand).');
      return;
    }
    const scale = Number(fontScale);
    if (!Number.isFinite(scale) || scale < 0.85 || scale > 1.35) {
      toast.error('مقياس الخط بين ٠.٨٥ و١.٣٥.');
      return;
    }
    const sb = requireClient();
    setSaving(true);
    try {
      await updateSettingsRow('theme', {
        font_family: fontFamily,
        font_scale: scale,
        tier_color_intra: tiers.intra.toUpperCase(),
        tier_color_inter: tiers.inter.toUpperCase(),
        tier_color_travel: tiers.travel.toUpperCase(),
        admin_accent_color: accent.toUpperCase(),
      });

      const { data: auth } = await sb.auth.getUser();
      const rows = FEATURE_FLAGS.map((flag) => ({
        key: flag.key,
        value: flags[flag.key] ?? flag.defaultOn,
        updated_at: new Date().toISOString(),
        updated_by: auth.user?.id ?? null,
      }));
      const { error: flagsError } = await sb.from('app_settings').upsert(rows, { onConflict: 'key' });
      if (flagsError) throw new Error(`تعذّر حفظ الرايات: ${flagsError.message}`);

      for (const method of PAYMENT_METHODS) {
        const active = methods[method.code] ?? true;
        const { error: methodError } = await sb
          .from('payment_methods')
          .update({ active, updated_at: new Date().toISOString() })
          .eq('code', method.code);
        if (methodError) throw new Error(`تعذّر تحديث ${method.label}: ${methodError.message}`);
        const mirrorPatch: Record<string, boolean> = { [method.mirror]: active };
        // The Flutter wallet reads payment_* from the `payments` row.
        await updateSettingsRow('payments', mirrorPatch);
      }

      // Keep the legacy JSONB list in step with the columns: anything that still
      // reads `payments.value.enabled` must see the same fifteen switches.
      const currentPayments = await readSetting<Record<string, unknown>>('payments', {});
      const enabledCodes = PAYMENT_METHODS.filter(
        (method) => methods[method.code] ?? true,
      ).map((method) => method.code);
      await writeSetting('payments', { ...currentPayments, enabled: enabledCodes });

      const { error: notifyError } = await sb.from('app_settings').upsert(
        {
          key: 'notifications',
          value: notifications as unknown as Record<string, unknown>,
          updated_at: new Date().toISOString(),
          updated_by: auth.user?.id ?? null,
        },
        { onConflict: 'key' },
      );
      if (notifyError) throw new Error(`تعذّر حفظ الإشعارات: ${notifyError.message}`);

      toast.success('تم حفظ المظهر والخطوط والرايات وطرق الدفع والإشعارات');
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="flex flex-col gap-4">
      <Panel
        title="الخطوط"
        description="font_family و font_scale على صف theme — يقرأهما التطبيق عند تشغيل راية font_customization_enabled."
      >
        <div className="grid gap-3 sm:grid-cols-3">
          <Field label="نوع الخط">
            <select className={inputCls} value={fontFamily} onChange={(event) => setFontFamily(event.target.value)}>
              {FONT_FAMILIES.map((font) => (
                <option key={font} value={font}>
                  {font}
                </option>
              ))}
            </select>
          </Field>
          <Field label={`مقياس الخط (${Number(fontScale).toFixed(2)})`} hint="٠.٨٥ إلى ١.٣٥">
            <input
              type="range"
              min="0.85"
              max="1.35"
              step="0.05"
              value={fontScale}
              aria-label="مقياس الخط"
              onChange={(event) => setFontScale(event.target.value)}
            />
          </Field>
          <div className="rounded-xl border border-line bg-surface2/60 p-3">
            <div className="text-[11px] text-muted">معاينة</div>
            <div
              className="mt-1 text-ink"
              style={{ fontFamily: `'${fontFamily}', 'Segoe UI', sans-serif`, fontSize: `${16 * Number(fontScale || 1)}px` }}
            >
              عمهم — كل مشوار له عنوان
            </div>
          </div>
        </div>
        <NotWired>
          حجم الخط الفعلي محدود داخل التطبيق بين ٠.٨٥ و١.٣٥، ولا يُطبَّق قبل تشغيل راية «تخصيص الخط».
        </NotWired>
      </Panel>

      <Panel
        title="ألوان الفئات ولون الإدارة"
        description="tier_color_intra / inter / travel و admin_accent_color على صف theme."
      >
        <div className="grid gap-3 sm:grid-cols-4">
          {(
            [
              ['intra', 'داخل المدينة'],
              ['inter', 'خارج المدينة'],
              ['travel', 'السفر'],
            ] as const
          ).map(([key, label]) => (
            <Field key={key} label={label} error={hex(tiers[key]) ? undefined : 'HEX فقط'}>
              <div className="flex items-center gap-1.5">
                <input
                  type="color"
                  className="h-9 w-12 rounded-lg border border-line"
                  value={tiers[key]}
                  aria-label={label}
                  onChange={(event) => setTiers({ ...tiers, [key]: event.target.value.toUpperCase() })}
                />
                <input
                  className={cx(inputCls, 'font-mono')}
                  dir="ltr"
                  value={tiers[key]}
                  onChange={(event) => setTiers({ ...tiers, [key]: event.target.value })}
                />
              </div>
            </Field>
          ))}
          <Field label="لون الإدارة" error={hex(accent) ? undefined : 'HEX فقط'}>
            <div className="flex items-center gap-1.5">
              <input
                type="color"
                className="h-9 w-12 rounded-lg border border-line"
                value={accent}
                aria-label="لون الإدارة"
                onChange={(event) => setAccent(event.target.value.toUpperCase())}
              />
              <input
                className={cx(inputCls, 'font-mono')}
                dir="ltr"
                value={accent}
                onChange={(event) => setAccent(event.target.value)}
              />
            </div>
          </Field>
        </div>
      </Panel>

      <Panel
        title={`رايات الميزات (${FEATURE_FLAGS.length})`}
        description="ثلاث رايات فقط يقرأها التطبيق من القاعدة عند بدء التشغيل: use_new_shells و safety_panel_enabled و realtime_enabled. بقية الرايات محلية داخل التطبيق (مفعّلة دائمًا) حتى لا تُعيد صفٌّ قديمة الشاشات المنشورة إلى «قيد التطوير»، وتُحفظ هنا استعدادًا لإعادة تشغيلها عن بُعد."
      >
        <div className="flex flex-col gap-4">
          {groups.map((group) => (
            <div key={group}>
              <h3 className="mb-1.5 text-sm font-bold text-ink">{group}</h3>
              <div className="grid gap-1.5 sm:grid-cols-2">
                {FEATURE_FLAGS.filter((flag) => flag.group === group).map((flag) => (
                  <Toggle
                    key={flag.key}
                    checked={flags[flag.key] ?? flag.defaultOn}
                    onChange={(next) => setFlags({ ...flags, [flag.key]: next })}
                    label={flag.label}
                    hint={flag.description}
                  />
                ))}
              </div>
            </div>
          ))}
        </div>
      </Panel>

      <Panel
        title="طرق الدفع (15)"
        description="يُحدّث payment_methods.active وأعمدة payment_* والقائمة payments.value.enabled على صف app_settings."
        actions={
          <>
            <button
              type="button"
              data-testid="payment-enable-all"
              className={ghostCls}
              onClick={() =>
                setMethods(Object.fromEntries(PAYMENT_METHODS.map((method) => [method.code, true])))
              }
            >
              تفعيل الكل
            </button>
            <button
              type="button"
              data-testid="payment-disable-all"
              className={ghostCls}
              onClick={() =>
                setMethods(Object.fromEntries(PAYMENT_METHODS.map((method) => [method.code, false])))
              }
            >
              تعطيل الكل
            </button>
            <Badge tone="info">
              {Object.values(methods).filter(Boolean).length}/{PAYMENT_METHODS.length} مفعّلة
            </Badge>
          </>
        }
      >
        <div className="grid gap-1.5 sm:grid-cols-3">
          {PAYMENT_METHODS.map((method) => (
            <Toggle
              key={method.code}
              testId={`payment-toggle-${method.code}`}
              checked={methods[method.code] ?? true}
              onChange={(next) => setMethods({ ...methods, [method.code]: next })}
              label={method.label}
              hint={method.kind}
            />
          ))}
        </div>
        <p className="m-0 mt-2 text-[11px] text-muted">
          يُحدَّث payment_methods.active وأعمدة payment_* على صف app_settings المفتاح <code>payments</code>، وهي نفس
          الأعمدة التي يقرأها تطبيق المحفظة. ويُحفظ العدد المفعّل في <code>payments.value.enabled</code> أيضًا.
        </p>
      </Panel>

      <Panel title="الإشعارات" description="قنوات التنبيه العامة (SMS / بريد / Push).">
        <div className="grid gap-1.5 sm:grid-cols-3">
          <Toggle
            checked={notifications.sms}
            onChange={(next) => setNotifications({ ...notifications, sms: next })}
            label="رسائل SMS"
            hint="تُحفظ في app_settings.notifications"
          />
          <Toggle
            checked={notifications.email}
            onChange={(next) => setNotifications({ ...notifications, email: next })}
            label="بريد إلكتروني"
            hint="يحتاج مزوّد بريد في Phase 12"
          />
          <Toggle
            checked={notifications.push}
            onChange={(next) => setNotifications({ ...notifications, push: next })}
            label="إشعارات Push"
            hint="تعتمد على push_token المسجّل لكل مستخدم"
          />
        </div>
        <NotWired>
          لا يوجد اليوم مُرسِل إشعارات في الخادم؛ المفاتيح تُحفظ استعدادًا لمرحلة الربط ولا تُغيّر سلوك التطبيق.
        </NotWired>
      </Panel>

      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className={btnCls} onClick={() => void saveAll()} disabled={saving}>
          {saving ? 'جارٍ الحفظ…' : 'حفظ الكل (مظهر + رايات + دفع + إشعارات)'}
        </button>
        <button type="button" className={ghostCls} onClick={reload} disabled={saving}>
          إعادة التحميل من القاعدة
        </button>
        <Badge tone="info">{FEATURE_FLAGS.filter((flag) => flags[flag.key] ?? flag.defaultOn).length} راية مفعّلة</Badge>
        <Badge tone="info">
          {Object.values(methods).filter(Boolean).length}/{PAYMENT_METHODS.length} طريقة دفع مفعّلة
        </Badge>
      </div>
    </div>
  );
}

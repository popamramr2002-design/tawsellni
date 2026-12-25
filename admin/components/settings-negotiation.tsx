'use client';

import { useEffect, useState } from 'react';
import {
  Badge,
  ErrorState,
  Field,
  Panel,
  Skeleton,
  Toggle,
  btnCls,
  inputCls,
} from '@/components/kit';
import { useToast } from '@/components/toast';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { useAsync } from '@/lib/use-async';

/**
 * Rider ↔ captain price negotiation (migration 0072).
 *
 * Three `app_settings` rows. The app reads them at boot
 * (`lib/features/rider_orders/data/negotiation_settings.dart`) to decide whether
 * to show a price field, and the database enforces the same window on
 * `requests.rider_price`, `offers.price` and `trips.final_price` — this panel
 * only writes the rows, so nothing here can be bypassed from the app.
 */
type Negotiation = { enabled: boolean; minPercent: number; maxPercent: number };

const DEFAULTS: Negotiation = { enabled: true, minPercent: 80, maxPercent: 120 };

const KEYS = ['negotiation_enabled', 'negotiation_min_percent', 'negotiation_max_percent'];

const toNumber = (raw: unknown, fallback: number): number => {
  const value = typeof raw === 'number' ? raw : Number(raw);
  return Number.isFinite(value) ? value : fallback;
};

const loadNegotiation = async (): Promise<Negotiation> => {
  const sb = requireClient();
  const { data, error } = await sb.from('app_settings').select('key, value').in('key', KEYS);
  if (error) throw new Error(`تعذّر تحميل إعدادات التفاوض: ${error.message}`);
  const rows = new Map<string, unknown>(
    ((data ?? []) as { key: string; value: unknown }[]).map((row) => [row.key, row.value]),
  );
  const raw = rows.get('negotiation_enabled');
  const enabled =
    typeof raw === 'boolean'
      ? raw
      : raw === 'true'
        ? true
        : raw === 'false'
          ? false
          : DEFAULTS.enabled;
  return {
    enabled,
    minPercent: toNumber(rows.get('negotiation_min_percent'), DEFAULTS.minPercent),
    maxPercent: toNumber(rows.get('negotiation_max_percent'), DEFAULTS.maxPercent),
  };
};

export function NegotiationSettingsPanel() {
  const toast = useToast();
  const { data, loading, error, reload } = useAsync(loadNegotiation, []);
  const [enabled, setEnabled] = useState(DEFAULTS.enabled);
  const [minPercent, setMinPercent] = useState(String(DEFAULTS.minPercent));
  const [maxPercent, setMaxPercent] = useState(String(DEFAULTS.maxPercent));
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (!data) return;
    setEnabled(data.enabled);
    setMinPercent(String(data.minPercent));
    setMaxPercent(String(data.maxPercent));
  }, [data]);

  if (loading) {
    return (
      <Panel title="التفاوض على السعر">
        <div className="flex flex-col gap-2">
          <Skeleton className="h-8" />
          <Skeleton className="h-8" />
        </div>
      </Panel>
    );
  }

  if (error) {
    return (
      <Panel title="التفاوض على السعر">
        <ErrorState message={error} onRetry={reload} />
      </Panel>
    );
  }

  const min = Number(minPercent);
  const max = Number(maxPercent);
  const previewLow = Number.isFinite(min) ? Math.round((100 * min) / 100) : 0;
  const previewHigh = Number.isFinite(max) ? Math.round((100 * max) / 100) : 0;

  const save = async () => {
    if (!Number.isFinite(min) || min < 10 || min > 100) {
      toast.error('أقل نسبة يجب أن تكون بين ١٠٪ و١٠٠٪ من التسعيرة.');
      return;
    }
    if (!Number.isFinite(max) || max < 100 || max > 500) {
      toast.error('أعلى نسبة يجب أن تكون بين ١٠٠٪ و٥٠٠٪ من التسعيرة.');
      return;
    }
    if (max < min) {
      toast.error('أعلى نسبة يجب أن تكون أكبر من أقل نسبة.');
      return;
    }
    const sb = requireClient();
    setBusy(true);
    try {
      const { data: auth } = await sb.auth.getUser();
      const stamp = { updated_at: new Date().toISOString(), updated_by: auth.user?.id ?? null };
      const { data: savedRows, error: saveError } = await sb
        .from('app_settings')
        .upsert(
          [
            { key: 'negotiation_enabled', value: enabled, ...stamp },
            { key: 'negotiation_min_percent', value: min, ...stamp },
            { key: 'negotiation_max_percent', value: max, ...stamp },
          ],
          { onConflict: 'key' },
        )
        .select('key');
      if (saveError) throw new Error(saveError.message);
      // Three rows asked for, three rows back: a short answer is a refusal too.
      if (!wrote(savedRows) || (savedRows as unknown[]).length < 3) throw new Error(NOT_WRITTEN);
      toast.success(
        enabled
          ? 'تم حفظ التفاوض — العميل يعدّل السعر داخل المدى، والكابتن يقدّم عرضه.'
          : 'تم إيقاف التفاوض — العميل يشوف التسعيرة الرسمية، والكابتن يقبل أو يسيب.',
      );
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر حفظ إعدادات التفاوض');
    } finally {
      setBusy(false);
    }
  };

  return (
    <Panel
      title="التفاوض على السعر"
      description="العميل يقترح سعرًا داخل مدى محدد، والكابتن يقدّم عرضه، والعميل يقبل العرض أو ينتظر. القرار كله محفوظ في قاعدة البيانات، فالتطبيق ما يقدرش يتجاوز المدى."
      actions={
        <button type="button" className={btnCls} onClick={() => void save()} disabled={busy}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ إعدادات التفاوض'}
        </button>
      }
    >
      <div className="flex flex-col gap-3">
        <Toggle
          checked={enabled}
          onChange={setEnabled}
          label="تفعيل تفاوض السعر"
          hint="لما يتقفل: العميل يشوف التسعيرة الرسمية بس، والكابتن يقبل أو يسيب — وأي عرض سعر جديد يترفض من السيرفر."
          testId="negotiation-enabled"
        />

        <div className="grid gap-3 sm:grid-cols-2">
          <Field
            label="أقل نسبة من التسعيرة"
            hint="بالمئة — من ١٠٪ لـ ١٠٠٪. الافتراضي ٨٠٪."
          >
            <div className="flex items-center gap-2">
              <input
                className={inputCls}
                type="number"
                inputMode="numeric"
                min={10}
                max={100}
                step={1}
                value={minPercent}
                onChange={(event) => setMinPercent(event.target.value)}
                dir="ltr"
                disabled={!enabled}
              />
              <span className="text-xs text-muted">٪</span>
            </div>
          </Field>

          <Field
            label="أعلى نسبة من التسعيرة"
            hint="بالمئة — من ١٠٠٪ لـ ٥٠٠٪. الافتراضي ١٢٠٪."
          >
            <div className="flex items-center gap-2">
              <input
                className={inputCls}
                type="number"
                inputMode="numeric"
                min={100}
                max={500}
                step={1}
                value={maxPercent}
                onChange={(event) => setMaxPercent(event.target.value)}
                dir="ltr"
                disabled={!enabled}
              />
              <span className="text-xs text-muted">٪</span>
            </div>
          </Field>
        </div>

        <div className="flex flex-wrap items-center gap-2 text-xs text-muted">
          <Badge tone="neutral">معاينة</Badge>
          <span>
            رحلة تسعيرتها ١٠٠ ج.م تبقى قابلة للتفاوض بين {previewLow} ج.م و{previewHigh} ج.م.
          </span>
        </div>
      </div>
    </Panel>
  );
}
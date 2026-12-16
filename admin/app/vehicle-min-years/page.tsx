'use client';

import { useEffect, useMemo, useState } from 'react';
import { Panel, PageHeader, Field, btnCls, inputCls, cx } from '@/components/kit';
import { useToast } from '@/components/toast';
import { readSetting, requireClient, writeSetting } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

const DEFAULTS: Record<string, number> = {
  scooter: 2009,
  sedan: 2005,
  suv: 2008,
  pickup: 2006,
  truck: 2007,
};

const load = async () => readSetting<Record<string, number>>('vehicle_min_years', DEFAULTS);

export default function VehicleMinYearsPage() {
  const toast = useToast();
  const { data, loading, error, reload } = useAsync(load, []);
  const [values, setValues] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);

  const keys = useMemo(() => Object.keys({ ...DEFAULTS, ...(data ?? {}) }), [data]);

  useEffect(() => {
    if (!data) return;
    if (Object.keys(values).length > 0) return;
    const next: Record<string, string> = {};
    for (const key of keys) next[key] = String((data ?? DEFAULTS)[key] ?? DEFAULTS[key] ?? 2000);
    setValues(next);
  }, [data, keys, values]);

  const save = async () => {
    setBusy(true);
    try {
      const sb = requireClient();
      const payload: Record<string, number> = {};
      for (const key of keys) payload[key] = Number(values[key]) || DEFAULTS[key] || 2000;
      await writeSetting('vehicle_min_years', payload);
      toast.success('تم حفظ الحد الأدنى لسنوات الإنتاج');
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setBusy(false);
    }
  };

  if (loading) return <Panel title="الحد الأدنى لسنوات الإنتاج"><div className="h-24 animate-pulse rounded bg-slate-100" /></Panel>;
  if (error) return <Panel title="الحد الأدنى لسنوات الإنتاج"><p className="text-sm text-red-600">{String(error)}</p></Panel>;

  return (
    <div className="flex flex-col gap-4">
      <PageHeader title="الحد الأدنى لسنوات الإنتاج" subtitle="أقل سنة إنتاج مسموحة لكل نوع مركبة" />
      <Panel title="القيم">
        <div className="flex flex-col gap-3">
          {keys.map((key) => (
            <Field key={key} label={key}>
              <input
                className={inputCls}
                type="number"
                value={values[key] ?? ''}
                onChange={(e) => setValues((prev) => ({ ...prev, [key]: e.target.value }))}
              />
            </Field>
          ))}
          <button className={cx(btnCls, 'self-start')} onClick={save} disabled={busy}>
            {busy ? 'جاري الحفظ…' : 'حفظ'}
          </button>
        </div>
      </Panel>
    </div>
  );
}

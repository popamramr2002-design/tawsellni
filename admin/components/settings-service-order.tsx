'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { Badge, ErrorState, Panel, Skeleton, btnCls, ghostCls } from '@/components/kit';

type ServiceRow = {
  id: string;
  name_ar: string;
  active: boolean;
  sort_order: number;
};

export function ServiceOrderSettings() {
  const [rows, setRows] = useState<ServiceRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setError('لم يتم ضبط اتصال Supabase.');
      setLoading(false);
      return;
    }
    setLoading(true);
    setError(null);
    const { data, error: loadError } = await sb
      .from('services')
      .select('id, name_ar, active, sort_order')
      .order('sort_order', { ascending: true });
    if (loadError) {
      setError(`تعذّر تحميل الخدمات: ${loadError.message}`);
      setLoading(false);
      return;
    }
    const next = ((data ?? []) as ServiceRow[]).map((row) => ({
      ...row,
      sort_order: Number(row.sort_order ?? 0),
    }));
    next.sort((a, b) => a.sort_order - b.sort_order || a.name_ar.localeCompare(b.name_ar));
    setRows(next);
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const move = (index: number, delta: -1 | 1) => {
    const target = index + delta;
    if (target < 0 || target >= rows.length) return;
    setRows((current) => {
      const next = [...current];
      const [item] = next.splice(index, 1);
      next.splice(target, 0, item);
      return next.map((row, order) => ({ ...row, sort_order: order + 1 }));
    });
    setMessage(null);
  };

  const save = async () => {
    const sb = getSupabase();
    if (!sb) return;
    setSaving(true);
    try {
      for (let index = 0; index < rows.length; index += 1) {
        const row = rows[index];
        const { data: written, error: updateError } = await sb
          .from('services')
          .update({ sort_order: index + 1, updated_at: new Date().toISOString() })
          .eq('id', row.id)
          .select('id');
        if (updateError) throw new Error(`تعذّر حفظ ترتيب «${row.name_ar}»: ${updateError.message}`);
        if (!wrote(written)) throw new Error(`تعذّر حفظ ترتيب «${row.name_ar}»: ${NOT_WRITTEN}`);
      }
      setMessage({
        tone: 'ok',
        text: 'تم حفظ ترتيب الخدمات. يظهر الترتيب الجديد في الشاشة الرئيسية عند فتح التطبيق أو سحب الشاشة للتحديث.',
      });
    } catch (err) {
      setMessage({
        tone: 'error',
        text: `تعذّر حفظ الترتيب: ${err instanceof Error ? err.message : 'خطأ غير معروف'}`,
      });
    } finally {
      setSaving(false);
    }
  };

  return (
    <Panel
      title="ترتيب الخدمات في الشاشة الرئيسية"
      description="حرّك الخدمات بالأعلى والأسفل ثم احفظ. الترتيب يطبَّق على بطاقات الخدمات في تطبيق الراكب."
      className="mb-4"
    >
      {message ? (
        <div
          role="status"
          className={`mb-3 rounded-md border px-3 py-2 text-xs ${
            message.tone === 'ok'
              ? 'border-ok/40 bg-ok/10 text-[var(--accent)]'
              : 'border-danger/40 bg-danger/10 text-[var(--danger)]'
          }`}
        >
          {message.text}
        </div>
      ) : null}

      {loading ? (
        <div className="flex flex-col gap-2" data-testid="service-order-loading">
          <Skeleton className="h-10" />
          <Skeleton className="h-10" />
          <Skeleton className="h-10" />
        </div>
      ) : error ? (
        <ErrorState message={error} onRetry={() => void load()} />
      ) : rows.length === 0 ? (
        <p className="m-0 text-sm text-muted">لا توجد خدمات في الجدول.</p>
      ) : (
        <>
          <ol className="m-0 flex list-none flex-col gap-2 p-0">
            {rows.map((row, index) => (
              <li
                key={row.id}
                data-testid={`service-order-row-${row.id}`}
                className="flex items-center justify-between gap-3 rounded-md border border-line bg-surface2/60 px-3 py-2"
              >
                <div className="flex min-w-0 items-center gap-3">
                  <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-sm bg-brand/15 text-xs font-bold text-[var(--warning)]">
                    {index + 1}
                  </span>
                  <div className="min-w-0">
                    <div className="truncate text-sm font-semibold text-ink">{row.name_ar}</div>
                    <div className="mt-0.5 flex items-center gap-2 text-2xs text-muted">
                      <span>الترتيب: {index + 1}</span>
                      {!row.active ? <Badge tone="warn">مخفية</Badge> : null}
                    </div>
                  </div>
                </div>
                <div className="flex shrink-0 items-center gap-1.5">
                  <button
                    type="button"
                    className={ghostCls}
                    data-testid={`service-order-up-${row.id}`}
                    aria-label={`تحريك ${row.name_ar} للأعلى`}
                    disabled={index === 0 || saving}
                    onClick={() => move(index, -1)}
                  >
                    أعلى
                  </button>
                  <button
                    type="button"
                    className={ghostCls}
                    data-testid={`service-order-down-${row.id}`}
                    aria-label={`تحريك ${row.name_ar} للأسفل`}
                    disabled={index === rows.length - 1 || saving}
                    onClick={() => move(index, 1)}
                  >
                    أسفل
                  </button>
                </div>
              </li>
            ))}
          </ol>
          <div className="mt-3 flex flex-wrap gap-2">
            <button
              type="button"
              className={btnCls}
              data-testid="service-order-save"
              disabled={saving}
              onClick={() => void save()}
            >
              {saving ? 'جارٍ الحفظ…' : 'حفظ ترتيب الخدمات'}
            </button>
            <button
              type="button"
              className={ghostCls}
              disabled={saving}
              onClick={() => void load()}
            >
              إعادة التحميل
            </button>
          </div>
        </>
      )}
    </Panel>
  );
}

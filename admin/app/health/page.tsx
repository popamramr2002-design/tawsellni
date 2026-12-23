'use client';

import { useEffect, useState } from 'react';
import { dateTime } from '@/lib/format';
import { getSupabase } from '@/lib/supabase';
import { Panel, Skeleton, ErrorState } from '@/components/kit';
import { Icon } from '@/components/icons';

type HealthReport = {
  status: 'healthy' | 'degraded';
  checks: { db: boolean; realtime: boolean; storage: boolean };
  timestamp: string;
};

export default function HealthPage() {
  const [report, setReport] = useState<HealthReport | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = async () => {
    setLoading(true);
    setError(null);
    try {
      const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
      const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
      if (!url || !key) throw new Error('لم يتم ضبط اتصال Supabase.');
      const res = await fetch(`${url}/functions/v1/health`, {
        headers: { apikey: key, Authorization: `Bearer ${key}` },
      });
      const body = (await res.json()) as HealthReport;
      setReport(body);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'تعذّر جلب حالة الخادم.');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load();
    const id = window.setInterval(() => void load(), 30_000);
    return () => window.clearInterval(id);
  }, []);

  const checks = report?.checks;

  return (
    <>
      <div className="section-head">
        <div>
          <h1 style={{ margin: 0, fontSize: 'var(--fs-xl)' }}>صحة الخادم</h1>
          <p>فحص حيّ لقاعدة البيانات والبث المباشر والتخزين. يُحدَّث كل 30 ثانية.</p>
        </div>
        <button className="btn" onClick={() => void load()} disabled={loading}>
          <Icon name="shield" size={15} /> إعادة فحص
        </button>
      </div>

      {error ? <ErrorState message={error} onRetry={() => void load()} /> : null}

      <Panel title="الحالة العامة" description="200 = healthy، 503 = degraded.">
        {loading && !report ? (
          <Skeleton className="h-24 w-full" />
        ) : (
          <div className="kpi-grid">
            <div className={`kpi ${report?.status === 'healthy' ? 'ok' : 'alert'}`}>
              <span className="kpi-label">الحالة</span>
              <span className="kpi-value">
                {report?.status === 'healthy' ? 'سليم' : 'متدهور'}
              </span>
            </div>
            <div className={`kpi ${checks?.db ? 'ok' : 'alert'}`}>
              <span className="kpi-label">قاعدة البيانات</span>
              <span className="kpi-value">{checks?.db ? 'متصل' : 'منقطع'}</span>
            </div>
            <div className={`kpi ${checks?.realtime ? 'ok' : 'alert'}`}>
              <span className="kpi-label">البث المباشر</span>
              <span className="kpi-value">{checks?.realtime ? 'متصل' : 'منقطع'}</span>
            </div>
            <div className={`kpi ${checks?.storage ? 'ok' : 'alert'}`}>
              <span className="kpi-label">التخزين</span>
              <span className="kpi-value">{checks?.storage ? 'متصل' : 'منقطع'}</span>
            </div>
          </div>
        )}
        {report?.timestamp ? (
          <p style={{ marginTop: 12, fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
            آخر فحص: {dateTime(report.timestamp)}
          </p>
        ) : null}
      </Panel>
    </>
  );
}
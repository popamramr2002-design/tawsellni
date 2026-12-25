'use client';

import { useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { useAsync } from '@/lib/use-async';
import {
  ErrorState,
  PageHeader,
  Panel,
  SkeletonTable,
  Toggle,
  btnCls,
} from '@/components/kit';

/**
 * Which roles the app offers, controlled by the operator.
 *
 * His words: «عايز اى قيمة متغيرة يتحكم بها الادمن». The role picker used to
 * draw six tiles from six literals in the app, so switching a role off meant a
 * code change and a release. This page writes `app_settings.roles_offered`, and
 * the app reads it at boot; the six it ships with are the fallback when the read
 * fails.
 *
 * **Turning a role off stops offering it. It does not take it from anyone who
 * already holds it.** A captain stays a captain and keeps working; a new person
 * simply cannot pick it. That is the sentence on the page, because it is the
 * thing an operator would get wrong.
 */
const ROLES: { value: string; label: string; note: string }[] = [
  { value: 'rider', label: 'راكب', note: 'يطلب المشاوير' },
  { value: 'captain', label: 'كابتن', note: 'ينفّذ المشاوير بمركبته' },
  { value: 'cook', label: 'طباخة', note: 'مطبخ بيتي' },
  { value: 'artisan', label: 'صنايعي', note: 'خدمات منزلية' },
  { value: 'delivery_agent', label: 'مندوب', note: 'توصيل الطلبات والطرود' },
  { value: 'guardian', label: 'ولي أمر', note: 'متابعة نقل المدرسة' },
  { value: 'merchant', label: 'تاجر', note: 'صاحب سوبر ماركت أو أي محل' },
];

const SETTING_KEY = 'roles_offered';

export default function Page() {
  const [notice, setNotice] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [draft, setDraft] = useState<string[] | null>(null);

  const stored = useAsync<string[] | null>(async () => {
    const sb = getSupabase();
    if (!sb) throw new Error('لم يتم ضبط اتصال قاعدة البيانات.');
    const { data, error } = await sb
      .from('app_settings')
      .select('value')
      .eq('key', SETTING_KEY)
      .maybeSingle();
    if (error) throw new Error(error.message);
    const row = data as { value?: unknown } | null;
    const value = row === null ? undefined : row.value;
    const list =
      value !== null && typeof value === 'object' && 'roles' in (value as object)
        ? (value as { roles?: unknown }).roles
        : value;
    if (!Array.isArray(list)) return null;
    return (list as unknown[]).map((item) => String(item));
  }, []);

  useEffect(() => {
    if (draft === null && stored.data !== null) setDraft(stored.data);
  }, [stored.data, draft]);

  const enabled = draft ?? ROLES.map((r) => r.value);

  function toggle(value: string, next: boolean) {
    const set = new Set(enabled);
    if (next) set.add(value);
    else set.delete(value);
    setDraft(ROLES.map((r) => r.value).filter((v) => set.has(v)));
    setNotice(null);
  }

  async function save() {
    setSaving(true);
    setNotice(null);
    const sb = getSupabase();
    if (!sb) {
      setSaving(false);
      setNotice('لم يتم الحفظ: اتصال قاعدة البيانات غير مضبوط.');
      return;
    }
    const { error } = await sb
      .from('app_settings')
      .upsert({ key: SETTING_KEY, value: { roles: enabled } }, { onConflict: 'key' });
    setSaving(false);
    if (error) {
      setNotice(`لم يتم الحفظ: ${error.message}`);
      return;
    }
    const names = ROLES.filter((r) => enabled.includes(r.value)).map((r) => r.label);
    setNotice(
      names.length === ROLES.length
        ? 'تم الحفظ: كل الأدوار متاحة.'
        : `تم الحفظ: المتاح ${names.join('، ') || 'ولا دور'}.`,
    );
    stored.reload();
  }

  return (
    <>
      <PageHeader
        title="الأدوار المتاحة"
        subtitle="اللي بتشغله بيظهر في شاشة اختيار الدور. اللي بتقفله مبينزلش لناس جديدة، والناس اللي معاها الدور بتفضل شغالة زي ما هي."
      />

      {notice ? (
        <Panel>
          <p style={{ margin: 0 }}>{notice}</p>
        </Panel>
      ) : null}

      {stored.loading && draft === null ? <SkeletonTable rows={6} cols={2} /> : null}
      {stored.error ? <ErrorState message={stored.error} onRetry={stored.reload} /> : null}

      {draft !== null ? (
        <Panel
          title="الأدوار"
          description="قافل الدور مش بياخده من حد معاه بالفعل — بيوقف إن حد جديد يختاره."
        >
          {ROLES.map((role) => (
            <Toggle
              key={role.value}
              label={role.label}
              hint={role.note}
              checked={enabled.includes(role.value)}
              onChange={(next) => toggle(role.value, next)}
            />
          ))}
          <div style={{ marginTop: 16 }}>
            <button type="button" className={btnCls} disabled={saving} onClick={save}>
              {saving ? 'جاري الحفظ…' : 'حفظ'}
            </button>
          </div>
        </Panel>
      ) : null}
    </>
  );
}

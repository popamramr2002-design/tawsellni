'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Empty, Notice, PageHead } from '@/components/ui';

type Level = {
  id: string;
  name: string;
  min_trips: number;
  max_complaints: number;
  commission_discount: number;
  sort: number;
  city_id: string | null;
};

const BASE_COMMISSION = 10;

export default function LevelsPage() {
  const [levels, setLevels] = useState<Level[]>([]);
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [draft, setDraft] = useState<Level | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const { data, error } = await sb.from('levels').select('id, name, min_trips, max_complaints, commission_discount, sort, city_id').order('sort');
    if (error) {
      setMessage({ tone: 'error', text: 'تعذّر تحميل المستويات.' });
    } else {
      setLevels((data ?? []) as Level[]);
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const save = async (level: Level) => {
    const sb = getSupabase();
    if (!sb) return;
    if (level.commission_discount < 0 || level.commission_discount > BASE_COMMISSION) {
      setMessage({ tone: 'error', text: 'خصم العمولة يجب أن يكون بين 0 و 10 نقاط.' });
      return;
    }
    const { error } = await sb
      .from('levels')
      .update({
        min_trips: Number(level.min_trips),
        max_complaints: Number(level.max_complaints),
        commission_discount: Number(level.commission_discount),
        sort: Number(level.sort),
      })
      .eq('id', level.id);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    setDraft(null);
    setMessage({ tone: 'ok', text: 'تم تحديث قواعد المستوى' });
    await load();
  };

  return (
    <>
      <PageHead
        title="المستويات والعمولة"
        subtitle={`العمولة الأساسية ${BASE_COMMISSION}% ويُخصم منها نقاط المستوى شهريًا حسب الرحلات والشكاوى.`}
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}
      <div className="card">
        {loading ? (
          <Empty>جارٍ التحميل…</Empty>
        ) : levels.length === 0 ? (
          <Empty>لا توجد مستويات — طبّق ملف seed من supabase/migrations.</Empty>
        ) : (
          <table>
            <thead>
              <tr>
                <th>المستوى</th>
                <th>حد الرحلات</th>
                <th>أقصى شكاوى</th>
                <th>خصم العمولة</th>
                <th>العمولة الفعلية</th>
                <th>الترتيب</th>
                <th>إجراءات</th>
              </tr>
            </thead>
            <tbody>
              {levels.map((level) => {
                const current = draft?.id === level.id ? draft : level;
                const editing = draft?.id === level.id;
                return (
                  <tr key={level.id}>
                    <td>{level.name}</td>
                    <td>
                      {editing ? (
                        <input
                          type="number"
                          value={current.min_trips}
                          onChange={(e) => setDraft({ ...current, min_trips: Number(e.target.value) })}
                        />
                      ) : (
                        level.min_trips
                      )}
                    </td>
                    <td>
                      {editing ? (
                        <input
                          type="number"
                          value={current.max_complaints}
                          onChange={(e) =>
                            setDraft({ ...current, max_complaints: Number(e.target.value) })
                          }
                        />
                      ) : (
                        level.max_complaints
                      )}
                    </td>
                    <td>
                      {editing ? (
                        <input
                          type="number"
                          step="0.5"
                          value={current.commission_discount}
                          onChange={(e) =>
                            setDraft({ ...current, commission_discount: Number(e.target.value) })
                          }
                        />
                      ) : (
                        `${Number(level.commission_discount)} نقطة`
                      )}
                    </td>
                    <td>{`${Math.max(0, BASE_COMMISSION - Number(current.commission_discount))}%`}</td>
                    <td>
                      {editing ? (
                        <input
                          type="number"
                          value={current.sort}
                          onChange={(e) => setDraft({ ...current, sort: Number(e.target.value) })}
                        />
                      ) : (
                        level.sort
                      )}
                    </td>
                    <td>
                      {editing ? (
                        <div className="row">
                          <button className="success small" onClick={() => void save(current)}>
                            حفظ
                          </button>
                          <button className="ghost small" onClick={() => setDraft(null)}>
                            إلغاء
                          </button>
                        </div>
                      ) : (
                        <button className="ghost small" onClick={() => setDraft(level)}>
                          تعديل
                        </button>
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
      </div>
      <div className="card" style={{ marginTop: 14 }}>
        <h3>ملاحظات الحوكمة</h3>
        <ul style={{ margin: 0, paddingInlineStart: 18, fontSize: 13, color: 'var(--muted)' }}>
          <li>إعادة حساب المستوى تتم تلقائيًا بعد كل رحلة مكتملة عبر الدالة <code>refresh_captain_level</code>.</li>
          <li>العمولة تُحسب على السعر النهائي وتُخصم من محفظة الكابتن لحظة الإكمال.</li>
          <li>أي تعديل هنا يطبّق على الرحلات التالية فقط ولا يعيد حساب رحلات سابقة.</li>
        </ul>
      </div>
    </>
  );
}

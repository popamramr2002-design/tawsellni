'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Badge, Empty, Notice, PageHead, date } from '@/components/ui';

type Doc = {
  id: string;
  captain_id: string;
  type: string;
  side: string;
  file_url: string | null;
  status: 'missing' | 'pending' | 'approved' | 'rejected';
  reject_reason: string | null;
  expires_at: string | null;
  created_at: string;
  number: string | null;
};

type Captain = { id: string; name: string | null; phone: string | null };

const TYPE_LABELS: Record<string, string> = {
  selfie: 'صورة شخصية',
  national_id: 'بطاقة الرقم القومي',
  passport: 'جواز السفر',
  police_record: 'فيش وتشبيه',
  driving_license: 'رخصة القيادة',
  vehicle_license: 'رخصة المركبة',
  vehicle_photo: 'صورة المركبة',
};

export default function DocumentsPage() {
  const [docs, setDocs] = useState<Doc[]>([]);
  const [captains, setCaptains] = useState<Record<string, Captain>>({});
  const [filter, setFilter] = useState<'pending' | 'approved' | 'rejected' | 'all'>('pending');
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [expandedCaptains, setExpandedCaptains] = useState<Set<string>>(new Set());

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    let query = sb.from('documents').select('id, captain_id, type, side, file_url, status, reject_reason, expires_at, created_at, number').order('created_at', { ascending: false }).limit(200);
    if (filter !== 'all') query = query.eq('status', filter);
    const { data, error } = await query;
    if (error) {
      setMessage({ tone: 'error', text: 'تعذّر تحميل الوثائق.' });
      setLoading(false);
      return;
    }
    const rows = (data ?? []) as Doc[];
    setDocs(rows);
    const ids = Array.from(new Set(rows.map((d) => d.captain_id)));
    if (ids.length > 0) {
      const { data: users } = await sb.from('users').select('id, name, phone').in('id', ids);
      const map: Record<string, Captain> = {};
      for (const user of users ?? []) map[user.id] = user as Captain;
      setCaptains(map);
    }
    setLoading(false);
  }, [filter]);

  useEffect(() => {
    void load();
  }, [load]);

  const review = async (doc: Doc, status: 'approved' | 'rejected') => {
    const sb = getSupabase();
    if (!sb) return;
    let reason: string | null = null;
    if (status === 'rejected') {
      reason = window.prompt('سبب الرفض (سيظهر للكابتن):', 'الصورة غير واضحة');
      if (reason === null) return;
    }
    const { error } = await sb.rpc('review_document', {
      p_document: doc.id,
      p_status: status,
      p_reason: reason,
    });
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تحديث الوثيقة: ${error.message}` });
      return;
    }
    setMessage({ tone: 'ok', text: status === 'approved' ? 'تم اعتماد الوثيقة' : 'تم رفض الوثيقة' });
    await load();
  };

  const preview = async (doc: Doc) => {
    const sb = getSupabase();
    if (!sb || !doc.file_url) return;
    if (doc.file_url.startsWith('demo/')) {
      setMessage({ tone: 'error', text: 'ملف تجريبي بدون محتوى فعلي.' });
      return;
    }
    const { data, error } = await sb.storage.from('documents').createSignedUrl(doc.file_url, 300);
    if (error || !data?.signedUrl) {
      setMessage({ tone: 'error', text: 'تعذّر إنشاء رابط معاينة موقّع.' });
      return;
    }
    window.open(data.signedUrl, '_blank', 'noopener');
  };

  const toggleCaptain = (captainId: string) => {
    setExpandedCaptains((prev) => {
      const next = new Set(prev);
      if (next.has(captainId)) next.delete(captainId);
      else next.add(captainId);
      return next;
    });
  };

  // Group documents by captain
  const grouped: Record<string, Doc[]> = {};
  for (const doc of docs) {
    if (!grouped[doc.captain_id]) grouped[doc.captain_id] = [];
    grouped[doc.captain_id].push(doc);
  }

  return (
    <>
      <PageHead
        title="مراجعة وثائق الكباتن"
        subtitle="اعتماد أو رفض الوثائق. لا يستقبل الكابتن طلبات قبل اعتماد كل الوثائق الأساسية."
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}
      <div className="row" style={{ marginBottom: 12 }}>
        {(['pending', 'approved', 'rejected', 'all'] as const).map((key) => (
          <button
            key={key}
            className={filter === key ? '' : 'ghost'}
            onClick={() => setFilter(key)}
            style={{ padding: '6px 14px' }}
          >
            {key === 'pending' ? 'قيد المراجعة' : key === 'approved' ? 'معتمدة' : key === 'rejected' ? 'مرفوضة' : 'الكل'}
          </button>
        ))}
        <div className="spacer" />
        <button className="ghost" onClick={() => void load()}>
          تحديث
        </button>
      </div>
      <div className="card">
        {loading ? (
          <Empty>جارٍ التحميل…</Empty>
        ) : docs.length === 0 ? (
          <Empty>لا توجد وثائق في هذه الحالة.</Empty>
        ) : (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
            {Object.entries(grouped).map(([captainId, captainDocs]) => {
              const captain = captains[captainId];
              const isExpanded = expandedCaptains.has(captainId);
              const pendingCount = captainDocs.filter((d) => d.status === 'pending').length;
              const approvedCount = captainDocs.filter((d) => d.status === 'approved').length;
              const rejectedCount = captainDocs.filter((d) => d.status === 'rejected').length;
              return (
                <div key={captainId} style={{ border: '1px solid var(--border)', borderRadius: 12, overflow: 'hidden' }}>
                  <div
                    onClick={() => toggleCaptain(captainId)}
                    style={{
                      padding: '12px 16px',
                      background: 'var(--surface, #f8f9fa)',
                      cursor: 'pointer',
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      borderBottom: isExpanded ? '1px solid var(--border)' : 'none',
                    }}
                  >
                    <div>
                      <div style={{ fontWeight: 700, fontSize: 15 }}>
                        {captain?.name ?? 'كابتن غير معروف'}
                      </div>
                      <div style={{ fontSize: 12, color: 'var(--muted)', direction: 'ltr' }}>
                        {captain?.phone ?? captainId.slice(0, 8)}
                      </div>
                    </div>
                    <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                      {pendingCount > 0 && <Badge tone="warn">{pendingCount} قيد المراجعة</Badge>}
                      {approvedCount > 0 && <Badge tone="ok">{approvedCount} معتمدة</Badge>}
                      {rejectedCount > 0 && <Badge tone="danger">{rejectedCount} مرفوضة</Badge>}
                      <span style={{ fontSize: 18, transition: 'transform 0.2s', transform: isExpanded ? 'rotate(180deg)' : 'none' }}>
                        ▼
                      </span>
                    </div>
                  </div>
                  {isExpanded && (
                    <table>
                      <thead>
                        <tr>
                          <th>الوثيقة</th>
                          <th>الرقم</th>
                          <th>الانتهاء</th>
                          <th>الحالة</th>
                          <th>أُرسلت</th>
                          <th>إجراءات</th>
                        </tr>
                      </thead>
                      <tbody>
                        {captainDocs.map((doc) => {
                          const expired = doc.expires_at ? new Date(doc.expires_at) < new Date() : false;
                          return (
                            <tr key={doc.id}>
                              <td>
                                {TYPE_LABELS[doc.type] ?? doc.type}
                                {doc.side !== 'single' ? ` — ${doc.side === 'front' ? 'أمامي' : 'خلفي'}` : ''}
                              </td>
                              <td style={{ direction: 'ltr' }}>{doc.number ?? '—'}</td>
                              <td>
                                {doc.expires_at ? (
                                  <span style={{ color: expired ? 'var(--danger)' : undefined }}>
                                    {new Date(doc.expires_at).toLocaleDateString('ar-EG')}
                                  </span>
                                ) : (
                                  '—'
                                )}
                              </td>
                              <td>
                                <Badge
                                  tone={
                                    doc.status === 'approved'
                                      ? 'ok'
                                      : doc.status === 'rejected'
                                        ? 'danger'
                                        : 'warn'
                                  }
                                >
                                  {doc.status === 'approved'
                                    ? 'معتمدة'
                                    : doc.status === 'rejected'
                                      ? 'مرفوضة'
                                      : doc.status === 'pending'
                                        ? 'قيد المراجعة'
                                        : 'غير مرفوعة'}
                                </Badge>
                                {doc.reject_reason ? (
                                  <div style={{ fontSize: 11, color: 'var(--danger)' }}>{doc.reject_reason}</div>
                                ) : null}
                              </td>
                              <td style={{ fontSize: 12 }}>{date(doc.created_at)}</td>
                              <td>
                                <div className="row">
                                  <button className="ghost small" onClick={() => void preview(doc)}>
                                    معاينة
                                  </button>
                                  <button className="success small" onClick={() => void review(doc, 'approved')}>
                                    اعتماد
                                  </button>
                                  <button className="danger small" onClick={() => void review(doc, 'rejected')}>
                                    رفض
                                  </button>
                                </div>
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>
    </>
  );
}
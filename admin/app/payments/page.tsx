'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Badge, Empty, Loading, Notice, PageHead, Stat, date, money } from '@/components/ui';

type UserRef = { name: string | null; phone: string | null } | null;

type TopUp = {
  id: string;
  user_id: string;
  provider: string;
  amount: number;
  sender_number: string;
  proof_url: string;
  status: 'pending' | 'approved' | 'rejected';
  review_note: string | null;
  created_at: string;
  reviewed_at: string | null;
  users: UserRef;
};

type Withdrawal = {
  id: string;
  user_id: string;
  provider: string;
  account_number: string;
  amount: number;
  status: 'pending' | 'approved' | 'rejected';
  review_note: string | null;
  created_at: string;
  reviewed_at: string | null;
  users: UserRef;
};

const providerLabel = (value: string) =>
  value === 'etisalat_cash'
    ? 'اتصالات كاش'
    : value === 'instapay'
      ? 'إنستا باي'
      : 'فودافون كاش';

const statusTone = (status: string): 'ok' | 'warn' | 'danger' =>
  status === 'approved' ? 'ok' : status === 'rejected' ? 'danger' : 'warn';

const statusLabel = (status: string) =>
  status === 'approved' ? 'معتمد' : status === 'rejected' ? 'مرفوض' : 'قيد المراجعة';

export default function PaymentsPage() {
  const [tab, setTab] = useState<'topups' | 'withdrawals'>('topups');
  const [status, setStatus] = useState<'pending' | 'approved' | 'rejected' | 'all'>('pending');
  const [topUps, setTopUps] = useState<TopUp[]>([]);
  const [withdrawals, setWithdrawals] = useState<Withdrawal[]>([]);
  const [proofs, setProofs] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(true);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    setMessage(null);

    // Both tables point at users twice (user_id and reviewed_by), so the embed
    // must name the foreign key; otherwise PostgREST answers 300.
    let topQuery = sb
      .from('topup_requests')
      .select('*, users!topup_requests_user_id_fkey(name, phone)')
      .order('created_at', { ascending: false })
      .limit(200);
    let wdQuery = sb
      .from('withdrawal_requests')
      .select('*, users!withdrawal_requests_user_id_fkey(name, phone)')
      .order('created_at', { ascending: false })
      .limit(200);
    if (status !== 'all') {
      topQuery = topQuery.eq('status', status);
      wdQuery = wdQuery.eq('status', status);
    }

    const [topRes, wdRes] = await Promise.all([topQuery, wdQuery]);
    if (topRes.error || wdRes.error) {
      const detail = topRes.error?.message ?? wdRes.error?.message ?? '';
      setMessage({
        tone: 'error',
        text: `تعذّر تحميل الطلبات.${detail ? ` (${detail})` : ''}`,
      });
      setLoading(false);
      return;
    }

    const tops = (topRes.data ?? []) as TopUp[];
    setTopUps(tops);
    setWithdrawals((wdRes.data ?? []) as Withdrawal[]);

    if (tops.length) {
      const paths = tops.map((row) => row.proof_url).filter(Boolean);
      const { data: signed } = await sb.storage.from('payment-proofs').createSignedUrls(paths, 3600);
      const map: Record<string, string> = {};
      for (const entry of signed ?? []) {
        if (entry.path && entry.signedUrl) map[entry.path] = entry.signedUrl;
      }
      setProofs(map);
    } else {
      setProofs({});
    }
    setLoading(false);
  }, [status]);

  useEffect(() => {
    void load();
  }, [load]);

  const pending = useMemo(
    () => ({
      topups: topUps.filter((row) => row.status === 'pending'),
      withdrawals: withdrawals.filter((row) => row.status === 'pending'),
    }),
    [topUps, withdrawals],
  );

  const approveTopUp = async (row: TopUp) => {
    const sb = getSupabase();
    if (!sb) return;
    setBusyId(row.id);
    const { error } = await sb.rpc('approve_topup', {
      p_id: row.id,
      p_note: 'تم التحقق من التحويل واعتماده',
    });
    setBusyId(null);
    if (error) {
      setMessage({ tone: 'error', text: 'تعذّر اعتماد الإيداع. راجع صورة التحويل ثم أعد المحاولة.' });
      return;
    }
    setMessage({ tone: 'ok', text: `تمت إضافة ${money(row.amount)} إلى محفظة العميل.` });
    void load();
  };

  const rejectTopUp = async (row: TopUp) => {
    const reason = window.prompt('سبب رفض الإيداع؟', 'لم يتم العثور على التحويل');
    if (reason === null) return;
    const sb = getSupabase();
    if (!sb) return;
    setBusyId(row.id);
    const { error } = await sb.rpc('reject_topup', { p_id: row.id, p_note: reason });
    setBusyId(null);
    if (error) {
      setMessage({ tone: 'error', text: 'تعذّر رفض الطلب.' });
      return;
    }
    setMessage({ tone: 'ok', text: 'تم رفض الإيداع وإبلاغ العميل بالسبب.' });
    void load();
  };

  const approveWithdrawal = async (row: Withdrawal) => {
    const sb = getSupabase();
    if (!sb) return;
    setBusyId(row.id);
    const { error } = await sb.rpc('approve_withdrawal', {
      p_id: row.id,
      p_note: 'تم تحويل المبلغ إلى محفظة العميل',
    });
    setBusyId(null);
    if (error) {
      setMessage({
        tone: 'error',
        text:
          error.message.includes('insufficient_balance')
            ? 'رصيد المستخدم لا يكفي لهذا السحب — ارفض الطلب أو عدّل المبلغ.'
            : 'تعذّر اعتماد السحب.',
      });
      return;
    }
    setMessage({ tone: 'ok', text: `تم خصم ${money(row.amount)} وتسجيل التحويل.` });
    void load();
  };

  const rejectWithdrawal = async (row: Withdrawal) => {
    const reason = window.prompt('سبب رفض السحب؟', 'تعذّر التحويل — راجع رقم المحفظة');
    if (reason === null) return;
    const sb = getSupabase();
    if (!sb) return;
    setBusyId(row.id);
    const { error } = await sb.rpc('reject_withdrawal', { p_id: row.id, p_note: reason });
    setBusyId(null);
    if (error) {
      setMessage({ tone: 'error', text: 'تعذّر رفض السحب.' });
      return;
    }
    setMessage({ tone: 'ok', text: 'تم رفض طلب السحب.' });
    void load();
  };

  return (
    <>
      <PageHead
        title="مدفوعات المحفظة"
        subtitle="مراجعة تحويلات فودافون كاش واتصالات كاش: صورة الإيصال أولًا، ثم اعتماد يضيف الرصيد أو خصم يخصم السحب."
        actions={
          <button type="button" className="btn btn-ghost" onClick={() => void load()} disabled={loading}>
            {loading ? 'جارٍ التحديث…' : 'تحديث القائمة'}
          </button>
        }
        meta={
          <Badge tone={pending.topups.length + pending.withdrawals.length > 0 ? 'warn' : 'neutral'}>
            {pending.topups.length + pending.withdrawals.length} طلب مستني قرارك
          </Badge>
        }
      />
      {message ? (
        <Notice tone={message.tone === 'ok' ? 'ok' : 'error'}>{message.text}</Notice>
      ) : null}

      <div className="grid stats">
        <Stat label="إيداعات بانتظار المراجعة" value={loading ? '…' : pending.topups.length} />
        <Stat
          label="قيمة الإيداعات المعلّقة"
          value={money(pending.topups.reduce((sum, row) => sum + Number(row.amount), 0))}
        />
        <Stat label="سحوبات بانتظار المراجعة" value={loading ? '…' : pending.withdrawals.length} />
        <Stat
          label="قيمة السحوبات المعلّقة"
          value={money(pending.withdrawals.reduce((sum, row) => sum + Number(row.amount), 0))}
        />
      </div>

      <div className="row" style={{ marginTop: 14, marginBottom: 12, flexWrap: 'wrap' }}>
        <button className={tab === 'topups' ? '' : 'ghost'} onClick={() => setTab('topups')}>
          إيداعات ({topUps.length})
        </button>
        <button
          className={tab === 'withdrawals' ? '' : 'ghost'}
          onClick={() => setTab('withdrawals')}
        >
          سحوبات ({withdrawals.length})
        </button>
        <div className="spacer" />
        <select
          value={status}
          onChange={(e) =>
            setStatus(e.target.value as 'pending' | 'approved' | 'rejected' | 'all')
          }
          style={{ maxWidth: 180 }}
        >
          <option value="pending">قيد المراجعة</option>
          <option value="approved">معتمد</option>
          <option value="rejected">مرفوض</option>
          <option value="all">الكل</option>
        </select>
        <button className="ghost" onClick={() => void load()}>
          تحديث
        </button>
      </div>

      {tab === 'topups' ? (
        loading ? (
          <Loading rows={3} cols={3} />
        ) : topUps.length === 0 ? (
          <Empty title="لا توجد طلبات إيداع بهذه الحالة" icon="💳">
            جرّب تغيير الحالة من «قيد المراجعة» إلى «الكل».
          </Empty>
        ) : (
          <div style={{ display: 'grid', gap: 12 }}>
            {topUps.map((row) => (
              <div key={row.id} className="card">
                <div className="row" style={{ alignItems: 'flex-start', flexWrap: 'wrap' }}>
                  <div style={{ flex: 1, minWidth: 220 }}>
                    <div style={{ fontWeight: 700 }}>
                      {row.users?.name ?? 'مستخدم'} — {providerLabel(row.provider)}
                    </div>
                    <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', direction: 'ltr' }}>
                      {row.users?.phone ?? row.user_id.slice(0, 8)} • من {row.sender_number}
                    </div>
                    <div style={{ marginTop: 6 }}>
                      <Badge tone={statusTone(row.status)}>{statusLabel(row.status)}</Badge>{' '}
                      <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>{date(row.created_at)}</span>
                    </div>
                    {row.review_note ? (
                      <div style={{ fontSize: 'var(--fs-xs)', marginTop: 6 }}>ملاحظة: {row.review_note}</div>
                    ) : null}
                  </div>
                  <div style={{ textAlign: 'left', minWidth: 130 }}>
                    <div style={{ fontSize: 'var(--fs-xl)', fontWeight: 700 }}>{money(row.amount)}</div>
                    {row.proof_url ? (
                      <a
                        className="ghost"
                        style={{ display: 'inline-block', marginTop: 6, fontSize: 'var(--fs-xs)' }}
                        href={proofs[row.proof_url] ?? '#'}
                        target="_blank"
                        rel="noreferrer"
                      >
                        عرض صورة التحويل
                      </a>
                    ) : null}
                  </div>
                </div>
                {row.status === 'pending' ? (
                  <div style={{ display: 'flex', gap: 8, marginTop: 12, flexWrap: 'wrap' }}>
                    <button disabled={busyId === row.id} onClick={() => void approveTopUp(row)}>
                      {busyId === row.id ? 'جارٍ…' : 'اعتماد وإضافة الرصيد'}
                    </button>
                    <button
                      className="ghost"
                      disabled={busyId === row.id}
                      onClick={() => void rejectTopUp(row)}
                    >
                      رفض
                    </button>
                  </div>
                ) : null}
              </div>
            ))}
          </div>
        )
      ) : loading ? (
        <Loading rows={3} cols={3} />
      ) : withdrawals.length === 0 ? (
        <Empty title="لا توجد طلبات سحب بهذه الحالة" icon="💸">
          جرّب تغيير الحالة من «قيد المراجعة» إلى «الكل».
        </Empty>
      ) : (
        <div style={{ display: 'grid', gap: 12 }}>
          {withdrawals.map((row) => (
            <div key={row.id} className="card">
              <div className="row" style={{ alignItems: 'flex-start', flexWrap: 'wrap' }}>
                <div style={{ flex: 1, minWidth: 220 }}>
                  <div style={{ fontWeight: 700 }}>
                    {row.users?.name ?? 'مستخدم'} — {providerLabel(row.provider)}
                  </div>
                  <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', direction: 'ltr' }}>
                    إلى {row.account_number} • {row.users?.phone ?? row.user_id.slice(0, 8)}
                  </div>
                  <div style={{ marginTop: 6 }}>
                    <Badge tone={statusTone(row.status)}>{statusLabel(row.status)}</Badge>{' '}
                    <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>{date(row.created_at)}</span>
                  </div>
                  {row.review_note ? (
                    <div style={{ fontSize: 'var(--fs-xs)', marginTop: 6 }}>ملاحظة: {row.review_note}</div>
                  ) : null}
                </div>
                <div style={{ fontSize: 'var(--fs-xl)', fontWeight: 700 }}>{money(row.amount)}</div>
              </div>
              {row.status === 'pending' ? (
                <div style={{ display: 'flex', gap: 8, marginTop: 12, flexWrap: 'wrap' }}>
                  <button disabled={busyId === row.id} onClick={() => void approveWithdrawal(row)}>
                    {busyId === row.id ? 'جارٍ…' : 'تم التحويل — اعتماد وخصم الرصيد'}
                  </button>
                  <button
                    className="ghost"
                    disabled={busyId === row.id}
                    onClick={() => void rejectWithdrawal(row)}
                  >
                    رفض
                  </button>
                </div>
              ) : null}
            </div>
          ))}
        </div>
      )}
    </>
  );
}

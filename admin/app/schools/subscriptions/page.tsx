'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { Badge, Empty, Notice, PageHead, Stat, date, money } from '@/components/ui';

type SeatStatus = 'pending' | 'active' | 'paused' | 'cancelled';

type Seat = {
  id: string;
  guardian_name: string;
  guardian_phone: string;
  child_name: string;
  child_grade: string;
  school_name: string;
  school_area: string;
  distance_km: number;
  vehicle: 'van' | 'sedan';
  days: number[];
  morning_time: string;
  return_time: string | null;
  round_trip: boolean;
  monthly_price: number;
  payment_method: string;
  status: SeatStatus;
  captain_id: string | null;
  captain_name: string | null;
  captain_phone: string | null;
  created_at: string;
};

type CaptainOption = {
  id: string;
  name: string;
  phone: string | null;
  vehicleTypes: string[];
};

type SchoolRow = {
  id: string;
  name: string;
  area: string;
  stages: string[];
  active: boolean;
};

const DAYS: Record<number, string> = {
  6: 'السبت',
  7: 'الأحد',
  1: 'الاثنين',
  2: 'الثلاثاء',
  3: 'الأربعاء',
  4: 'الخميس',
  5: 'الجمعة',
};

const statusLabel = (status: SeatStatus) =>
  status === 'active'
    ? 'نشط'
    : status === 'paused'
      ? 'موقوف مؤقتًا'
      : status === 'cancelled'
        ? 'ملغي'
        : 'بانتظار الاعتماد';

const statusTone = (status: SeatStatus): 'ok' | 'warn' | 'danger' =>
  status === 'active' ? 'ok' : status === 'cancelled' ? 'danger' : 'warn';

export default function SchoolsPage() {
  const [seats, setSeats] = useState<Seat[]>([]);
  const [schools, setSchools] = useState<SchoolRow[]>([]);
  const [captains, setCaptains] = useState<CaptainOption[]>([]);
  const [filter, setFilter] = useState<'all' | SeatStatus>('all');
  const [loading, setLoading] = useState(true);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const [seatRows, schoolRows, captainRows, vehicleRows] = await Promise.all([
      sb
        .from('school_subscriptions')
        .select(
          'id, guardian_name, guardian_phone, child_name, child_grade, school_name, school_area, distance_km, vehicle, days, morning_time, return_time, round_trip, monthly_price, payment_method, status, captain_id, captain_name, captain_phone, created_at',
        )
        .order('created_at', { ascending: false }),
      sb.from('schools').select('id, name, area, stages, active').order('name'),
      sb.from('users').select('id, name, phone, role').eq('role', 'captain').order('name'),
      sb.from('vehicles').select('captain_id, type, verified').eq('verified', true),
    ]);
    if (seatRows.error) {
      setMessage({
        tone: 'error',
        text: 'تعذّر تحميل اشتراكات المدارس — تأكد من تطبيق الترحيل 0022_school_transport.sql.',
      });
    } else {
      setSeats((seatRows.data ?? []) as Seat[]);
    }
    if (!schoolRows.error) setSchools((schoolRows.data ?? []) as SchoolRow[]);
    const typesByCaptain = new Map<string, string[]>();
    for (const vehicle of (vehicleRows.data ?? []) as { captain_id: string; type: string | null }[]) {
      const types = typesByCaptain.get(vehicle.captain_id) ?? [];
      if (vehicle.type && !types.includes(vehicle.type)) types.push(vehicle.type);
      typesByCaptain.set(vehicle.captain_id, types);
    }
    setCaptains(
      ((captainRows.data ?? []) as { id: string; name: string | null; phone: string | null }[]).map(
        (captain) => ({
          id: captain.id,
          name: captain.name ?? 'كابتن',
          phone: captain.phone,
          vehicleTypes: typesByCaptain.get(captain.id) ?? [],
        }),
      ),
    );
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const visible = useMemo(
    () => (filter === 'all' ? seats : seats.filter((seat) => seat.status === filter)),
    [filter, seats],
  );

  const active = seats.filter((seat) => seat.status === 'active');
  const monthlyRevenue = active.reduce((sum, seat) => sum + Number(seat.monthly_price), 0);

  const assign = async (seat: Seat, captainId: string) => {
    const sb = getSupabase();
    if (!sb) return;
    const captain = captains.find((item) => item.id === captainId) ?? null;
    const capacity = seat.vehicle === 'van' ? 12 : 4;
    if (captain) {
      const used = seats.filter(
        (item) => item.id !== seat.id && item.captain_id === captain.id && item.status !== 'cancelled',
      ).length;
      if (used >= capacity) {
        setMessage({
          tone: 'error',
          text: `لا توجد مقاعد فارغة لدى ${captain.name}: ${used} من ${capacity}.`,
        });
        return;
      }
    }
    setBusyId(seat.id);
    const { data: written, error } = await sb
      .from('school_subscriptions')
      .update({
        captain_id: captain?.id ?? null,
        captain_name: captain?.name ?? null,
        captain_phone: captain?.phone ?? null,
        status: captain ? (seat.status === 'pending' ? 'active' : seat.status) : 'pending',
        updated_at: new Date().toISOString(),
      })
      .eq('id', seat.id)
      .select('id');
    setBusyId(null);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تعيين الكابتن للمقعد: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر تعيين الكابتن للمقعد: ${NOT_WRITTEN}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text: captain
        ? `تم تعيين ${captain.name} لطالب ${seat.child_name}.`
        : `أُزيل كابتن ${seat.child_name}؛ المقعد عاد للكباتن المتاحين.`,
    });
    void load();
  };

  const update = async (seat: Seat, status: SeatStatus) => {
    const sb = getSupabase();
    if (!sb) return;
    if (status === 'cancelled' && !window.confirm(`إلغاء مقعد ${seat.child_name}؟`)) return;
    setBusyId(seat.id);
    const { data: written, error } = await sb
      .from('school_subscriptions')
      .update({ status, updated_at: new Date().toISOString() })
      .eq('id', seat.id)
      .select('id');
    setBusyId(null);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تحديث حالة الاشتراك: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر تحديث حالة الاشتراك: ${NOT_WRITTEN}` });
      return;
    }
    setMessage({ tone: 'ok', text: `تم تحديث مقعد ${seat.child_name} إلى «${statusLabel(status)}».` });
    void load();
  };

  return (
    <>
      <PageHead
        title="توصيل المدارس"
        subtitle="مقاعد الطلاب الشهرية في الفان والملاكي: اعتماد المقعد بعد مراجعة بيانات الطالب، ثم يستلمه كابتن موثّق من تطبيقه."
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      <div className="grid stats">
        <Stat label="إجمالي المقاعد" value={loading ? '…' : seats.length} />
        <Stat label="بانتظار الاعتماد" value={loading ? '…' : seats.filter((s) => s.status === 'pending').length} />
        <Stat label="مقاعد نشطة" value={loading ? '…' : active.length} />
        <Stat label="الدخل الشهري المتوقع" value={money(monthlyRevenue)} hint="مجموع أسعار المقاعد النشطة" />
      </div>

      <div className="row" style={{ marginTop: 14, marginBottom: 12, flexWrap: 'wrap' }}>
        <select
          value={filter}
          onChange={(e) => setFilter(e.target.value as 'all' | SeatStatus)}
          style={{ maxWidth: 200 }}
        >
          <option value="all">كل المقاعد</option>
          <option value="pending">بانتظار الاعتماد</option>
          <option value="active">نشط</option>
          <option value="paused">موقوف مؤقتًا</option>
          <option value="cancelled">ملغي</option>
        </select>
        <div className="spacer" />
        <button className="ghost" onClick={() => void load()}>
          تحديث
        </button>
      </div>

      {loading ? (
        <Empty>جارٍ تحميل المقاعد…</Empty>
      ) : visible.length === 0 ? (
        <Empty>لا توجد مقاعد بهذه الحالة. الاشتراكات الجديدة تظهر هنا فور إرسالها من التطبيق.</Empty>
      ) : (
        <div style={{ display: 'grid', gap: 12 }}>
          {visible.map((seat) => (
            <div key={seat.id} className="card">
              <div className="row" style={{ alignItems: 'flex-start', flexWrap: 'wrap' }}>
                <div style={{ flex: 1, minWidth: 240 }}>
                  <div style={{ fontWeight: 700 }}>
                    {seat.child_name} — {seat.child_grade}
                  </div>
                  <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
                    {seat.school_name} • {seat.school_area} •{' '}
                    {seat.vehicle === 'van' ? 'فان مدرسي' : 'سيارة ملاكي'} • {seat.distance_km ?? ''} كم
                  </div>
                  <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', marginTop: 4 }}>
                    {seat.days.map((day) => DAYS[day]).join(' • ')} — {seat.morning_time}
                    {seat.round_trip ? ` / عودة ${seat.return_time ?? '—'}` : ' • ذهاب فقط'}
                  </div>
                  <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', marginTop: 4 }}>
                    ولي الأمر: {seat.guardian_name} •{' '}
                    <span dir="ltr">{seat.guardian_phone}</span> •{' '}
                    {seat.payment_method === 'wallet' ? 'خصم من المحفظة' : 'كاش للكابتن'}
                  </div>
                  <div style={{ marginTop: 6 }}>
                    <Badge tone={statusTone(seat.status)}>{statusLabel(seat.status)}</Badge>{' '}
                    <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>{date(seat.created_at)}</span>
                  </div>
                  <div style={{ fontSize: 'var(--fs-xs)', marginTop: 6 }}>
                    الكابتن: {seat.captain_name ?? 'لم يُستلم بعد — يظهر في تطبيق الكباتن'}
                  </div>
                  <div style={{ fontSize: 'var(--fs-xs)', marginTop: 6 }}>
                    <select
                      value={seat.captain_id ?? ''}
                      disabled={busyId === seat.id || seat.status === 'cancelled'}
                      onChange={(event) => void assign(seat, event.target.value)}
                      style={{ maxWidth: 260 }}
                    >
                      <option value="">بدون كابتن</option>
                      {captains.map((captain) => {
                        const capacity = seat.vehicle === 'van' ? 12 : 4;
                        const used = seats.filter(
                          (item) =>
                            item.id !== seat.id &&
                            item.captain_id === captain.id &&
                            item.status !== 'cancelled',
                        ).length;
                        const free = Math.max(0, capacity - used);
                        const isCurrent = seat.captain_id === captain.id;
                        return (
                          <option
                            key={captain.id}
                            value={captain.id}
                            disabled={free === 0 && !isCurrent}
                          >
                            {captain.name} — متاح {free} من {capacity}
                          </option>
                        );
                      })}
                    </select>
                  </div>
                </div>
                <div style={{ textAlign: 'left', minWidth: 150 }}>
                  <div style={{ fontSize: 'var(--fs-xl)', fontWeight: 700 }}>{money(seat.monthly_price)}</div>
                  <div style={{ fontSize: 'var(--fs-2xs)', color: 'var(--muted)' }}>شهريًا • صافي الكابتن {money(Number(seat.monthly_price) * 0.9)}</div>
                  <div className="row" style={{ gap: 6, marginTop: 8, flexWrap: 'wrap', justifyContent: 'flex-end' }}>
                    {seat.status === 'pending' ? (
                      <button disabled={busyId === seat.id} onClick={() => void update(seat, 'active')}>
                        اعتماد المقعد
                      </button>
                    ) : null}
                    {seat.status === 'active' ? (
                      <button className="ghost" disabled={busyId === seat.id} onClick={() => void update(seat, 'paused')}>
                        إيقاف مؤقت
                      </button>
                    ) : null}
                    {seat.status === 'paused' ? (
                      <button className="ghost" disabled={busyId === seat.id} onClick={() => void update(seat, 'active')}>
                        استئناف
                      </button>
                    ) : null}
                    {seat.status !== 'cancelled' ? (
                      <button className="ghost" disabled={busyId === seat.id} onClick={() => void update(seat, 'cancelled')}>
                        إلغاء
                      </button>
                    ) : null}
                  </div>
                </div>
              </div>
            </div>
          ))}
        </div>
      )}

      <div className="card" style={{ marginTop: 18 }}>
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>المدارس المتعاقدة</h2>
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
          تظهر هذه القائمة للراكب عند اختيار مدرسة الطفل، ونقطة كل مدرسة هي محطة النزول للخط.
        </p>
        {schools.length === 0 ? (
          <Empty>لا توجد مدارس مسجلة — طبّق الترحيل 0022_school_transport.sql.</Empty>
        ) : (
          <div style={{ display: 'grid', gap: 8 }}>
            {schools.map((school) => (
              <div key={school.id} className="row" style={{ flexWrap: 'wrap', gap: 8 }}>
                <div style={{ flex: 1, minWidth: 200, fontWeight: 600 }}>{school.name}</div>
                <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', minWidth: 120 }}>{school.area}</div>
                <div style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', minWidth: 150 }}>
                  {(school.stages ?? []).join(' / ')}
                </div>
                <Badge tone={school.active ? 'ok' : 'warn'}>{school.active ? 'مفعّلة' : 'موقوفة'}</Badge>
              </div>
            ))}
          </div>
        )}
      </div>
    </>
  );
}

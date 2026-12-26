'use client';

import { useCallback, useEffect, useMemo, useState, type CSSProperties } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Badge, Empty, ErrorNote, Loading, Notice, PageHead, date } from '@/components/ui';

/**
 * The ratings queue (migration 20270310).
 *
 * A rating is blind and unpublished until someone decides: it does not count in
 * anyone's average, and the person it is about cannot read it. This page is the
 * only place the whole record is visible — who rated whom, on which trip, and
 * what that trip was.
 *
 * Three rules the owner set, and where each lives here:
 *
 *   1. **A low star with words is a problem.** `stars < 5 AND comment IS NOT
 *      NULL AND trim(comment) <> ''` — the same predicate the database uses, not
 *      "has text", so a comment made of spaces is not a comment. Those rows sort
 *      above everything else and are drawn in red.
 *   2. **Clicking a rating opens the trip.** The row expands into the trip's own
 *      facts: both addresses, the estimated distance, the accepted and finished
 *      times, the fare, the stage — plus who rated whom.
 *   3. **«الأمن» is its own role.** A staff account can be named a reviewer at
 *      the bottom of this page and then approves and rejects like an admin,
 *      without becoming one.
 */

type Person = { id: string; name: string | null; phone: string | null; role: string };

type Rating = {
  id: string;
  trip_id: string;
  stars: number;
  comment: string | null;
  status: 'pending' | 'approved' | 'rejected';
  created_at: string;
  reviewed_at: string | null;
  review_note: string | null;
  comment_removed_at: string | null;
  comment_removed_by: string | null;
  from_user: string;
  to_user: string;
};

type Trip = {
  id: string;
  status: string | null;
  final_price: number | null;
  distance_km: number | null;
  accepted_at: string | null;
  started_at: string | null;
  completed_at: string | null;
  cancel_reason: string | null;
  request_id: string;
};

type Request = {
  id: string;
  pickup_address: string | null;
  drop_address: string | null;
  distance_km: number | null;
  duration_min: number | null;
};

const isProblem = (rating: Rating): boolean =>
  rating.stars < 5 && (rating.comment ?? '').trim() !== '';

const card: CSSProperties = {
  border: '1px solid #e5e7eb',
  borderRadius: 12,
  padding: 12,
  marginBottom: 10,
  background: '#fff',
};

export default function RatingsPage() {
  const [status, setStatus] = useState<'pending' | 'approved' | 'rejected'>('pending');
  const [rows, setRows] = useState<Rating[]>([]);
  const [people, setPeople] = useState<Record<string, Person>>({});
  const [trips, setTrips] = useState<Record<string, Trip>>({});
  const [requests, setRequests] = useState<Record<string, Request>>({});
  const [open, setOpen] = useState<string | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [note, setNote] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [reviewers, setReviewers] = useState<Person[]>([]);
  const [query, setQuery] = useState('');
  const [found, setFound] = useState<Person[]>([]);
  // Whether the caller is an admin. «الأمن» opens this page too (20270356), and
  // `set_ratings_reviewer` is admin-only: the control is hidden rather than
  // offered and then refused.
  const [isAdmin, setIsAdmin] = useState(false);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setError('لم يتم ضبط اتصال Supabase.');
      setLoading(false);
      return;
    }
    setLoading(true);
    const { data, error: loadError } = await sb
      .from('ratings')
      .select(
        'id, trip_id, stars, comment, status, created_at, reviewed_at, review_note, comment_removed_at, comment_removed_by, from_user, to_user',
      )
      .eq('status', status)
      .order('created_at', { ascending: false })
      .limit(200);
    if (loadError) {
      setError(loadError.message);
      setLoading(false);
      return;
    }
    const list = (data ?? []) as Rating[];
    setRows(list);
    setError(null);
    setLoading(false);

    // Two plain reads instead of embeds: the names and the trip are only needed
    // for the rows on screen, and a hand-written join cannot drift from a
    // foreign key someone renames later.
    const userIds = Array.from(new Set(list.flatMap((row) => [row.from_user, row.to_user])));
    const tripIds = Array.from(new Set(list.map((row) => row.trip_id)));
    if (userIds.length) {
      const { data: users } = await sb.from('users').select('id, name, phone, role').in('id', userIds);
      const map: Record<string, Person> = {};
      ((users ?? []) as Person[]).forEach((person) => {
        map[person.id] = person;
      });
      setPeople(map);
    }
    if (tripIds.length) {
      const { data: tripRows } = await sb
        .from('trips')
        .select(
          'id, status, final_price, distance_km, accepted_at, started_at, completed_at, cancel_reason, request_id',
        )
        .in('id', tripIds);
      const tripMap: Record<string, Trip> = {};
      ((tripRows ?? []) as Trip[]).forEach((trip) => {
        tripMap[trip.id] = trip;
      });
      setTrips(tripMap);
      const requestIds = Array.from(
        new Set(((tripRows ?? []) as Trip[]).map((trip) => trip.request_id)),
      );
      if (requestIds.length) {
        const { data: requestRows } = await sb
          .from('requests')
          .select('id, pickup_address, drop_address, distance_km, duration_min')
          .in('id', requestIds);
        const requestMap: Record<string, Request> = {};
        ((requestRows ?? []) as Request[]).forEach((request) => {
          requestMap[request.id] = request;
        });
        setRequests(requestMap);
      }
    }
  }, [status]);

  const loadReviewers = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    const { data } = await sb
      .from('users')
      .select('id, name, phone, role')
      .eq('ratings_reviewer', true)
      .limit(50);
    setReviewers((data ?? []) as Person[]);
  }, []);

  useEffect(() => {
    const sb = getSupabase();
    if (!sb) return;
    void (async () => {
      const { data } = await sb.auth.getSession();
      const uid = data.session?.user.id;
      if (!uid) return;
      const { data: me } = await sb.from('users').select('role').eq('id', uid).maybeSingle();
      setIsAdmin((me as { role?: string } | null)?.role === 'admin');
    })();
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  useEffect(() => {
    void loadReviewers();
  }, [loadReviewers]);

  const decide = async (rating: Rating, decision: 'approved' | 'rejected') => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(rating.id);
    const { error: decideError } = await sb.rpc('review_rating', {
      p_rating: rating.id,
      p_status: decision,
      p_note: (note[rating.id] ?? '').trim() || null,
    });
    setBusy(null);
    if (decideError) {
      setMessage({ tone: 'error', text: decideError.message });
      return;
    }
    setMessage({
      tone: 'ok',
      text:
        decision === 'approved'
          ? 'التقييم اتاعتمد وظهر في أرشيف صاحبه.'
          : 'التقييم اترفض ومش هيتعرض.',
    });
    await load();
  };

  /**
   * Take the words down, keep the stars.
   *
   * The row stays and the text stays inside it — if the author says he never
   * wrote that, it has to be findable. The status is untouched, so removing the
   * words of a pending rating leaves it pending: this is not an approval.
   */
  const removeComment = async (rating: Rating) => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(rating.id);
    const { error: removeError } = await sb.rpc('remove_rating_comment', {
      p_rating: rating.id,
      p_note: (note[rating.id] ?? '').trim() || null,
    });
    setBusy(null);
    if (removeError) {
      setMessage({ tone: 'error', text: removeError.message });
      return;
    }
    setMessage({ tone: 'ok', text: 'التعليق اتشال. النجوم زي ما هي، والتقييم زي ما هو.' });
    await load();
  };

  const search = async () => {
    const sb = getSupabase();
    if (!sb || !query.trim()) {
      setFound([]);
      return;
    }
    const term = query.trim();
    const { data } = await sb
      .from('users')
      .select('id, name, phone, role')
      .or(`name.ilike.%${term}%,phone.ilike.%${term}%`)
      .limit(10);
    setFound((data ?? []) as Person[]);
  };

  const setReviewer = async (person: Person, on: boolean) => {
    const sb = getSupabase();
    if (!sb) return;
    const { error: flagError } = await sb.rpc('set_ratings_reviewer', {
      p_user: person.id,
      p_on: on,
    });
    if (flagError) {
      setMessage({ tone: 'error', text: flagError.message });
      return;
    }
    setMessage({
      tone: 'ok',
      text: on
        ? `${person.name ?? person.phone ?? person.id} بقى مراجع تقييمات.`
        : 'اتشالت الصلاحية.',
    });
    await loadReviewers();
  };

  // Problems first, then whatever order the database gave (newest first). The
  // sort is stable, so the rest keep their order.
  const ordered = useMemo(
    () => [...rows].sort((a, b) => Number(isProblem(b)) - Number(isProblem(a))),
    [rows],
  );
  const problemCount = ordered.filter(isProblem).length;

  return (
    <div>
      <PageHead
        title="التقييمات"
        subtitle="كل تقييم مستني قرار. مفيش تقييم بيظهر لحد ما يتعتمد، ومفيش حد بيقرأ التقييم اللي عنه غير بعد الاعتماد ومن غير اسم صاحبه."
      />

      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}
      {error ? <ErrorNote message={error} onRetry={() => void load()} /> : null}

      {status === 'pending' && problemCount > 0 ? (
        <Notice tone="warn">
          {problemCount} تقييم أقل من ٥ نجوم وعليه كلام — دول فوق القائمة لأنهم اللي بيتحققوا الأول.
        </Notice>
      ) : null}

      <div style={{ display: 'flex', gap: 8, margin: '12px 0' }} role="tablist">
        {(
          [
            ['pending', 'مستنية المراجعة'],
            ['approved', 'معتمدة'],
            ['rejected', 'مرفوضة'],
          ] as const
        ).map(([value, label]) => (
          <button
            key={value}
            role="tab"
            aria-selected={status === value}
            onClick={() => setStatus(value)}
            style={{
              padding: '6px 12px',
              borderRadius: 999,
              border: '1px solid #d1d5db',
              background: status === value ? '#111827' : '#fff',
              color: status === value ? '#fff' : '#111827',
              cursor: 'pointer',
            }}
          >
            {label}
          </button>
        ))}
      </div>

      {loading ? <Loading rows={4} cols={5} /> : null}

      {!loading && ordered.length === 0 ? (
        <Empty title="مفيش تقييمات هنا">القائمة فاضية.</Empty>
      ) : null}

      <div>
        {ordered.map((rating) => {
          const problem = isProblem(rating);
          const from = people[rating.from_user];
          const to = people[rating.to_user];
          const trip = trips[rating.trip_id];
          const request = trip ? requests[trip.request_id] : undefined;
          const expanded = open === rating.id;
          return (
            <div
              key={rating.id}
              style={
                problem
                  ? { ...card, border: '2px solid #b91c1c', background: '#fef2f2' }
                  : card
              }
            >
              <button
                aria-expanded={expanded}
                onClick={() => setOpen(expanded ? null : rating.id)}
                style={{
                  display: 'flex',
                  flexWrap: 'wrap',
                  gap: 8,
                  alignItems: 'center',
                  width: '100%',
                  background: 'none',
                  border: 0,
                  padding: 0,
                  cursor: 'pointer',
                  textAlign: 'start',
                }}
              >
                <span style={{ color: '#b45309', letterSpacing: 2 }}>
                  {'★'.repeat(rating.stars)}
                  {'☆'.repeat(5 - rating.stars)}
                </span>
                <span>
                  <b>{from?.name ?? from?.phone ?? '—'}</b> قيّم <b>{to?.name ?? to?.phone ?? '—'}</b>
                </span>
                {problem ? <Badge tone="danger">مشكلة</Badge> : null}
                {rating.status === 'approved' ? <Badge tone="ok">معتمد</Badge> : null}
                {rating.status === 'rejected' ? <Badge tone="neutral">مرفوض</Badge> : null}
                <span className="text-xs" style={{ marginInlineStart: 'auto', color: '#6b7280' }}>
                  {date(rating.created_at)}
                </span>
              </button>

              {rating.comment_removed_at ? (
                <p style={{ margin: '8px 0', color: '#9ca3af' }}>
                  <s>{rating.comment ?? 'بدون تعليق'}</s>{' '}
                  <span className="text-xs">
                    — التعليق اتمسح في {date(rating.comment_removed_at)}
                  </span>
                </p>
              ) : (
                <p style={{ margin: '8px 0', color: rating.comment ? '#111827' : '#9ca3af' }}>
                  {rating.comment ? rating.comment : 'بدون تعليق'}
                </p>
              )}

              {expanded ? (
                <div className="text-sm" style={{ background: '#f9fafb', borderRadius: 8, padding: 10 }}>
                  <h4 style={{ margin: '0 0 6px' }}>الرحلة</h4>
                  {trip ? (
                    <ul style={{ margin: 0, paddingInlineStart: 18 }}>
                      <li>من: {request?.pickup_address ?? '—'}</li>
                      <li>إلى: {request?.drop_address ?? '—'}</li>
                      <li>
                        المسافة وقت الطلب: {request?.distance_km ?? '—'} كم · على الرحلة:{' '}
                        {trip.distance_km ?? '—'} كم
                      </li>
                      <li>المدة المقدّرة: {request?.duration_min ?? '—'} دقيقة · الحالة: {trip.status ?? '—'}</li>
                      <li>
                        قبول: {trip.accepted_at ? date(trip.accepted_at) : '—'} · إنهاء:{' '}
                        {trip.completed_at ? date(trip.completed_at) : '—'}
                      </li>
                      <li>الأجرة: {trip.final_price ?? '—'} · سبب الإلغاء: {trip.cancel_reason ?? '—'}</li>
                      <li>رقم الرحلة: {trip.id}</li>
                    </ul>
                  ) : (
                    <p>الرحلة مش موجودة أو مش مقروءة.</p>
                  )}
                  <h4 style={{ margin: '10px 0 6px' }}>مين قيّم مين</h4>
                  <ul style={{ margin: 0, paddingInlineStart: 18 }}>
                    <li>
                      الكاتب: {from?.name ?? '—'} · {from?.phone ?? '—'} · {from?.role ?? '—'}
                    </li>
                    <li>
                      المقصود: {to?.name ?? '—'} · {to?.phone ?? '—'} · {to?.role ?? '—'}
                    </li>
                  </ul>
                  {rating.reviewed_at ? (
                    <p style={{ color: '#6b7280', marginBottom: 0 }}>
                      اتراجع في {date(rating.reviewed_at)}
                      {rating.review_note ? ` — ${rating.review_note}` : ''}
                    </p>
                  ) : null}
                </div>
              ) : null}

              {rating.status === 'pending' ? (
                <div style={{ display: 'flex', gap: 8, marginTop: 10, flexWrap: 'wrap' }}>
                  <input
                    placeholder="ملاحظة (بتظهر لصاحب التقييم لو اترفض)"
                    value={note[rating.id] ?? ''}
                    onChange={(event) => setNote({ ...note, [rating.id]: event.target.value })}
                    style={{ flex: '1 1 220px', padding: '6px 10px', border: '1px solid #d1d5db', borderRadius: 8 }}
                  />
                  <button
                    disabled={busy === rating.id}
                    onClick={() => void decide(rating, 'approved')}
                    style={{ padding: '6px 14px', borderRadius: 8, border: 0, background: '#047857', color: '#fff', cursor: 'pointer' }}
                  >
                    اعتماد
                  </button>
                  <button
                    disabled={busy === rating.id}
                    onClick={() => void decide(rating, 'rejected')}
                    style={{ padding: '6px 14px', borderRadius: 8, border: '1px solid #b91c1c', background: '#fff', color: '#b91c1c', cursor: 'pointer' }}
                  >
                    رفض
                  </button>
                  {rating.comment && !rating.comment_removed_at ? (
                    <button
                      disabled={busy === rating.id}
                      onClick={() => void removeComment(rating)}
                      title="النجوم تفضل زي ما هي، الكلام بس هو اللي بيتشال"
                      style={{ padding: '6px 14px', borderRadius: 8, border: '1px solid #6b7280', background: '#fff', color: '#374151', cursor: 'pointer' }}
                    >
                      امسح التعليق
                    </button>
                  ) : null}
                </div>
              ) : (
                // A decided rating can still lose its words: an approval is not
                // a promise that the sentence was acceptable.
                rating.comment && !rating.comment_removed_at ? (
                  <div style={{ display: 'flex', gap: 8, marginTop: 10 }}>
                    <button
                      disabled={busy === rating.id}
                      onClick={() => void removeComment(rating)}
                      title="النجوم تفضل زي ما هي، الكلام بس هو اللي بيتشال"
                      style={{ padding: '6px 14px', borderRadius: 8, border: '1px solid #6b7280', background: '#fff', color: '#374151', cursor: 'pointer' }}
                    >
                      امسح التعليق
                    </button>
                  </div>
                ) : null
              )}
            </div>
          );
        })}
      </div>

      {isAdmin ? (
        <>
      <h3 style={{ marginTop: 24 }}>مراجعو التقييمات («الأمن»)</h3>
      <p className="text-sm" style={{ color: '#6b7280' }}>
        المراجع بيعتمد ويرفض زي الأدمن، من غير ما يبقى أدمن. الصلاحية بتتفتح وتتقفل من هنا.
      </p>
      {reviewers.length === 0 ? (
        <p style={{ color: '#6b7280' }}>مفيش مراجعين مسمّين لسه.</p>
      ) : null}
      {reviewers.map((person) => (
        <div key={person.id} style={{ ...card, display: 'flex', alignItems: 'center', gap: 8 }}>
          <span>
            {person.name ?? '—'} · {person.phone ?? '—'}
          </span>
          <button
            onClick={() => void setReviewer(person, false)}
            style={{ marginInlineStart: 'auto', padding: '4px 12px', borderRadius: 8, border: '1px solid #d1d5db', background: '#fff', cursor: 'pointer' }}
          >
            شيل الصلاحية
          </button>
        </div>
      ))}
      <div style={{ display: 'flex', gap: 8, margin: '10px 0' }}>
        <input
          placeholder="اسم أو رقم الموبايل"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          style={{ flex: '1 1 220px', padding: '6px 10px', border: '1px solid #d1d5db', borderRadius: 8 }}
        />
        <button
          onClick={() => void search()}
          style={{ padding: '6px 14px', borderRadius: 8, border: '1px solid #d1d5db', background: '#fff', cursor: 'pointer' }}
        >
          دوّر
        </button>
      </div>
      {found.map((person) => (
        <div key={person.id} style={{ ...card, display: 'flex', alignItems: 'center', gap: 8 }}>
          <span>
            {person.name ?? '—'} · {person.phone ?? '—'} · {person.role}
          </span>
          <button
            onClick={() => void setReviewer(person, true)}
            style={{ marginInlineStart: 'auto', padding: '4px 12px', borderRadius: 8, border: 0, background: '#047857', color: '#fff', cursor: 'pointer' }}
          >
            خلّيه مراجع
          </button>
        </div>
      ))}
        </>
      ) : null}
    </div>
  );
}

'use client';

import { useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { useAsync } from '@/lib/use-async';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  PageHeader,
  Panel,
  SkeletonTable,
  btnCls,
  quietCls,
} from '@/components/kit';

/**
 * The document matrix, edited by the operator instead of by migration.
 *
 * `role_required_documents` is what the app reads to decide which papers a role
 * owes, whether each is mandatory, and which side of it. Before this screen the
 * matrix lived in SQL files, so every change to it was a deploy and every
 * mistake shipped as one — the duplicate rows a captain saw, and a licence that
 * existed on one side only.
 *
 * Two things about this table that the screen says out loud, because both have
 * already caused a bad release:
 *   - a captain's rows repeat per vehicle class, and the app collapses them by
 *     (paper, side), so `required` must agree across a paper's classes;
 *   - the app reads this table for every role it gates, so a row deleted here
 *     stops being asked for the moment the app reloads.
 */

type Row = {
  id: string;
  role: string;
  vehicle_class: string | null;
  kitchen_type: string | null;
  doc_kind: string;
  side: string;
  required: boolean;
  sort_order: number;
};

/** The two kitchen types `20270264` gave a kitchen; null means «every kitchen». */
const KITCHEN_TYPES: { value: string; label: string }[] = [
  { value: '', label: 'كل المطابخ' },
  { value: 'home', label: 'مطبخ بيتي' },
  { value: 'restaurant', label: 'مطعم' },
];

const kitchenLabel = (value: string | null) =>
  KITCHEN_TYPES.find((k) => k.value === (value ?? ''))?.label ?? value ?? '—';

const ROLES: { value: string; label: string }[] = [
  { value: 'rider', label: 'مندوب' },
  { value: 'captain', label: 'كابتن' },
  { value: 'delivery_agent', label: 'دليفري' },
  { value: 'artisan', label: 'صنايعي' },
  { value: 'guardian', label: 'ولي أمر' },
  { value: 'cook', label: 'شيف بيتي' },
  { value: 'merchant', label: 'تاجر' },
  { value: 'admin', label: 'إدارة' },
];

const KINDS: { value: string; label: string }[] = [
  { value: 'selfie', label: 'صورة شخصية' },
  { value: 'national_id', label: 'بطاقة الرقم القومي' },
  { value: 'driving_license', label: 'رخصة القيادة' },
  { value: 'vehicle_license', label: 'رخصة المركبة' },
  { value: 'vehicle_photo', label: 'صورة المركبة' },
  { value: 'commercial_license', label: 'السجل التجاري' },
  { value: 'license_grade', label: 'درجة الرخصة' },
  { value: 'police_record', label: 'الفيش والتشبيه' },
  { value: 'health_certificate', label: 'شهادة الصحة' },
  { value: 'tax_card', label: 'بطاقة ضريبية' },
];

const SIDES: { value: string; label: string }[] = [
  { value: 'single', label: 'بلا جهة' },
  { value: 'front', label: 'أمامي' },
  { value: 'back', label: 'خلفي' },
];

const roleLabel = (value: string) => ROLES.find((r) => r.value === value)?.label ?? value;
const kindLabel = (value: string) => KINDS.find((k) => k.value === value)?.label ?? value;
const sideLabel = (value: string) => SIDES.find((s) => s.value === value)?.label ?? value;

export default function Page() {
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState<string | null>(null);

  const rows = useAsync<Row[]>(async () => {
    const sb = getSupabase();
    if (!sb) throw new Error('لم يتم ضبط اتصال قاعدة البيانات.');
    const { data, error } = await sb
      .from('role_required_documents')
      .select('id, role, vehicle_class, kitchen_type, doc_kind, side, required, sort_order')
      .order('role', { ascending: true })
      .order('sort_order', { ascending: true });
    if (error) throw new Error(error.message);
    return (data ?? []) as Row[];
  }, []);

  /**
   * Rows that name no role.
   *
   * A requirement without a role renders in the app as «مطلوب لدور .» — a
   * sentence with a hole — and files the paper under every role at once. The
   * form below always sends a role (it is rendered per role), so a row like this
   * came from SQL or from an insert that skipped the form. They are listed here
   * for a person to repair, not deleted and not guessed at: only the operator
   * knows which role the paper was meant for.
   */
  const unassigned = useMemo(
    () => (rows.data ?? []).filter((row) => (row.role ?? '').trim() === ''),
    [rows.data],
  );

  const byRole = useMemo(() => {
    const map = new Map<string, Row[]>();
    for (const row of rows.data ?? []) {
      if ((row.role ?? '').trim() === '') continue;
      const list = map.get(row.role) ?? [];
      list.push(row);
      map.set(row.role, list);
    }
    return map;
  }, [rows.data]);

  async function assignRole(row: Row, role: string) {
    if (role.trim() === '') return;
    setBusy(row.id);
    setNotice(null);
    const sb = getSupabase();
    if (!sb) {
      setBusy(null);
      setNotice('لم يتم الحفظ: اتصال قاعدة البيانات غير مضبوط.');
      return;
    }
    const { error } = await sb
      .from('role_required_documents')
      .update({ role: role.trim() })
      .eq('id', row.id);
    setBusy(null);
    if (error) {
      setNotice(`لم يتم الحفظ: ${error.message}`);
      return;
    }
    setNotice(`تم الإصلاح: ${kindLabel(row.doc_kind)} بقت على ${roleLabel(role)}.`);
    rows.reload();
  }

  /**
   * Required-or-optional is a fact about the paper, not about one vehicle class.
   *
   * The app collapses the matrix by (paper, side), so a captain whose licence is
   * required for «private» and optional for «truck» would see one row whose
   * pill depended on which row was read first — a disagreement nobody could
   * explain. So this writes the same value to every class of that paper and says
   * how many rows it touched.
   */
  async function saveRequired(row: Row, next: boolean) {
    setBusy(row.id);
    setNotice(null);
    const sb = getSupabase();
    if (!sb) {
      setBusy(null);
      setNotice('لم يتم الحفظ: اتصال قاعدة البيانات غير مضبوط.');
      return;
    }
    const { data: same, error: readError } = await sb
      .from('role_required_documents')
      .select('id')
      .eq('role', row.role)
      .eq('doc_kind', row.doc_kind)
      .eq('side', row.side);
    if (readError) {
      setBusy(null);
      setNotice(`لم يتم الحفظ: ${readError.message}`);
      return;
    }
    const ids = ((same ?? []) as { id: string }[]).map((r) => r.id);
    const { error } = await sb
      .from('role_required_documents')
      .update({ required: next })
      .in('id', ids.length > 0 ? ids : [row.id]);
    setBusy(null);
    if (error) {
      setNotice(`لم يتم الحفظ: ${error.message}`);
      return;
    }
    setNotice(
      ids.length > 1
        ? `تم الحفظ: ${next ? 'إلزامي' : 'اختياري'} لكل فئات ${kindLabel(row.doc_kind)} (${ids.length} صف).`
        : `تم الحفظ: ${next ? 'إلزامي' : 'اختياري'}.`,
    );
    rows.reload();
  }

  /**
   * Moves a row one place up or down inside its role.
   *
   * The order a person photographs their papers in is the order he reads them
   * here, so the number has to be movable — a read-only sort column in a screen
   * whose job is ordering is a gap on the first day. Every row of that role is
   * renumbered 1..n after the swap, because two rows sharing a number is the
   * state that makes the order depend on which row the database returns first.
   */
  async function move(row: Row, dir: -1 | 1) {
    const list: Row[] = byRole.get(row.role) ?? [];
    const index = list.findIndex((r: Row) => r.id === row.id);
    const target = index + dir;
    if (index < 0 || target < 0 || target >= list.length) return;
    const sb = getSupabase();
    if (!sb) {
      setNotice('لم يتم الحفظ: اتصال قاعدة البيانات غير مضبوط.');
      return;
    }
    const next: Row[] = [...list];
    [next[index], next[target]] = [next[target], next[index]];
    setBusy(row.id);
    for (let i = 0; i < next.length; i += 1) {
      if (next[i].sort_order === i + 1) continue;
      const { error } = await sb
        .from('role_required_documents')
        .update({ sort_order: i + 1 })
        .eq('id', next[i].id);
      if (error) {
        setBusy(null);
        setNotice(`لم يتم الترتيب: ${error.message}`);
        rows.reload();
        return;
      }
    }
    setBusy(null);
    setNotice(
      `تم الترتيب: ${kindLabel(row.doc_kind)} — ${sideLabel(row.side)} بقت رقم ${target + 1} في ${roleLabel(row.role)}.`,
    );
    rows.reload();
  }

  async function remove(row: Row) {
    setBusy(row.id);
    setNotice(null);
    const sb = getSupabase();
    if (!sb) {
      setBusy(null);
      setNotice('لم يتم الحذف: اتصال قاعدة البيانات غير مضبوط.');
      return;
    }
    const { error } = await sb.from('role_required_documents').delete().eq('id', row.id);
    setBusy(null);
    if (error) {
      setNotice(`لم يتم الحذف: ${error.message}`);
      return;
    }
    setNotice(`تم الحذف: ${kindLabel(row.doc_kind)} — ${sideLabel(row.side)} من ${roleLabel(row.role)}.`);
    rows.reload();
  }

  return (
    <>
      <PageHeader
        title="مستندات الأدوار"
        subtitle="الورق اللي كل دور محتاجه، إلزامي ولا اختياري، وأمامي ولا خلفي. التطبيق بيقرأ الجدول ده على طول."
      />

      {notice ? (
        <Panel>
          <p style={{ margin: 0 }}>{notice}</p>
        </Panel>
      ) : null}

      {rows.loading ? <SkeletonTable rows={6} cols={5} /> : null}
      {rows.error ? <ErrorState message={rows.error} onRetry={rows.reload} /> : null}

      {!rows.loading && !rows.error && (rows.data ?? []).length === 0 ? (
        <EmptyState title="مفيش صفوف" message="أضف أول ورقة من الفورم تحت." />
      ) : null}

      {/* A requirement with no role is the «مطلوب لدور .» row: it is repaired
          here, with a role chosen by the operator, or not at all. */}
      {unassigned.length > 0 ? (
        <Panel
          title={`صفوف من غير دور — ${unassigned.length}`}
          description="الورقة دي مطلوبة من غير ما تقول من مين. لحد ما تختار الدور، التطبيق بيعرضها «مطلوب لدور .» وبيحسبها على كل الأدوار."
        >
          <table className="table">
            <thead>
              <tr>
                <th>الورقة</th>
                <th>الجهة</th>
                <th>الدور</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {unassigned.map((row) => (
                <tr key={row.id}>
                  <td>{kindLabel(row.doc_kind)}</td>
                  <td>{sideLabel(row.side)}</td>
                  <td>
                    <select
                      defaultValue=""
                      disabled={busy === row.id}
                      onChange={(e) => assignRole(row, e.target.value)}
                    >
                      <option value="">اختر الدور</option>
                      {ROLES.map((role) => (
                        <option key={role.value} value={role.value}>
                          {role.label}
                        </option>
                      ))}
                    </select>
                  </td>
                  <td>
                    <Badge tone="warning">من غير دور</Badge>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </Panel>
      ) : null}

      {!rows.loading && !rows.error
        ? ROLES.map((role) => {
            const list = byRole.get(role.value) ?? [];
            return (
              <Panel
                key={role.value}
                title={`${role.label} — ${list.length} ورقة`}
                description={
                  list.length === 0
                    ? 'الدور ده مفيهوش ولا ورقة، يعني التطبيق مش بيطلب منه حاجة.'
                    : undefined
                }
              >
                <table className="table">
                  <thead>
                    <tr>
                      <th>الورقة</th>
                      <th>الجهة</th>
                      <th>الفئة</th>
                      <th>المطبخ</th>
                      <th>إلزامي؟</th>
                      <th>الترتيب</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {list.map((row) => (
                      <tr key={row.id}>
                        <td>{kindLabel(row.doc_kind)}</td>
                        <td>{sideLabel(row.side)}</td>
                        <td>{row.vehicle_class ?? '—'}</td>
                        <td>{kitchenLabel(row.kitchen_type)}</td>
                        <td>
                          <input
                            type="checkbox"
                            checked={row.required}
                            disabled={busy === row.id}
                            onChange={(e) => saveRequired(row, e.target.checked)}
                            aria-label={`${kindLabel(row.doc_kind)} ${sideLabel(row.side)} إلزامي`}
                          />
                          {row.required ? <Badge tone="ok">إلزامي</Badge> : <Badge tone="neutral">اختياري</Badge>}
                        </td>
                        <td>
                          <span style={{ display: 'inline-flex', gap: 4, alignItems: 'center' }}>
                            <button
                              type="button"
                              className={quietCls}
                              disabled={busy === row.id}
                              onClick={() => move(row, -1)}
                              aria-label={`قدّم ${kindLabel(row.doc_kind)}`}
                            >
                              ↑
                            </button>
                            <span>{row.sort_order}</span>
                            <button
                              type="button"
                              className={quietCls}
                              disabled={busy === row.id}
                              onClick={() => move(row, 1)}
                              aria-label={`أخّر ${kindLabel(row.doc_kind)}`}
                            >
                              ↓
                            </button>
                          </span>
                        </td>
                        <td>
                          <button
                            type="button"
                            className={quietCls}
                            disabled={busy === row.id}
                            onClick={() => remove(row)}
                          >
                            حذف
                          </button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
                <AddRow role={role.value} onAdded={rows.reload} onNotice={setNotice} />
              </Panel>
            );
          })
        : null}
    </>
  );
}

function AddRow({
  role,
  onAdded,
  onNotice,
}: {
  role: string;
  onAdded: () => void;
  onNotice: (message: string) => void;
}) {
  const [kind, setKind] = useState(KINDS[0].value);
  const [side, setSide] = useState('single');
  const [vehicleClass, setVehicleClass] = useState('');
  const [kitchenType, setKitchenType] = useState('');
  const [required, setRequired] = useState(true);
  const [saving, setSaving] = useState(false);

  async function add() {
    // A requirement names a role. The form is rendered per role so this cannot
    // happen from here today, but the rule belongs on the write as well: a row
    // with no role renders as «مطلوب لدور .» in the app.
    if (role.trim() === '') {
      onNotice('لم تتم الإضافة: الصف من غير دور.');
      return;
    }
    setSaving(true);
    const sb = getSupabase();
    if (!sb) {
      setSaving(false);
      onNotice('لم تتم الإضافة: اتصال قاعدة البيانات غير مضبوط.');
      return;
    }
    const { error } = await sb.from('role_required_documents').insert({
      role,
      doc_kind: kind,
      side,
      required,
      vehicle_class: vehicleClass.trim() === '' ? null : vehicleClass.trim(),
      kitchen_type: kitchenType === '' ? null : kitchenType,
      sort_order: 50,
    });
    setSaving(false);
    if (error) {
      onNotice(`لم تتم الإضافة: ${error.message}`);
      return;
    }
    onNotice(`تمت الإضافة: ${kindLabel(kind)} — ${sideLabel(side)} إلى ${roleLabel(role)}.`);
    onAdded();
  }

  return (
    <div style={{ display: 'flex', gap: 12, alignItems: 'flex-end', flexWrap: 'wrap', marginTop: 12 }}>
      <Field label="الورقة">
        <select value={kind} onChange={(e) => setKind(e.target.value)}>
          {KINDS.map((k) => (
            <option key={k.value} value={k.value}>
              {k.label}
            </option>
          ))}
        </select>
      </Field>
      <Field label="الجهة">
        <select value={side} onChange={(e) => setSide(e.target.value)}>
          {SIDES.map((s) => (
            <option key={s.value} value={s.value}>
              {s.label}
            </option>
          ))}
        </select>
      </Field>
      <Field label="الفئة" hint="للكابتن بس: private / scooter / truck … وسيبها فاضية لو مش خاصة بفئة.">
        <input value={vehicleClass} onChange={(e) => setVehicleClass(e.target.value)} placeholder="—" />
      </Field>
      <Field label="المطبخ" hint="للمطبخ بس: مطبخ بيتي ولا مطعم. سيبها «كل المطابخ» لو الورقة على أي مطبخ.">
        <select value={kitchenType} onChange={(e) => setKitchenType(e.target.value)}>
          {KITCHEN_TYPES.map((k) => (
            <option key={k.value} value={k.value}>
              {k.label}
            </option>
          ))}
        </select>
      </Field>
      <Field label="إلزامي؟">
        <input
          type="checkbox"
          checked={required}
          onChange={(e) => setRequired(e.target.checked)}
          aria-label="إلزامي"
        />
      </Field>
      <button type="button" className={btnCls} disabled={saving} onClick={add}>
        {saving ? 'جاري الحفظ…' : 'إضافة'}
      </button>
    </div>
  );
}

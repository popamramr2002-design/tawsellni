'use client';

import { useEffect, useMemo, useState } from 'react';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  Modal,
  PageHeader,
  Panel,
  SkeletonTable,
  Tabs,
  btnCls,
  cx,
  ghostCls,
  inputCls,
  tableCls,
  tdCls,
  thCls,
} from '@/components/kit';
import { ConfirmButton } from '@/components/confirm';
import { useToast } from '@/components/toast';
import { statusOf } from '@/lib/status';
import { RIDE_VEHICLE_LABELS } from '@/lib/catalogue';
import { dateOnly, dateTime, downloadCsv, isoStamp } from '@/lib/format';
import { buildRoleDocumentGroups } from '@/lib/user-documents';
import { SupportThread } from '@/components/support-thread';
import { requireClient } from '@/lib/settings';
import { useAsync, useDebounced } from '@/lib/use-async';
import { orderKindLabel, useServiceNames } from '@/lib/order-kinds';

type Role = 'rider' | 'captain' | 'parent' | 'admin';
type TabId = Role | 'docs' | 'gender';

type RoleAssignment = { role: string; status: string; active: boolean; blocked_until?: string | null; block_reason?: string | null };

type RoleRequest = {
  id: string;
  role: string;
  status: string;
  reject_reason: string | null;
  created_at: string;
};

type UserRow = {
  id: string;
  name: string;
  phone: string;
  role: string;
  status: string;
  rating: number;
  created_at: string;
  trips: number;
  vehicle: string;
  docs_verified: boolean;
  female_verified: boolean;
  attention: boolean;
  children: number;
  active_subs: number;
  roles: RoleAssignment[];
  /** عمولة خاصة شغالة دلوقتي، لو فيه. انتهت خلاص يعني مش موجودة هنا. */
  override?: { percentage: number; starts_at: string; ends_at: string | null } | null;
};

type Doc = {
  id: string;
  user_id: string;
  role: string | null;
  type: string;
  side: string;
  file_url: string | null;
  status: 'missing' | 'pending' | 'approved' | 'rejected';
  reject_reason: string | null;
  expires_at: string | null;
  created_at: string;
  number: string | null;
};

type Verification = {
  id: string;
  user_id: string;
  role: string;
  declared_gender: string;
  id_front_path: string | null;
  id_back_path: string | null;
  selfie_path: string | null;
  status: string;
  reject_reason: string | null;
  created_at: string;
  reviewed_at: string | null;
};

type Rating = {
  id: string;
  trip_id: string;
  from_user: string;
  to_user: string;
  stars: number;
  comment: string | null;
  created_at: string;
};

type Complaint = {
  id: string;
  trip_id: string | null;
  from_user: string;
  subject: string;
  body: string;
  status: string;
  admin_reply: string | null;
  created_at: string;
};

type Violation = {
  id: string;
  captain_id: string;
  type: string;
  note: string | null;
  penalty_amount: number;
  block_days: number;
  created_at: string;
};

type AdminNote = {
  id: string;
  user_id: string;
  note: string;
  tag: string | null;
  order_kind: string | null;
  order_id: string | null;
  created_by: string | null;
  /** Resolved from created_by: which admin wrote it. */
  author?: string | null;
  created_at: string;
};

const NOTE_TAG_LABEL: Record<string, string> = {
  cancellations: 'إلغاءات متكررة',
  dispute: 'نزاع',
  warning: 'إنذار',
  praise: 'شكر',
};

type Trip = {
  id: string;
  rider_id: string | null;
  captain_id?: string | null;
  status: string;
  suggested_price: number | null;
  rider_price: number | null;
  pickup_address: string | null;
  drop_address: string | null;
  created_at: string;
};

type CaptainProfile = {
  user_id: string;
  trips_count: number;
  complaints_count: number;
  experience_years: number;
  active: boolean;
  docs_verified: boolean;
  is_female_verified: boolean;
  blocked_until: string | null;
  level_id: string | null;
};

type Vehicle = {
  id: string;
  captain_id: string;
  type: string;
  brand: string | null;
  model: string | null;
  plate: string | null;
  color: string | null;
  year: number | null;
  verified: boolean;
  reject_reason: string | null;
  is_active: boolean;
  photo_front_url: string | null;
  photo_back_url: string | null;
  photo_plate_url: string | null;
};

type RequiredDoc = {
  role: string;
  doc_kind: string;
  side: string;
  required: boolean;
  sort_order: number;
};

type UserDetail = {
  user: UserRow & {
    gender: string | null;
    gender_verified: boolean | null;
    status: string;
    rating: number;
    created_at: string;
  };
  captain: CaptainProfile | null;
  vehicles: Vehicle[];
  documents: Doc[];
  requiredDocuments: RequiredDoc[];
  genderVerifications: Verification[];
  trips: Trip[];
  ratingsReceived: Rating[];
  ratingsGiven: Rating[];
  complaints: Complaint[];
  violations: Violation[];
  notes: AdminNote[];
  roles: RoleAssignment[];
  roleRequests: RoleRequest[];
};

const PAGE_SIZE_OPTIONS = [10, 20, 50] as const;
const ROLE_VALUES = ['rider', 'captain', 'guardian', 'artisan', 'delivery_agent', 'cook', 'merchant', 'admin'] as const;

const ROLE_LABELS: Record<string, string> = {
  rider: 'راكب',
  captain: 'كابتن',
  parent: 'ولي أمر',
  guardian: 'ولي أمر',
  artisan: 'صنايعي',
  delivery_agent: 'مندوب توصيل',
  // A home cook: her role is created by the operator when a kitchen is linked,
  // never by her choosing it. Without this label she is unfilterable here, and
  // the users list is where the operator goes when a kitchen misbehaves.
  cook: 'طباخة',
  // `20270282` made merchant a real role, with its own papers in `20270283`.
  // Without it here the person panel printed the raw key «merchant», the role
  // filter did not offer تاجر at all, and a merchant could not be given the
  // role from the one screen that gives roles.
  merchant: 'تاجر',
  admin: 'إدارة',
};

/** The vehicle class the panel prints: the Arabic name, never the database key. */
const vehicleLabel = (type: string | null | undefined): string =>
  type ? RIDE_VEHICLE_LABELS[type] ?? type : '—';

const GENDER_LABELS: Record<string, string> = {
  male: 'ذكر',
  female: 'أنثى',
};

const ROLE_STATUS_LABELS: Record<string, string> = {
  approved: 'معتمد',
  pending: 'قيد المراجعة',
  rejected: 'مرفوض',
  suspended: 'موقوف',
};

const TYPE_LABELS: Record<string, string> = {
  selfie: 'صورة شخصية',
  national_id: 'بطاقة الرقم القومي',
  passport: 'جواز السفر',
  police_record: 'فيش وتشبيه',
  driving_license: 'رخصة القيادة',
  vehicle_license: 'رخصة المركبة',
  vehicle_photo: 'صورة المركبة',
};

const rawUsersToRows = (rows: Record<string, unknown>[]): UserRow[] =>
  rows.map((row) => ({
    id: String(row.id),
    name: String(row.name ?? '—'),
    phone: String(row.phone ?? '—'),
    role: String(row.role ?? 'rider'),
    status: String(row.status ?? 'active'),
    rating: Number(row.rating ?? 0),
    created_at: String(row.created_at ?? ''),
    trips: 0,
    vehicle: '',
    docs_verified: false,
    female_verified: false,
    attention: false,
    children: 0,
    active_subs: 0,
    roles: [
      {
        role: String(row.role ?? 'rider'),
        status: 'approved',
        active: true,
      },
    ],
  }));

/** Replaces the fallback primary role with the real rows from `user_roles`. */
const attachRoles = async (
  sb: ReturnType<typeof requireClient>,
  rows: UserRow[],
): Promise<UserRow[]> => {
  if (rows.length === 0) return rows;
  try {
    const { data, error } = await sb
      .from('user_roles')
      .select('user_id, role, status, active')
      .in('user_id', rows.map((row) => row.id));
    if (error || !data) return rows;
    const map = new Map<string, RoleAssignment[]>();
    for (const row of data as unknown as { user_id: string; role: string; status: string; active: boolean }[]) {
      map.set(row.user_id, [
        ...(map.get(row.user_id) ?? []),
        { role: row.role, status: row.status, active: Boolean(row.active) },
      ]);
    }
    return rows.map((row) => (map.has(row.id) ? { ...row, roles: map.get(row.id) ?? row.roles } : row));
  } catch {
    // Pre-migration database: keep the role from `users`.
    return rows;
  }
};

const RoleBadges = ({ roles }: { roles: RoleAssignment[] }) => {
  // The active role is the one the app works in, so it leads and it says so in
  // words. Colour alone was not enough: after a role change the cell still read
  // «مندوب توصيل راكب» in the same order, the admin saw the same two words and
  // concluded the write had not happened.
  const ordered = [...roles].sort((a, b) => Number(b.active) - Number(a.active));
  return (
    <div className="flex flex-wrap gap-1">
      {ordered.length === 0 ? <span className="text-2xs text-muted">—</span> : null}
      {ordered.map((assignment) => (
        <Badge
          key={assignment.role}
          tone={assignment.status === 'approved' ? (assignment.active ? 'ok' : 'info') : assignment.status === 'rejected' || assignment.status === 'suspended' ? 'danger' : 'warn'}
        >
          {ROLE_LABELS[assignment.role] ?? assignment.role}
          {assignment.status !== 'approved'
            ? ` · ${ROLE_STATUS_LABELS[assignment.status] ?? assignment.status}`
            : assignment.active
              ? ' · نشط'
              : ''}
        </Badge>
      ))}
    </div>
  );
};

const loadPendingAttention = async (
  sb: ReturnType<typeof requireClient>,
  ids: string[],
): Promise<Set<string>> => {
  const result = new Set<string>();
  if (ids.length === 0) return result;
  try {
    const { data: docs } = await sb
      .from('documents')
      .select('user_id')
      .in('user_id', ids)
      .eq('status', 'pending');
    for (const row of (docs ?? []) as { user_id: string }[]) result.add(row.user_id);
  } catch {
    // ignore
  }
  try {
    const { data: genders } = await sb
      .from('gender_verifications')
      .select('user_id')
      .in('user_id', ids)
      .eq('status', 'pending');
    for (const row of (genders ?? []) as { user_id: string }[]) result.add(row.user_id);
  } catch {
    // ignore
  }
  return result;
};

const loadTab = async (
  tab: Role,
  page: number,
  search: string,
  pageSize: number = 20,
): Promise<{ rows: UserRow[]; total: number }> => {
  const sb = requireClient();
  const from = (page - 1) * pageSize;
  const to = from + pageSize - 1;
  const term = search.trim();

  if (tab === 'parent') {
    const [students, subs] = await Promise.all([
      sb.from('students').select('id, guardian_id'),
      sb.from('school_subscriptions').select('id, guardian_id, status'),
    ]);
    if (students.error) throw new Error(students.error.message);
    if (subs.error) throw new Error(subs.error.message);

    const childCount = new Map<string, number>();
    for (const row of (students.data ?? []) as { guardian_id: string }[]) {
      childCount.set(row.guardian_id, (childCount.get(row.guardian_id) ?? 0) + 1);
    }
    const subsCount = new Map<string, number>();
    for (const row of (subs.data ?? []) as { guardian_id: string; status: string }[]) {
      if (row.status !== 'active') continue;
      subsCount.set(row.guardian_id, (subsCount.get(row.guardian_id) ?? 0) + 1);
    }
    const ids = [...childCount.keys()];
    if (ids.length === 0) return { rows: [], total: 0 };

    const { data, error } = await sb
      .from('users')
      .select('id, name, phone, role, status, rating, created_at')
      .in('id', ids);
    if (error) throw new Error(error.message);

    let rows = rawUsersToRows((data ?? []) as Record<string, unknown>[]).map((row) => ({
      ...row,
      role: 'parent',
      children: childCount.get(row.id) ?? 0,
      active_subs: subsCount.get(row.id) ?? 0,
    }));
    const pendingParent = await loadPendingAttention(sb, rows.map((row) => row.id));
    rows = rows.map((row) => ({ ...row, attention: pendingParent.has(row.id) }));
    rows = await attachRoles(sb, rows);
    if (term) {
      rows = rows.filter((row) => row.name.includes(term) || row.phone.includes(term));
    }
    return { rows: rows.slice(from, to + 1), total: rows.length };
  }

  // A person is one row, whatever roles they hold.
  //
  // This used to filter on `users.role`, the *primary* role, so a captain who
  // also rides appeared only under whichever one was primary — and the tab
  // totals counted memberships. The tab is now a filter over every role the
  // person holds (`user_roles`), unioned with the primary role for the accounts
  // that have no `user_roles` rows yet. One person, one row, one count.
  const roleIds = new Set<string>();
  {
    const [assignments, primaries] = await Promise.all([
      sb.from('user_roles').select('user_id').eq('role', tab),
      sb.from('users').select('id').eq('role', tab),
    ]);
    for (const row of (assignments.data ?? []) as { user_id: string }[]) roleIds.add(row.user_id);
    for (const row of (primaries.data ?? []) as { id: string }[]) roleIds.add(row.id);
  }
  if (roleIds.size === 0) return { rows: [], total: 0 };

  let query = sb
    .from('users')
    .select('id, name, phone, role, status, rating, created_at', { count: 'exact' })
    .in('id', [...roleIds])
    .order('created_at', { ascending: false })
    .range(from, to);
  if (term) query = query.or(`name.ilike.%${term}%,phone.ilike.%${term}%`);

  const { data, error, count } = await query;
  if (error) throw new Error(error.message);
  let rows = rawUsersToRows((data ?? []) as Record<string, unknown>[]);

  if (tab === 'rider' && rows.length > 0) {
    const { data: requests } = await sb
      .from('requests')
      .select('rider_id')
      .in('rider_id', rows.map((row) => row.id));
    const counts = new Map<string, number>();
    for (const row of (requests ?? []) as { rider_id: string }[]) {
      counts.set(row.rider_id, (counts.get(row.rider_id) ?? 0) + 1);
    }
    rows = rows.map((row) => ({ ...row, trips: counts.get(row.id) ?? 0 }));
  }

  if (tab === 'captain' && rows.length > 0) {
    const ids = rows.map((row) => row.id);
    const [profiles, vehicles, overrides] = await Promise.all([
      sb.from('captain_profiles').select('user_id, docs_verified, is_female_verified').in('user_id', ids),
      sb.from('vehicles').select('captain_id, type, brand, model, plate').in('captain_id', ids),
      // Only the windows that are open right now: an expired discount must
      // disappear from the row, not linger greyed out.
      sb
        .from('captain_commission_overrides')
        .select('captain_id, percentage, starts_at, ends_at')
        .in('captain_id', ids)
        .lte('starts_at', new Date().toISOString())
        .or(`ends_at.is.null,ends_at.gt.${new Date().toISOString()}`),
    ]);
    const overrideMap = new Map(
      ((overrides.data ?? []) as {
        captain_id: string;
        percentage: number;
        starts_at: string;
        ends_at: string | null;
      }[]).map((row) => [row.captain_id, row]),
    );
    const profileMap = new Map(
      ((profiles.data ?? []) as {
        user_id: string;
        docs_verified: boolean;
        is_female_verified: boolean;
      }[]).map((profile) => [profile.user_id, profile]),
    );
    const vehicleMap = new Map<string, string>();
    for (const vehicle of (vehicles.data ?? []) as {
      captain_id: string;
      type: string;
      brand: string | null;
      model: string | null;
      plate: string | null;
    }[]) {
      vehicleMap.set(vehicle.captain_id, `${vehicleLabel(vehicle.type)} ${vehicle.plate ?? ''}`.trim());
    }
    rows = rows.map((row) => ({
      ...row,
      docs_verified: Boolean(profileMap.get(row.id)?.docs_verified),
      female_verified: Boolean(profileMap.get(row.id)?.is_female_verified),
      override: overrideMap.get(row.id) ?? null,
      vehicle: vehicleMap.get(row.id) ?? '—',
    }));
  }

  const pending = await loadPendingAttention(sb, rows.map((row) => row.id));
  rows = rows.map((row) => ({ ...row, attention: pending.has(row.id) }));
  rows = await attachRoles(sb, rows);
  return { rows, total: count ?? rows.length };
};

const loadUserDetail = async (id: string): Promise<UserDetail> => {
  const sb = requireClient();
  const [userRes, captainRes, vehiclesRes, docsRes, genderRes, riderTripsRes, captainTripIdsRes, ratingsToRes, ratingsFromRes, complaintsRes, violationsRes, notesRes, rolesRes, roleRequestsRes, requiredDocsRes] =
    await Promise.all([
      sb.from('users').select('id, name, phone, role, status, rating, created_at, gender, gender_verified, cash_allowed').eq('id', id).maybeSingle(),
      sb.from('captain_profiles').select('user_id, trips_count, complaints_count, experience_years, active, docs_verified, is_female_verified, blocked_until, level_id').eq('user_id', id).maybeSingle(),
      sb.from('vehicles').select('id, captain_id, type, brand, model, plate, color, year, verified, reject_reason, is_active, photo_front_url, photo_back_url, photo_plate_url').eq('captain_id', id),
      sb.from('documents').select('id, user_id, role, type, side, file_url, status, reject_reason, expires_at, created_at, number').eq('user_id', id).order('created_at', { ascending: false }),
      sb.from('gender_verifications').select('id, user_id, role, declared_gender, id_front_path, id_back_path, selfie_path, status, reject_reason, created_at, reviewed_at').eq('user_id', id).order('created_at', { ascending: false }),
      sb.from('requests').select('id, rider_id, status, suggested_price, rider_price, pickup_address, drop_address, created_at').eq('rider_id', id).order('created_at', { ascending: false }).limit(50),
      sb.from('trips').select('request_id').eq('captain_id', id).order('created_at', { ascending: false }).limit(50),
      sb.from('ratings').select('id, trip_id, from_user, to_user, stars, comment, created_at').eq('to_user', id).order('created_at', { ascending: false }).limit(50),
      sb.from('ratings').select('id, trip_id, from_user, to_user, stars, comment, created_at').eq('from_user', id).order('created_at', { ascending: false }).limit(50),
      sb.from('complaints').select('id, trip_id, from_user, subject, body, status, admin_reply, created_at').eq('from_user', id).order('created_at', { ascending: false }).limit(50),
      sb.from('violations').select('id, captain_id, type, note, penalty_amount, block_days, created_at').eq('captain_id', id).order('created_at', { ascending: false }).limit(50),
      sb.from('admin_notes').select('id, user_id, note, tag, order_kind, order_id, created_by, created_at').eq('user_id', id).order('created_at', { ascending: false }).limit(50),
      sb.from('user_roles').select('role, status, active, blocked_until, block_reason').eq('user_id', id),
      sb.from('role_activation_requests').select('id, role, status, reject_reason, created_at').eq('user_id', id).order('created_at', { ascending: false }).limit(20),
      sb.from('role_required_documents').select('role, doc_kind, side, required, sort_order').order('sort_order', { ascending: true }),
    ]);

  // A read that fails here must be loud. `data ?? []` turned a missing column
  // into «لا رحلات» on every captain's panel and nobody saw the error; the
  // modal already renders ErrorState with a retry once the loader throws.
  for (const res of [
    userRes, captainRes, vehiclesRes, docsRes, genderRes, riderTripsRes,
    captainTripIdsRes, ratingsToRes, ratingsFromRes, complaintsRes,
    violationsRes, notesRes, rolesRes, roleRequestsRes, requiredDocsRes,
  ]) {
    if (res.error) throw new Error(res.error.message);
  }

  // `requests` has no captain column: the captain sits on `trips`. Read the
  // captain's trip request ids first, then the requests themselves, so a
  // captain's own orders are not silently an empty list.
  const captainRequestIds = [
    ...new Set(
      ((captainTripIdsRes.data ?? []) as { request_id: string | null }[])
        .map((row) => row.request_id)
        .filter((value): value is string => Boolean(value)),
    ),
  ];
  const captainTripsRes = captainRequestIds.length
    ? await sb
        .from('requests')
        .select('id, rider_id, status, suggested_price, rider_price, pickup_address, drop_address, created_at')
        .in('id', captainRequestIds)
    : { data: [] as Trip[] };

  const userRow = (userRes.data ?? {}) as Record<string, unknown>;
  const user: UserDetail['user'] = {
    id: String(userRow.id ?? id),
    name: String(userRow.name ?? '—'),
    phone: String(userRow.phone ?? '—'),
    role: String(userRow.role ?? 'rider'),
    status: String(userRow.status ?? 'active'),
    rating: Number(userRow.rating ?? 0),
    created_at: String(userRow.created_at ?? ''),
    trips: 0,
    vehicle: '',
    docs_verified: false,
    female_verified: false,
    attention: false,
    children: 0,
    active_subs: 0,
    roles: [],
    gender: (userRow.gender as string | null) ?? null,
    gender_verified: (userRow.gender_verified as boolean | null) ?? null,
  };

  const captain = (captainRes.data ?? null) as CaptainProfile | null;

  const vehicles = ((vehiclesRes.data ?? []) as Vehicle[]);

  const documents = ((docsRes.data ?? []) as Doc[]);

  const allRequired = (requiredDocsRes.data ?? []) as RequiredDoc[];
  const userRoles = ((rolesRes.data ?? []) as RoleAssignment[]);
  // Fall back to the primary role when the user has no `user_roles` rows yet,
  // otherwise a rider with no documents would show no required documents at all.
  const roles = userRoles.length > 0 ? userRoles : [{ role: user.role, status: 'approved', active: true }];
  const roleSet = new Set(roles.map((r) => r.role));
  const requiredDocuments = allRequired.filter((r) => roleSet.has(r.role));

  const genderVerifications = ((genderRes.data ?? []) as Verification[]);

  const tripMap = new Map<string, Trip>();
  for (const trip of [...((riderTripsRes.data ?? []) as Trip[]), ...((captainTripsRes.data ?? []) as Trip[])]) {
    tripMap.set(trip.id, trip);
  }
  const trips = [...tripMap.values()].sort((a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime());

  const ratingsReceived = ((ratingsToRes.data ?? []) as Rating[]);
  const ratingsGiven = ((ratingsFromRes.data ?? []) as Rating[]);

  const complaints = ((complaintsRes.data ?? []) as Complaint[]);

  const violations = ((violationsRes.data ?? []) as Violation[]);

  const notes = ((notesRes.data ?? []) as AdminNote[]);

  // Which admin wrote each note. One extra read, and only when there are notes.
  const noteAuthorIds = [...new Set(notes.map((note) => note.created_by).filter((id): id is string => Boolean(id)))];
  if (noteAuthorIds.length > 0) {
    const { data: authorRows } = await sb.from('users').select('id, name, phone').in('id', noteAuthorIds);
    const authorNames = new Map(
      ((authorRows ?? []) as { id: string; name: string | null; phone: string | null }[]).map((row) => [
        row.id,
        row.name ?? row.phone ?? '—',
      ]),
    );
    for (const note of notes) {
      note.author = note.created_by ? authorNames.get(note.created_by) ?? null : null;
    }
  }

  const roleRequests = ((roleRequestsRes.data ?? []) as RoleRequest[]);

  return {
    user,
    captain,
    vehicles,
    documents,
    requiredDocuments,
    genderVerifications,
    trips,
    ratingsReceived,
    ratingsGiven,
    complaints,
    violations,
    notes,
    roles,
    roleRequests,
  };
};

const TABS: { id: TabId; label: string }[] = [
  { id: 'rider', label: 'الركاب' },
  { id: 'captain', label: 'الكباتن' },
  { id: 'parent', label: 'أولياء الأمور' },
  { id: 'admin', label: 'الإدارة' },
];

type PersonLite = { id: string; name: string | null; phone: string | null };
type DocsList = { rows: Doc[]; people: Record<string, PersonLite> };
type GenderPerson = PersonLite & { gender: string | null; gender_verified: boolean | null };
type GenderList = { rows: Verification[]; people: Record<string, GenderPerson> };

const loadDocsList = async (): Promise<DocsList> => {
  const sb = requireClient();
  const { data, error } = await sb
    .from('documents')
    .select('id, user_id, role, type, side, file_url, status, reject_reason, expires_at, created_at, number')
    .order('created_at', { ascending: false })
    .limit(250);
  if (error) throw new Error(`تعذّر تحميل الوثائق: ${error.message}`);
  const rows = (data ?? []) as Doc[];
  const ids = [...new Set(rows.map((row) => row.user_id))];
  let people: Record<string, PersonLite> = {};
  if (ids.length > 0) {
    const { data: usersData } = await sb.from('users').select('id, name, phone').in('id', ids);
    people = Object.fromEntries(((usersData ?? []) as PersonLite[]).map((user) => [user.id, user]));
  }
  return { rows, people };
};

const loadGenderList = async (): Promise<GenderList> => {
  const sb = requireClient();
  const { data, error } = await sb
    .from('gender_verifications')
    .select('id, user_id, role, declared_gender, id_front_path, id_back_path, selfie_path, status, reject_reason, created_at, reviewed_at')
    .order('created_at', { ascending: false })
    .limit(250);
  if (error) throw new Error(`تعذّر تحميل طلبات توثيق الجنس: ${error.message}`);
  const rows = (data ?? []) as Verification[];
  const ids = [...new Set(rows.map((row) => row.user_id))];
  let people: Record<string, GenderPerson> = {};
  if (ids.length > 0) {
    const { data: usersData } = await sb
      .from('users')
      .select('id, name, phone, gender, gender_verified')
      .in('id', ids);
    people = Object.fromEntries(((usersData ?? []) as GenderPerson[]).map((user) => [user.id, user]));
  }
  return { rows, people };
};

const DOC_STATUS_LABEL: Record<string, string> = {
  approved: 'معتمدة',
  rejected: 'مرفوضة',
  pending: 'قيد المراجعة',
  missing: 'غير مرفوعة',
};

type AddUserForm = { name: string; phone: string; email: string; password: string; role: string };
const EMPTY_ADD_FORM: AddUserForm = { name: '', phone: '', email: '', password: '', role: 'rider' };

type PendingDocItem = { user_id: string; person: PersonLite | null; docs: Doc[] };
type PendingGenderItem = { verification: Verification; person: GenderPerson | null };
type PendingVehicleItem = { vehicle: Vehicle; captain: PersonLite | null };
type PendingRoleItem = { request: RoleRequest & { user_id: string }; user: PersonLite | null };
type PendingItems = {
  docs: PendingDocItem[];
  genders: PendingGenderItem[];
  vehicles: PendingVehicleItem[];
  roles: PendingRoleItem[];
};

const loadPendingItems = async (): Promise<PendingItems> => {
  const sb = requireClient();
  const result: PendingItems = { docs: [], genders: [], vehicles: [], roles: [] };
  try {
    const { data } = await sb
      .from('documents')
      .select('id, user_id, role, type, side, file_url, status, reject_reason, expires_at, created_at, number')
      .eq('status', 'pending')
      .order('created_at', { ascending: false })
      .limit(5);
    const rows = (data ?? []) as Doc[];
    const ids = [...new Set(rows.map((row) => row.user_id))];
    let people: Record<string, PersonLite> = {};
    if (ids.length > 0) {
      const { data: usersData } = await sb.from('users').select('id, name, phone').in('id', ids);
      people = Object.fromEntries(((usersData ?? []) as PersonLite[]).map((user) => [user.id, user]));
    }
    const grouped = new Map<string, Doc[]>();
    for (const row of rows) {
      const list = grouped.get(row.user_id) ?? [];
      list.push(row);
      grouped.set(row.user_id, list);
    }
    result.docs = [...grouped.entries()].map(([userId, docs]) => ({
      user_id: userId,
      person: people[userId] ?? null,
      docs,
    }));
  } catch {
    // ignore
  }
  try {
    const { data } = await sb
      .from('gender_verifications')
      .select('id, user_id, role, declared_gender, id_front_path, id_back_path, selfie_path, status, reject_reason, created_at, reviewed_at')
      .eq('status', 'pending')
      .order('created_at', { ascending: false })
      .limit(5);
    const rows = (data ?? []) as Verification[];
    const ids = [...new Set(rows.map((row) => row.user_id))];
    let people: Record<string, GenderPerson> = {};
    if (ids.length > 0) {
      const { data: usersData } = await sb.from('users').select('id, name, phone, gender, gender_verified').in('id', ids);
      people = Object.fromEntries(((usersData ?? []) as GenderPerson[]).map((user) => [user.id, user]));
    }
    result.genders = rows.map((row) => ({ verification: row, person: people[row.user_id] ?? null }));
  } catch {
    // ignore
  }
  try {
    const { data } = await sb
      .from('vehicles')
      .select('id, captain_id, type, brand, model, plate, color, year, verified, reject_reason, is_active, photo_front_url, photo_back_url, photo_plate_url, created_at')
      .eq('verified', false)
      .is('reject_reason', null)
      .order('created_at', { ascending: false })
      .limit(5);
    // created_at may not be selected; fallback ordering is fine.
    const rows = (data ?? []) as Vehicle[];
    const ids = [...new Set(rows.map((row) => row.captain_id))];
    let captains: Record<string, PersonLite> = {};
    if (ids.length > 0) {
      const { data: usersData } = await sb.from('users').select('id, name, phone').in('id', ids);
      captains = Object.fromEntries(((usersData ?? []) as PersonLite[]).map((user) => [user.id, user]));
    }
    result.vehicles = rows.map((row) => ({ vehicle: row, captain: captains[row.captain_id] ?? null }));
  } catch {
    // ignore
  }
  try {
    const { data } = await sb
      .from('role_activation_requests')
      .select('id, user_id, role, status, reject_reason, created_at')
      .eq('status', 'pending')
      .order('created_at', { ascending: false })
      .limit(5);
    const rows = ((data ?? []) as (RoleRequest & { user_id: string })[]);
    const ids = [...new Set(rows.map((row) => row.user_id))];
    let people: Record<string, PersonLite> = {};
    if (ids.length > 0) {
      const { data: usersData } = await sb.from('users').select('id, name, phone').in('id', ids);
      people = Object.fromEntries(((usersData ?? []) as PersonLite[]).map((user) => [user.id, user]));
    }
    result.roles = rows.map((row) => ({ request: row, user: people[row.user_id] ?? null }));
  } catch {
    // ignore
  }
  return result;
};

export default function UsersView({ initialTab }: { initialTab?: TabId } = {}) {
  const toast = useToast();
  const serviceNames = useServiceNames();
  const [tab, setTab] = useState<TabId>(initialTab ?? 'rider');
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const debounced = useDebounced(search, 300);
  const [detailId, setDetailId] = useState<string | null>(null);

  // `/users?user=<id>` opens that account straight away, so an order detail can
  // link to the person instead of being a separate record.
  useEffect(() => {
    if (typeof window === 'undefined') return;
    const target = new URLSearchParams(window.location.search).get('user');
    if (target) setDetailId(target);
  }, []);
  const [roleDraft, setRoleDraft] = useState<{ user: UserRow; role: string } | null>(null);
  // عمولة خاصة: نسبة، بداية، ونهاية — أو للعمر.
  const [commissionDraft, setCommissionDraft] = useState<{
    user: UserRow;
    percentage: string;
    start: string;
    end: string;
    lifetime: boolean;
  } | null>(null);
  const [commissionBusy, setCommissionBusy] = useState(false);
  const [noteDraft, setNoteDraft] = useState('');
  const [addOpen, setAddOpen] = useState(false);
  const [addBusy, setAddBusy] = useState(false);
  const [addForm, setAddForm] = useState<AddUserForm>(EMPTY_ADD_FORM);

  const isSpecial = tab === 'docs' || tab === 'gender';
  const [pageSize, setPageSize] = useState<number>(20);
  const { data, loading, error, reload, setData } = useAsync(
    () => (isSpecial ? Promise.resolve({ rows: [], total: 0 }) : loadTab(tab as Role, page, debounced, pageSize)),
    [tab, page, debounced, isSpecial, pageSize],
  );

  const {
    data: docsData,
    loading: docsLoading,
    error: docsError,
    reload: reloadDocs,
  } = useAsync<DocsList | null>(() => (tab === 'docs' ? loadDocsList() : Promise.resolve(null)), [tab]);

  const {
    data: genderData,
    loading: genderLoading,
    error: genderError,
    reload: reloadGender,
  } = useAsync<GenderList | null>(() => (tab === 'gender' ? loadGenderList() : Promise.resolve(null)), [tab]);

  const [docFilter, setDocFilter] = useState<'pending' | 'approved' | 'rejected' | 'all'>('pending');
  const [genderFilter, setGenderFilter] = useState<'pending' | 'approved' | 'rejected' | 'all'>('pending');

  const { data: detail, loading: detailLoading, error: detailError, reload: reloadDetail, setData: setDetail } = useAsync<UserDetail | null>(
    () => (detailId ? loadUserDetail(detailId) : Promise.resolve(null)),
    [detailId],
  );

  const rows = data?.rows ?? [];
  const total = data?.total ?? 0;
  const pages = Math.max(1, Math.ceil(total / pageSize));

  const { data: pendingCounts } = useAsync(
    async () => {
      const sb = requireClient();
      try {
        const [docs, genders, vehicles, roles] = await Promise.all([
          sb.from('documents').select('id', { count: 'exact', head: true }).eq('status', 'pending'),
          sb.from('gender_verifications').select('id', { count: 'exact', head: true }).eq('status', 'pending'),
          sb.from('vehicles').select('id', { count: 'exact', head: true }).eq('verified', false).is('reject_reason', null),
          sb.from('role_activation_requests').select('id', { count: 'exact', head: true }).eq('status', 'pending'),
        ]);
        return {
          docs: docs.count ?? 0,
          genders: genders.count ?? 0,
          vehicles: vehicles.count ?? 0,
          roles: roles.count ?? 0,
        };
      } catch {
        return { docs: 0, genders: 0, vehicles: 0, roles: 0 };
      }
    },
    [],
  );

  const {
    data: pendingItems,
    loading: pendingItemsLoading,
    reload: reloadPendingItems,
  } = useAsync<PendingItems | null>(() => loadPendingItems(), []);

  const setStatus = async (user: UserRow, blocked: boolean) => {
    const sb = requireClient();
    const { error: updateError } = await sb
      .from('users')
      .update({ status: blocked ? 'blocked' : 'active', updated_at: new Date().toISOString() })
      .eq('id', user.id);
    if (updateError) {
      toast.error(`تعذّر التحديث: ${updateError.message}`);
      return;
    }
    toast.success(blocked ? `تم حظر «${user.name}»` : `تم رفع الحظر عن «${user.name}»`);
    setData({ rows: rows.map((row) => (row.id === user.id ? { ...row, status: blocked ? 'blocked' : 'active' } : row)), total });
  };

  /** Item 85: cash is this person's permission, not a global setting. */
  const setCashAllowed = async (user: UserRow, allowed: boolean) => {
    const sb = requireClient();
    const { error: updateError } = await sb
      .from('users')
      .update({ cash_allowed: allowed, updated_at: new Date().toISOString() })
      .eq('id', user.id);
    if (updateError) {
      toast.error(`تعذّر التحديث: ${updateError.message}`);
      return;
    }
    // The control renders what was just written, not the copy it loaded
    // before the click. Without this the label kept saying the old state after
    // the switch was off, the second click sent the same value again, and the
    // admin concluded the panel was broken — correctly, from what he saw.
    setDetail((current) =>
      current && current.user.id === user.id
        ? { ...current, user: { ...current.user, cash_allowed: allowed } }
        : current,
    );
    setData((current) =>
      current
        ? {
            ...current,
            rows: current.rows.map((row) =>
              row.id === user.id ? { ...row, cash_allowed: allowed } : row,
            ),
          }
        : current,
    );
    toast.success(allowed ? `بقى «${user.name}» يقدر يدفع كاش` : `بقى «${user.name}» ما ينفعش يدفع كاش`);
    reload();
    if (detailId === user.id) reloadDetail();
  };

  const verify = async (user: UserRow) => {
    const sb = requireClient();
    const { error: rpcError } = await sb.rpc('refresh_docs_verified', { p_captain: user.id });
    if (rpcError) {
      const { error: directError } = await sb
        .from('captain_profiles')
        .update({ docs_verified: true })
        .eq('user_id', user.id);
      if (directError) {
        toast.error(`تعذّر التحقق: ${directError.message}`);
        return;
      }
      toast.success('تم تعليم الوثائق كمتحققة');
    } else {
      toast.success('أُعيد احتساب التحقق من الوثائق المعتمدة');
    }
    reload();
    if (detailId === user.id) reloadDetail();
  };

  const saveCommission = async () => {
    if (!commissionDraft) return;
    const sb = requireClient();
    const pct = Number(commissionDraft.percentage);
    if (!Number.isFinite(pct) || pct < 0 || pct > 100) {
      toast.error('النسبة لازم تكون رقم من ٠ لـ ١٠٠.');
      return;
    }
    const start = commissionDraft.start || new Date().toISOString().slice(0, 10);
    const startIso = new Date(`${start}T00:00:00`).toISOString();
    const endIso =
      commissionDraft.lifetime || !commissionDraft.end
        ? null
        : new Date(`${commissionDraft.end}T23:59:59`).toISOString();
    if (endIso && endIso <= startIso) {
      toast.error('تاريخ النهاية لازم يكون بعد البداية.');
      return;
    }
    setCommissionBusy(true);
    const { error } = await sb.from('captain_commission_overrides').upsert(
      {
        captain_id: commissionDraft.user.id,
        percentage: pct,
        starts_at: startIso,
        ends_at: endIso,
        updated_at: new Date().toISOString(),
      },
      { onConflict: 'captain_id' },
    );
    setCommissionBusy(false);
    if (error) {
      // Say which field and why, never a bare failure.
      toast.error(
        `ماحفظتش عمولة «${commissionDraft.user.name}» — ${error.message} — النسبة القديمة لسه زي ما هي`,
      );
      return;
    }
    toast.success(
      `عمولة «${commissionDraft.user.name}» بقت ${pct}٪ من ${dateOnly(startIso)} ${
        endIso ? `لـ ${dateOnly(endIso)}` : 'للعمر'
      }`,
    );
    setCommissionDraft(null);
    reload();
  };

  const clearCommission = async () => {
    if (!commissionDraft) return;
    const sb = requireClient();
    setCommissionBusy(true);
    const { error } = await sb
      .from('captain_commission_overrides')
      .delete()
      .eq('captain_id', commissionDraft.user.id);
    setCommissionBusy(false);
    if (error) {
      toast.error(`ماتشالتش — ${error.message}`);
      return;
    }
    toast.success(`اتشالت العمولة الخاصة عن «${commissionDraft.user.name}» ورجع لنسبة الشركة`);
    setCommissionDraft(null);
    reload();
  };

  const changeRole = async () => {
    if (!roleDraft) return;
    const sb = requireClient();
    // `.select()` is not decoration: without it PostgREST answers 204 and no
    // error whether it changed one row or none. A row the policy excludes is
    // silently skipped, the panel said «أصبح مندوب توصيل», and nothing was
    // written — the admin believed a write that never happened.
    const { data: updated, error: updateError } = await sb
      .from('users')
      .update({ role: roleDraft.role })
      .eq('id', roleDraft.user.id)
      .select('id, role');
    if (updateError) {
      toast.error(`تعذّر تغيير الدور: ${updateError.message}`);
      return;
    }
    if (!updated || updated.length === 0) {
      toast.error(
        `لم يتغيّر الدور: قاعدة البيانات لم تحدّث أي صف. الحساب إما غير موجود أو أن صلاحية لوحة الإدارة لا تسمح بتعديل هذا المستخدم.`,
      );
      reload();
      return;
    }
    // Keep the multi-role rows in step with the primary role the admin picked.
    try {
      await sb.from('user_roles').update({ active: false }).eq('user_id', roleDraft.user.id);
      await sb.from('user_roles').upsert(
        { user_id: roleDraft.user.id, role: roleDraft.role, active: true, status: 'approved' },
        { onConflict: 'user_id,role' },
      );
    } catch {
      // Role already changed on `users`; the role list is refreshed below.
    }
    // The row and the card render the value just written, not the copy loaded
    // before the click. Without this the cell kept the old active role until the
    // reload landed, so the admin saw the change he had just made disappear.
    const written = roleDraft.role;
    const withWrittenRole = (current: RoleAssignment[]): RoleAssignment[] => {
      const next = current.map((assignment) => ({ ...assignment, active: assignment.role === written }));
      if (!next.some((assignment) => assignment.role === written)) {
        next.push({ role: written, status: 'approved', active: true });
      }
      return next;
    };
    const userId = roleDraft.user.id;
    setData((current) =>
      current
        ? {
            ...current,
            rows: current.rows.map((row) =>
              row.id === userId ? { ...row, role: written, roles: withWrittenRole(row.roles) } : row,
            ),
          }
        : current,
    );
    setDetail((current) =>
      current && current.user.id === userId
        ? {
            ...current,
            user: { ...current.user, role: written, roles: withWrittenRole(current.user.roles) },
            roles: withWrittenRole(current.roles),
          }
        : current,
    );
    toast.success(`الدور النشط لـ«${roleDraft.user.name}» أصبح ${ROLE_LABELS[written] ?? written}`);
    setRoleDraft(null);
    reload();
    if (detailId === userId) reloadDetail();

  };

  const banRole = async (userId: string, role: string) => {
    const answer = window.prompt('حظر الدور (أيام). اكتب 0 للحظر الدائم:', '7');
    if (answer === null) return;
    const days = Number(answer);
    if (!Number.isFinite(days) || days < 0) {
      toast.error('أدخل عدد أيام صحيح (0 أو أكثر).');
      return;
    }
    const reason = window.prompt('سبب الحظر (اختياري):', 'مخالفة الشروط');
    if (reason === null) return;
    const sb = requireClient();
    const now = new Date().toISOString();
    const blockedUntil = days > 0 ? new Date(Date.now() + days * 86400000).toISOString() : null;
    const { error: roleError } = await sb
      .from('user_roles')
      .update({ status: 'suspended', active: false, blocked_until: blockedUntil, block_reason: reason || null, updated_at: now })
      .eq('user_id', userId)
      .eq('role', role);
    if (roleError) {
      toast.error(`تعذّر حظر الدور: ${roleError.message}`);
      return;
    }
    // If the banned role was the active one, switch to another approved role.
    try {
      const { data: userRow } = await sb.from('users').select('role').eq('id', userId).maybeSingle();
      if ((userRow as { role?: string } | null)?.role === role) {
        const { data: others } = await sb
          .from('user_roles')
          .select('role')
          .eq('user_id', userId)
          .eq('status', 'approved')
          .neq('role', role);
        const nextRole = (others as { role: string }[] | null)?.[0]?.role;
        if (nextRole) {
          await sb.from('user_roles').update({ active: true, updated_at: now }).eq('user_id', userId).eq('role', nextRole);
          await sb.from('users').update({ role: nextRole, updated_at: now }).eq('id', userId);
        }
      }
    } catch {
      // Best-effort; role list is refreshed below.
    }
    toast.success(`تم حظر دور ${ROLE_LABELS[role] ?? role}`);
    reloadDetail();
    reload();
  };

  const unbanRole = async (userId: string, role: string) => {
    const sb = requireClient();
    const now = new Date().toISOString();
    const { error: roleError } = await sb
      .from('user_roles')
      .update({ status: 'approved', active: false, blocked_until: null, block_reason: null, updated_at: now })
      .eq('user_id', userId)
      .eq('role', role);
    if (roleError) {
      toast.error(`تعذّر رفع الحظر: ${roleError.message}`);
      return;
    }
    toast.success(`تم رفع الحظر عن دور ${ROLE_LABELS[role] ?? role}`);
    reloadDetail();
    reload();
  };

  const reviewRole = async (userId: string, role: string, status: 'approved' | 'rejected') => {
    const sb = requireClient();
    const now = new Date().toISOString();
    const { error: roleError } = await sb
      .from('user_roles')
      .update({ status, active: status === 'approved', updated_at: now })
      .eq('user_id', userId)
      .eq('role', role);
    if (roleError) {
      toast.error(`تعذّر تحديث الدور: ${roleError.message}`);
      return;
    }
    try {
      await sb
        .from('role_activation_requests')
        .update({ status, reviewed_at: now, updated_at: now })
        .eq('user_id', userId)
        .eq('role', role)
        .eq('status', 'pending');
    } catch {
      // Older databases may not have the requests table yet.
    }
    toast.success(status === 'approved' ? `تم اعتماد دور ${ROLE_LABELS[role] ?? role}` : `تم رفض دور ${ROLE_LABELS[role] ?? role}`);
    reloadDetail();
    reloadPendingItems();
    reload();
  };

  const createUser = async () => {
    const name = addForm.name.trim();
    const phone = addForm.phone.trim();
    const email = addForm.email.trim();
    if (name.length < 2) {
      toast.error('اكتب اسم المستخدم.');
      return;
    }
    if (!phone && !email) {
      toast.error('اكتب رقم الهاتف أو البريد الإلكتروني.');
      return;
    }
    if (!phone && addForm.password.trim().length < 8) {
      toast.error('كلمة المرور 8 أحرف على الأقل لحساب البريد.');
      return;
    }
    const sb = requireClient();
    setAddBusy(true);
    try {
      const { data, error: invokeError } = await sb.functions.invoke('admin-create-user', {
        body: { name, phone, email, password: addForm.password, role: addForm.role },
      });
      if (invokeError) throw new Error(invokeError.message || 'تعذّر استدعاء خدمة إنشاء المستخدم');
      const body = (data ?? {}) as { ok?: boolean; error?: string; message?: string };
      if (!body.ok) throw new Error(body.message ?? body.error ?? 'تعذّر إنشاء المستخدم');
      toast.success(`تم إنشاء حساب «${name}»`);
      setAddOpen(false);
      setAddForm(EMPTY_ADD_FORM);
      setPage(1);
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر إنشاء المستخدم');
    } finally {
      setAddBusy(false);
    }
  };

  const addNote = async () => {
    if (!detailId || !noteDraft.trim()) return;
    const sb = requireClient();
    const { error: insertError } = await sb.from('admin_notes').insert({
      user_id: detailId,
      note: noteDraft.trim(),
      // created_by defaults to auth.uid() in the database, so every note says
      // which admin wrote it.
    });
    if (insertError) {
      toast.error(`تعذّر حفظ الملاحظة: ${insertError.message}`);
      return;
    }
    toast.success('تم حفظ الملاحظة');
    setNoteDraft('');
    reloadDetail();
  };

  const reviewGender = async (verification: Verification, status: 'approved' | 'rejected') => {
    const sb = requireClient();
    let reason: string | null = null;
    let verifiedGender: string | null = null;
    if (status === 'approved') {
      const answer = window.prompt(
        'النوع الموثّق (female / male):',
        verification.declared_gender,
      );
      if (answer === null) return;
      if (answer !== 'female' && answer !== 'male') {
        toast.error('اكتب female أو male فقط.');
        return;
      }
      verifiedGender = answer;
    } else {
      reason = window.prompt('سبب الرفض:', 'الصورة غير واضحة');
      if (reason === null) return;
    }
    const { error: rpcError } = await sb.rpc('review_gender_verification', {
      p_verification: verification.id,
      p_status: status,
      p_reason: reason,
      p_verified_gender: verifiedGender,
    });
    if (rpcError) {
      toast.error(`تعذّر التحديث: ${rpcError.message}`);
      return;
    }
    toast.success(status === 'approved' ? 'تم توثيق الطلب.' : 'تم رفض الطلب.');
    reloadDetail();
    if (tab === 'gender') reloadGender();
    reloadPendingItems();
    reload();
  };

  const reviewDocument = async (doc: Doc, status: 'approved' | 'rejected') => {
    const sb = requireClient();
    let reason: string | null = null;
    if (status === 'rejected') {
      reason = window.prompt('سبب الرفض:', 'الصورة غير واضحة');
      if (reason === null) return;
    }
    const { error: rpcError } = await sb.rpc('review_document', {
      p_document: doc.id,
      p_status: status,
      p_reason: reason,
    });
    if (rpcError) {
      toast.error(`تعذّر التحديث: ${rpcError.message}`);
      return;
    }
    toast.success(status === 'approved' ? 'تم اعتماد الوثيقة' : 'تم رفض الوثيقة');
    reloadDetail();
    if (tab === 'docs') reloadDocs();
    reloadPendingItems();
    reload();
  };

  const reviewVehicle = async (vehicle: Vehicle, approved: boolean) => {
    const sb = requireClient();
    let reason: string | null = null;
    if (!approved) {
      reason = window.prompt('سبب رفض المركبة (يظهر للكابتن):', 'صورة أو بيانات المركبة غير واضحة');
      if (reason === null) return;
    }
    const { error: updateError } = await sb
      .from('vehicles')
      .update({
        verified: approved,
        reject_reason: approved ? null : reason,
        is_active: approved ? vehicle.is_active : false,
        updated_at: new Date().toISOString(),
      })
      .eq('id', vehicle.id);
    if (updateError) {
      toast.error(`تعذّر تحديث المركبة: ${updateError.message}`);
      return;
    }
    toast.success(approved ? 'تم اعتماد المركبة' : 'تم رفض المركبة وإبلاغ الكابتن');
    reloadDetail();
    reloadPendingItems();
  };

  const previewFile = async (path: string | null) => {
    const sb = requireClient();
    if (!path) return;
    if (path.startsWith('demo/')) {
      toast.error('ملف تجريبي بدون محتوى فعلي.');
      return;
    }
    const { data: signed, error: signError } = await sb.storage.from('documents').createSignedUrl(path, 300);
    if (signError || !signed?.signedUrl) {
      toast.error('تعذّر إنشاء رابط معاينة موقّع.');
      return;
    }
    window.open(signed.signedUrl, '_blank', 'noopener');
  };

  const exportCsv = () => {
    if (rows.length === 0) {
      toast.error('لا صفوف لتصديرها.');
      return;
    }
    downloadCsv(`users-${tab}-page-${page}`, rows as unknown as Record<string, unknown>[]);
  };

  const columns = useMemo(() => {
    if (tab === 'captain') return ['الاسم', 'الهاتف', 'الأدوار', 'المركبة', 'التقييم', 'أنثى موثقة', 'الوثائق', 'الحالة'];
    if (tab === 'parent') return ['الاسم', 'الهاتف', 'الأدوار', 'عدد الأبناء', 'اشتراكات نشطة', 'الحالة'];
    if (tab === 'admin') return ['الاسم', 'الهاتف', 'الأدوار', 'تاريخ الانضمام', 'الحالة'];
    return ['الاسم', 'الهاتف', 'الأدوار', 'عدد الطلبات', 'التقييم', 'الحالة'];
  }, [tab]);

  return (
    <>
      <PageHeader
        title="المستخدمون"
        subtitle="كل الحسابات في مكان واحد: الركاب، الكباتن، أولياء الأمور، الإدارة، توثيق المستندات وتوثيق الجنس. اختر التبويب للمتابعة دون مغادرة الصفحة."
        actions={
          <>
            {!isSpecial ? (
              <button type="button" className={btnCls} onClick={() => setAddOpen(true)}>
                + إضافة مستخدم
              </button>
            ) : null}
            {!isSpecial ? (
              <button type="button" className={ghostCls} onClick={exportCsv}>
                تصدير CSV
              </button>
            ) : null}
            <button
              type="button"
              className={ghostCls}
              onClick={() => {
                reload();
                if (tab === 'docs') reloadDocs();
                if (tab === 'gender') reloadGender();
                reloadDetail();
              }}
            >
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <Panel title="إشعارات جديدة" description="عناصر قيد المراجعة — اتخذ قرارًا دون تحميل كل المستخدمين.">
        {pendingItemsLoading ? (
          <div className="text-xs text-muted">جارٍ تحميل عناصر المراجعة…</div>
        ) : !pendingItems ||
          pendingItems.docs.length === 0 &&
            pendingItems.genders.length === 0 &&
            pendingItems.vehicles.length === 0 &&
            pendingItems.roles.length === 0 ? (
          <div className="text-xs text-muted">لا توجد عناصر قيد المراجعة.</div>
        ) : (
          <div className="flex flex-col gap-2">
            {pendingItems.docs.map(({ user_id, person, docs }) => (
              <div key={`docs-${user_id}`} className="flex flex-col gap-1.5 rounded-md border border-line bg-surface2/60 p-2.5">
                <div className="text-xs font-semibold text-ink">
                  {person?.name ?? user_id}
                </div>
                {docs.map((doc) => (
                  <div key={doc.id} className="flex flex-wrap items-center justify-between gap-2">
                    <span className="text-xs">
                      وثيقة {TYPE_LABELS[doc.type] ?? doc.type}
                      {doc.side !== 'single' ? ` — ${doc.side === 'front' ? 'أمامي' : 'خلفي'}` : ''}
                    </span>
                    <div className="flex gap-1.5">
                      <button type="button" className={ghostCls} onClick={() => void reviewDocument(doc, 'approved')}>
                        اعتماد
                      </button>
                      <button type="button" className={ghostCls} onClick={() => void reviewDocument(doc, 'rejected')}>
                        رفض
                      </button>
                    </div>
                  </div>
                ))}
              </div>
            ))}
            {pendingItems.genders.map(({ verification, person }) => (
              <div key={`gender-${verification.id}`} className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-line bg-surface2/60 p-2.5">
                <div className="text-xs">
                  <span className="font-semibold text-ink">توثيق جنس</span>
                  <span className="text-muted"> — {person?.name ?? verification.user_id} ({verification.declared_gender})</span>
                </div>
                <div className="flex gap-1.5">
                  <button type="button" className={ghostCls} onClick={() => void reviewGender(verification, 'approved')}>
                    اعتماد
                  </button>
                  <button type="button" className={ghostCls} onClick={() => void reviewGender(verification, 'rejected')}>
                    رفض
                  </button>
                </div>
              </div>
            ))}
            {pendingItems.vehicles.map(({ vehicle, captain }) => (
              <div key={`vehicle-${vehicle.id}`} className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-line bg-surface2/60 p-2.5">
                <div className="text-xs">
                  <span className="font-semibold text-ink">مركبة {vehicleLabel(vehicle.type)} {vehicle.brand ?? ''} {vehicle.model ?? ''}</span>
                  <span className="text-muted"> — {captain?.name ?? vehicle.captain_id}</span>
                </div>
                <div className="flex gap-1.5">
                  <button type="button" className={ghostCls} onClick={() => void reviewVehicle(vehicle, true)}>
                    اعتماد
                  </button>
                  <button type="button" className={ghostCls} onClick={() => void reviewVehicle(vehicle, false)}>
                    رفض
                  </button>
                </div>
              </div>
            ))}
            {pendingItems.roles.map(({ request, user }) => (
              <div key={`role-${request.id}`} className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-line bg-surface2/60 p-2.5">
                <div className="text-xs">
                  <span className="font-semibold text-ink">دور {ROLE_LABELS[request.role] ?? request.role}</span>
                  <span className="text-muted"> — {user?.name ?? request.user_id}</span>
                </div>
                <div className="flex gap-1.5">
                  <button type="button" className={ghostCls} onClick={() => void reviewRole(request.user_id, request.role, 'approved')}>
                    اعتماد
                  </button>
                  <button type="button" className={ghostCls} onClick={() => void reviewRole(request.user_id, request.role, 'rejected')}>
                    رفض
                  </button>
                </div>
              </div>
            ))}
            <div className="flex flex-wrap gap-2 pt-1">
              <button type="button" className={ghostCls} onClick={() => { setTab('docs'); setPage(1); }}>
                كل الوثائق ({pendingCounts?.docs ?? 0})
              </button>
              <button type="button" className={ghostCls} onClick={() => { setTab('gender'); setPage(1); }}>
                كل التوثيق ({pendingCounts?.genders ?? 0})
              </button>
              <a href="/vehicles/review" className={ghostCls}>
                كل المركبات ({pendingCounts?.vehicles ?? 0})
              </a>
            </div>
          </div>
        )}
      </Panel>

      <Panel
        title={tab === 'docs' ? 'توثيق المستندات' : tab === 'gender' ? 'توثيق الجنس' : 'المستخدمون'}
        description={
          tab === 'docs'
            ? 'مراجعة وثائق الكباتن: اعتماد أو رفض بعد المعاينة.'
            : tab === 'gender'
              ? 'طلبات توثيق الجنس من الركاب والكباتن.'
              : `${total} حساب في هذا التبويب`
        }
        actions={
          isSpecial ? null : (
            <Field label="بحث" className="w-56">
              <input
                className={inputCls}
                placeholder="بالاسم أو رقم الهاتف"
                value={search}
                onChange={(event) => {
                  setSearch(event.target.value);
                  setPage(1);
                }}
              />
            </Field>
          )
        }
      >
        <Tabs
          active={tab}
          onChange={(next) => {
            setTab(next as TabId);
            setPage(1);
          }}
          items={TABS.map((item) => ({ id: item.id, label: item.label }))}
        />

        {tab === 'docs' ? (
          <DocsSection
            data={docsData}
            loading={docsLoading}
            error={docsError}
            filter={docFilter}
            onFilter={setDocFilter}
            onReload={reloadDocs}
            onPreview={(path) => void previewFile(path)}
            onReview={(doc, status) => void reviewDocument(doc, status)}
          />
        ) : tab === 'gender' ? (
          <GenderSection
            data={genderData}
            loading={genderLoading}
            error={genderError}
            filter={genderFilter}
            onFilter={setGenderFilter}
            onReload={reloadGender}
            onPreview={(path) => void previewFile(path)}
            onReview={(row, status) => void reviewGender(row, status)}
          />
        ) : loading ? (
          <SkeletonTable rows={6} cols={6} />
        ) : rows.length === 0 ? (
          <EmptyState
            icon="👥"
            title="لا حسابات"
            message={
              tab === 'parent'
                ? 'لا يوجد أولياء أمور مسجّلون بعد (يُشتق هذا التبويب من أبناء مسجّلين في students).'
                : 'لا نتائج مطابقة.'
            }
          />
        ) : (
          <>
            <div className="hidden md:block">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    {columns.map((column) => (
                      <th key={column} className={thCls}>
                        {column}
                      </th>
                    ))}
                    <th className={thCls}>إجراءات</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((user) => (
                    <tr key={user.id} className="border-b border-line/60">
                      <td className={tdCls}>
                        <div className="flex items-center gap-2">
                          <button type="button" className="font-semibold text-ink hover:text-brand" onClick={() => setDetailId(user.id)}>
                            {user.name}
                          </button>
                          {user.attention ? (
                            <span
                              className="inline-flex items-center gap-1 rounded-full bg-red-500/15 px-1.5 py-0.5 text-2xs font-bold text-red-600"
                              title="مستندات قيد المراجعة"
                            >
                              <span className="h-1.5 w-1.5 rounded-full bg-red-500" />
                              مراجعة
                            </span>
                          ) : null}
                          {user.override ? (
                            <span
                              className="inline-flex items-center rounded-full bg-emerald-500/15 px-1.5 py-0.5 text-2xs font-bold text-emerald-700"
                              title="عمولة خاصة شغالة دلوقتي"
                            >
                              عمولة {user.override.percentage}٪{' '}
                              {user.override.ends_at
                                ? `لحد ${dateOnly(user.override.ends_at)}`
                                : 'للعمر'}
                            </span>
                          ) : null}
                        </div>
                      </td>
                      <td className={cx(tdCls, 'whitespace-nowrap')} dir="ltr">
                        {user.phone}
                      </td>
                      <td className={tdCls}>
                        <RoleBadges roles={user.roles} />
                      </td>
                      {tab === 'captain' ? (
                        <>
                          <td className={tdCls}>{user.vehicle}</td>
                          <td className={tdCls}>{Number(user.rating).toFixed(1)}</td>
                          <td className={tdCls}>
                            <Badge tone={user.female_verified ? 'ok' : 'warn'}>{user.female_verified ? 'موثقة' : '—'}</Badge>
                          </td>
                          <td className={tdCls}>
                            <Badge tone={user.docs_verified ? 'ok' : 'warn'}>
                              {user.docs_verified ? 'متحققة' : 'ناقصة'}
                            </Badge>
                          </td>
                        </>
                      ) : tab === 'parent' ? (
                        <>
                          <td className={tdCls}>{user.children}</td>
                          <td className={tdCls}>{user.active_subs}</td>
                        </>
                      ) : tab === 'admin' ? (
                        <td className={tdCls}>{dateOnly(user.created_at)}</td>
                      ) : (
                        <>
                          <td className={tdCls}>{user.trips}</td>
                          <td className={tdCls}>{Number(user.rating).toFixed(1)}</td>
                        </>
                      )}
                      <td className={tdCls}>
                        <Badge tone={user.status === 'active' ? 'ok' : 'danger'}>
                          {user.status === 'active' ? 'نشط' : 'محظور'}
                        </Badge>
                      </td>
                      <td className={tdCls}>
                        <div className="flex flex-wrap gap-1">
                          <button type="button" className={ghostCls} onClick={() => setDetailId(user.id)}>
                            تفاصيل
                          </button>
                          {tab === 'captain' ? (
                            <>
                              <button type="button" className={ghostCls} onClick={() => void verify(user)}>
                                تحقق
                              </button>
                              <button
                                type="button"
                                className={ghostCls}
                                onClick={() =>
                                  setCommissionDraft({
                                    user,
                                    percentage: user.override ? String(user.override.percentage) : '',
                                    start: new Date().toISOString().slice(0, 10),
                                    end: user.override?.ends_at
                                      ? user.override.ends_at.slice(0, 10)
                                      : '',
                                    lifetime: user.override ? user.override.ends_at == null : false,
                                  })
                                }
                              >
                                عمولة
                              </button>
                            </>
                          ) : null}
                          {tab !== 'parent' ? (
                            <button type="button" className={ghostCls} onClick={() => setRoleDraft({ user, role: user.role })}>
                              الدور
                            </button>
                          ) : null}
                          {user.status === 'active' ? (
                            <ConfirmButton
                              label="حظر"
                              title={`حظر «${user.name}»`}
                              message="لن يستطيع الحساب استخدام التطبيق حتى رفع الحظر."
                              confirmLabel="حظر"
                              onConfirm={() => setStatus(user, true)}
                            />
                          ) : (
                            <button type="button" className={btnCls} onClick={() => void setStatus(user, false)}>
                              رفع الحظر
                            </button>
                          )}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex flex-col gap-2 md:hidden">
              {rows.map((user) => (
                <article key={user.id} className="rounded-md border border-line bg-surface2/60 p-3">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="flex items-center gap-2">
                        <div className="font-semibold text-ink">{user.name}</div>
                        {user.attention ? (
                          <span className="inline-flex items-center gap-1 rounded-full bg-red-500/15 px-1.5 py-0.5 text-2xs font-bold text-red-600">
                            <span className="h-1.5 w-1.5 rounded-full bg-red-500" />
                            مراجعة
                          </span>
                        ) : null}
                      </div>
                      <div className="text-2xs text-muted" dir="ltr">
                        {user.phone}
                      </div>
                    </div>
                    <Badge tone={user.status === 'active' ? 'ok' : 'danger'}>
                      {user.status === 'active' ? 'نشط' : 'محظور'}
                    </Badge>
                  </div>
                  <button type="button" className={cx(ghostCls, 'mt-2')} onClick={() => setDetailId(user.id)}>
                    تفاصيل
                  </button>
                </article>
              ))}
            </div>

            <div className="mt-3 flex flex-wrap items-center justify-between gap-2 text-xs text-muted">
              <div className="flex items-center gap-2">
                <span>عدد الحسابات في الصفحة:</span>
                <select
                  className={inputCls}
                  style={{ width: 80 }}
                  value={pageSize}
                  onChange={(event) => {
                    setPageSize(Number(event.target.value));
                    setPage(1);
                  }}
                >
                  {PAGE_SIZE_OPTIONS.map((size) => (
                    <option key={size} value={size}>
                      {size}
                    </option>
                  ))}
                </select>
                <span>صفحة {page} من {pages} — {total} حساب</span>
              </div>
              <div className="flex gap-1.5">
                <button
                  type="button"
                  className={ghostCls}
                  disabled={page <= 1}
                  onClick={() => setPage((current) => Math.max(1, current - 1))}
                >
                  السابق
                </button>
                <button
                  type="button"
                  className={ghostCls}
                  disabled={page >= pages}
                  onClick={() => setPage((current) => Math.min(pages, current + 1))}
                >
                  التالي
                </button>
              </div>
            </div>
          </>
        )}
      </Panel>

      <Modal open={detailId != null} title={detail?.user?.name ? `تفاصيل: ${detail.user.name}` : 'تفاصيل الحساب'} onClose={() => setDetailId(null)} width="max-w-4xl">
        {detailLoading ? (
          <SkeletonTable rows={6} cols={4} />
        ) : detailError ? (
          <ErrorState message={detailError} onRetry={reloadDetail} />
        ) : detail ? (
          <div className="flex flex-col gap-4">
            {detail.documents.some((d) => d.status === 'pending') || detail.genderVerifications.some((v) => v.status === 'pending') ? (
              <div className="rounded-md border border-red-500/40 bg-red-500/10 px-3 py-2 text-xs font-semibold text-red-600">
                ⚠ توجد مستندات أو طلبات توثيق قيد المراجعة لهذا المستخدم.
              </div>
            ) : null}
            {/* Basic info */}
            <Panel title="البيانات الأساسية" description="كل التفاصيل المحفوظة عن الحساب.">
              <dl className="grid grid-cols-2 gap-2 text-sm">
                <div>
                  <dt className="text-2xs text-muted">الاسم</dt>
                  <dd className="m-0 text-ink">{detail.user.name}</dd>
                </div>
                <div>
                  <dt className="text-2xs text-muted">الهاتف</dt>
                  <dd className="m-0 text-ink" dir="ltr">{detail.user.phone}</dd>
                </div>
                <div>
                  <dt className="text-2xs text-muted">الدور النشط</dt>
                  <dd className="m-0 text-ink">{ROLE_LABELS[detail.user.role] ?? detail.user.role}</dd>
                </div>
                <div className="col-span-2">
                  <dt className="text-2xs text-muted">كل الأدوار</dt>
                  <dd className="m-0 mt-1">
                    <RoleBadges roles={detail.roles} />
                  </dd>
                </div>
                <div>
                  <dt className="text-2xs text-muted">الحالة</dt>
                  <dd className="m-0 text-ink">{statusOf(detail.user.status).label}</dd>
                </div>
                <div>
                  <dt className="text-2xs text-muted">التقييم</dt>
                  <dd className="m-0 text-ink">{Number(detail.user.rating).toFixed(1)}</dd>
                </div>
                <div>
                  <dt className="text-2xs text-muted">تاريخ الانضمام</dt>
                  <dd className="m-0 text-ink">{dateOnly(detail.user.created_at)}</dd>
                </div>
                <div>
                  <dt className="text-2xs text-muted">الجنس</dt>
                  <dd className="m-0 text-ink">{detail.user.gender ? (GENDER_LABELS[detail.user.gender] ?? '—') : '—'}</dd>
                </div>
                <div>
                  <dt className="text-2xs text-muted">توثيق الجنس</dt>
                  <dd className="m-0 text-ink">{detail.user.gender_verified ? 'موثّق' : 'غير موثّق'}</dd>
                </div>
                <div>
                  <dt className="text-2xs text-muted">تحقق الهوية</dt>
                  <dd className="m-0 text-ink">
                    {detail.user.gender_verified && detail.captain?.docs_verified ? 'مكتمل' : 'ناقص'}
                  </dd>
                </div>
                <div className="col-span-2">
                  <dt className="text-2xs text-muted">المعرّف</dt>
                  <dd className="m-0 font-mono text-2xs text-muted" dir="ltr">{detail.user.id}</dd>
                </div>
              </dl>
            </Panel>

            {/* Roles & permissions */}
            <Panel title="الأدوار والصلاحيات" description="أدوار المستخدم المسجّلة وطلبات تفعيل الأدوار وحالة الحساب.">
              <div className="mb-3 flex flex-col gap-2">
                {detail.roles.map((assignment) => (
                  <div
                    key={assignment.role}
                    className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-line bg-surface2/60 p-2.5"
                  >
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="text-sm font-semibold text-ink">
                        {ROLE_LABELS[assignment.role] ?? assignment.role}
                      </span>
                      <Badge tone={assignment.status === 'approved' ? 'ok' : assignment.status === 'rejected' ? 'danger' : assignment.status === 'suspended' ? 'danger' : 'warn'}>
                        {ROLE_STATUS_LABELS[assignment.status] ?? assignment.status}
                      </Badge>
                      {assignment.status === 'approved' && assignment.active ? <Badge tone="info">نشط الآن</Badge> : null}
                      {assignment.status === 'suspended' && (assignment as { blocked_until?: string | null }).blocked_until ? (
                        <span className="text-2xs text-muted">
                          حتى {dateOnly((assignment as { blocked_until?: string | null }).blocked_until!)}
                        </span>
                      ) : null}
                    </div>
                    <div className="flex gap-1.5">
                      {assignment.status !== 'approved' && assignment.status !== 'suspended' ? (
                        <>
                          <button
                            type="button"
                            className={ghostCls}
                            onClick={() => void reviewRole(detail.user.id, assignment.role, 'approved')}
                          >
                            اعتماد الدور
                          </button>
                          <button
                            type="button"
                            className={ghostCls}
                            onClick={() => void reviewRole(detail.user.id, assignment.role, 'rejected')}
                          >
                            رفض
                          </button>
                        </>
                      ) : null}
                      {assignment.status === 'suspended' ? (
                        <button
                          type="button"
                          className={btnCls}
                          onClick={() => void unbanRole(detail.user.id, assignment.role)}
                        >
                          رفع حظر الدور
                        </button>
                      ) : assignment.status === 'approved' ? (
                        <button
                          type="button"
                          className={ghostCls}
                          onClick={() => void banRole(detail.user.id, assignment.role)}
                        >
                          حظر الدور
                        </button>
                      ) : null}
                    </div>
                  </div>
                ))}
                {detail.roleRequests.length > 0 ? (
                  <div className="rounded-md border border-line bg-surface2/40 p-2.5">
                    <div className="mb-1.5 text-xs font-bold text-ink">طلبات تفعيل الأدوار</div>
                    <ul className="m-0 flex list-none flex-col gap-1 p-0 text-xs">
                      {detail.roleRequests.map((request) => (
                        <li key={request.id} className="flex flex-wrap items-center justify-between gap-2">
                          <span className="text-ink">
                            {ROLE_LABELS[request.role] ?? request.role} ·{' '}
                            {request.status === 'approved'
                              ? 'معتمد'
                              : request.status === 'rejected'
                                ? 'مرفوض'
                                : request.status === 'cancelled'
                                  ? 'ملغي'
                                  : 'قيد المراجعة'}
                          </span>
                          <span className="text-2xs text-muted">{dateOnly(request.created_at)}</span>
                        </li>
                      ))}
                    </ul>
                  </div>
                ) : null}
              </div>
              <div className="flex flex-wrap gap-2">
                <button type="button" className={ghostCls} onClick={() => setRoleDraft({ user: detail.user, role: detail.user.role })}>
                  تغيير الدور النشط
                </button>
                {detail.user.status === 'active' ? (
                  <ConfirmButton
                    label="حظر"
                    title={`حظر «${detail.user.name}»`}
                    message="لن يستطيع الحساب استخدام التطبيق حتى رفع الحظر."
                    confirmLabel="حظر"
                    onConfirm={() => setStatus(detail.user, true)}
                  />
                ) : (
                  <button type="button" className={btnCls} onClick={() => void setStatus(detail.user, false)}>
                    رفع الحظر
                  </button>
                )}
                {detail.user.role === 'captain' ? (
                  <button type="button" className={ghostCls} onClick={() => void verify(detail.user)}>
                    إعادة التحقق من الوثائق
                  </button>
                ) : null}
                <button
                  type="button"
                  className={ghostCls}
                  aria-pressed={(detail.user as { cash_allowed?: boolean | null }).cash_allowed ?? true}
                  onClick={() =>
                    void setCashAllowed(
                      detail.user,
                      !((detail.user as { cash_allowed?: boolean | null }).cash_allowed ?? true),
                    )
                  }
                >
                  {((detail.user as { cash_allowed?: boolean | null }).cash_allowed ?? true)
                    ? 'الدفع كاش: مسموح — أوقفه'
                    : 'الدفع كاش: موقوف — اسمح بيه'}
                </button>
              </div>
            </Panel>

            {/* Captain profile */}
            {detail.captain ? (
              <Panel title="ملف الكابتن" description="بيانات captain_profiles والمركبات.">
                <dl className="grid grid-cols-2 gap-2 text-sm">
                  <div>
                    <dt className="text-2xs text-muted">الرحلات</dt>
                    <dd className="m-0 text-ink">{detail.captain.trips_count}</dd>
                  </div>
                  <div>
                    <dt className="text-2xs text-muted">الشكاوى</dt>
                    <dd className="m-0 text-ink">{detail.captain.complaints_count}</dd>
                  </div>
                  <div>
                    <dt className="text-2xs text-muted">سنوات الخبرة</dt>
                    <dd className="m-0 text-ink">{detail.captain.experience_years}</dd>
                  </div>
                  <div>
                    <dt className="text-2xs text-muted">الوثائق</dt>
                    <dd className="m-0 text-ink">{detail.captain.docs_verified ? 'متحققة' : 'ناقصة'}</dd>
                  </div>
                  <div>
                    <dt className="text-2xs text-muted">توثيق السائقة</dt>
                    <dd className="m-0 text-ink">{detail.captain.is_female_verified ? 'موثّقة' : '—'}</dd>
                  </div>
                  <div>
                    <dt className="text-2xs text-muted">الحالة</dt>
                    <dd className="m-0 text-ink">{detail.captain.active ? 'نشط' : 'غير نشط'}</dd>
                  </div>
                </dl>
                {detail.vehicles.length > 0 ? (
                  <div className="mt-3">
                    <h3 className="mb-2 text-sm font-bold text-ink">مراجعة المركبات</h3>
                    <div className="flex flex-col gap-2">
                      {detail.vehicles.map((vehicle) => (
                        <div key={vehicle.id} className="rounded-md border border-line bg-surface2/60 p-2.5">
                          <div className="flex flex-wrap items-center justify-between gap-2">
                            <div>
                              <div className="text-sm font-semibold text-ink">
                                {vehicleLabel(vehicle.type)} {vehicle.brand ?? ''} {vehicle.model ?? ''}
                              </div>
                              <div className="text-2xs text-muted">
                                {vehicle.plate ?? '—'} · {vehicle.color ?? '—'} · {vehicle.year ?? '—'}
                              </div>
                              {vehicle.reject_reason ? (
                                <div className="text-2xs text-red-600">سبب الرفض: {vehicle.reject_reason}</div>
                              ) : null}
                              <div className="mt-1 flex gap-1.5">
                                {vehicle.photo_front_url ? (
                                  <button type="button" className={ghostCls} onClick={() => void previewFile(vehicle.photo_front_url)}>
                                    أمامية
                                  </button>
                                ) : null}
                                {vehicle.photo_back_url ? (
                                  <button type="button" className={ghostCls} onClick={() => void previewFile(vehicle.photo_back_url)}>
                                    خلفية
                                  </button>
                                ) : null}
                                {vehicle.photo_plate_url ? (
                                  <button type="button" className={ghostCls} onClick={() => void previewFile(vehicle.photo_plate_url)}>
                                    لوحة
                                  </button>
                                ) : null}
                              </div>
                            </div>
                            <div className="flex items-center gap-2">
                              <Badge tone={vehicle.verified ? 'ok' : vehicle.reject_reason ? 'danger' : 'warn'}>
                                {vehicle.verified ? 'معتمدة' : vehicle.reject_reason ? 'مرفوضة' : 'قيد المراجعة'}
                              </Badge>
                              {vehicle.is_active ? <Badge tone="info">نشطة</Badge> : null}
                              {!vehicle.verified ? (
                                <>
                                  <button type="button" className={ghostCls} onClick={() => void reviewVehicle(vehicle, true)}>
                                    اعتماد
                                  </button>
                                  <button type="button" className={ghostCls} onClick={() => void reviewVehicle(vehicle, false)}>
                                    رفض
                                  </button>
                                </>
                              ) : (
                                <button type="button" className={ghostCls} onClick={() => void reviewVehicle(vehicle, false)}>
                                  إلغاء الاعتماد
                                </button>
                              )}
                            </div>
                          </div>
                        </div>
                      ))}
                    </div>
                  </div>
                ) : null}
              </Panel>
            ) : null}

            {/* Documents */}
            <Panel title="الوثائق" description="المعتمدة وغير المعتمدة، مجمّعة حسب الأدوار المسجّلة. المستندات المطلوبة وغير المرفوعة تُعرض كـ «مطلوب وغير موجود».">
              {detail.roles.filter((r) => r.status === 'approved' || r.status === 'pending').length === 0 && detail.documents.length === 0 ? (
                <EmptyState icon="📄" title="لا وثائق" message="لم يرفع هذا المستخدم وثائق بعد." />
              ) : (
                <div className="flex flex-col gap-3">
                  {buildRoleDocumentGroups({
                    documents: detail.documents,
                    genderVerifications: detail.genderVerifications,
                    requiredDocuments: detail.requiredDocuments,
                    roles: detail.roles,
                  }).map(({ role, status: roleStatus, roleDocs, sharedSatisfied, missing }) => (
                    <div key={role} className="doc-group">
                      <div className="doc-group-head">
                        <span className="doc-group-title">
                          {ROLE_LABELS[role] ?? role} — الوثائق
                        </span>
                        <div className="doc-group-meta">
                          <span className="doc-group-count">
                            {roleDocs.filter((d) => d.status === 'approved').length} من {roleDocs.length} معتمدة
                          </span>
                          <Badge tone={roleStatus === 'approved' ? 'ok' : 'warn'}>
                            {ROLE_STATUS_LABELS[roleStatus] ?? roleStatus}
                          </Badge>
                        </div>
                      </div>
                            {roleDocs.length === 0 && missing.length === 0 && sharedSatisfied.length === 0 ? (
                              <p className="m-0 text-xs text-muted">لا توجد متطلبات وثائق لهذا الدور.</p>
                            ) : null}
                            <div className="flex flex-col gap-2">
                              {roleDocs.map((doc) => (
                                <div key={doc.id} className="doc-row">
                                  <div className="doc-row-main">
                                    <span className="doc-row-title">
                                      {TYPE_LABELS[doc.type] ?? doc.type}
                                      {doc.side !== 'single' ? (
                                        <span className="doc-row-side">
                                          {' '}— {doc.side === 'front' ? 'أمامي' : 'خلفي'}
                                        </span>
                                      ) : null}
                                    </span>
                                    <span className="doc-row-meta">
                                      <time dateTime={isoStamp(doc.created_at)}>{dateOnly(doc.created_at)}</time>
                                      {doc.fromGender ? (
                                        <>
                                          <span className="doc-row-sep">·</span>
                                          <span>من طلب توثيق الجنس</span>
                                        </>
                                      ) : doc.number ? (
                                        <>
                                          <span className="doc-row-sep">·</span>
                                          <span className="num">{doc.number}</span>
                                        </>
                                      ) : null}
                                      {doc.reject_reason ? (
                                        <>
                                          <span className="doc-row-sep">·</span>
                                          <span className="doc-row-reason">{doc.reject_reason}</span>
                                        </>
                                      ) : null}
                                    </span>
                                  </div>
                                  <div className="doc-row-actions">
                                    <Badge
                                      tone={doc.status === 'approved' ? 'ok' : doc.status === 'rejected' ? 'danger' : 'warn'}
                                    >
                                      {doc.status === 'approved' ? 'معتمدة' : doc.status === 'rejected' ? 'مرفوضة' : doc.status === 'pending' ? 'قيد المراجعة' : 'غير مرفوعة'}
                                    </Badge>
                                    <div className="doc-row-buttons">
                                      {doc.file_url ? (
                                        <button
                                          type="button"
                                          className={cx(ghostCls, 'btn-sm')}
                                          onClick={() => void previewFile(doc.file_url)}
                                        >
                                          معاينة
                                        </button>
                                      ) : null}
                                      {doc.fromGender ? null : (
                                        <>
                                          <button
                                            type="button"
                                            className="btn btn-sm"
                                            onClick={() => void reviewDocument(doc, 'approved')}
                                          >
                                            اعتماد
                                          </button>
                                          <button
                                            type="button"
                                            className="btn btn-sm btn-danger-ghost"
                                            onClick={() => void reviewDocument(doc, 'rejected')}
                                          >
                                            رفض
                                          </button>
                                        </>
                                      )}
                                    </div>
                                  </div>
                                </div>
                              ))}
                              {sharedSatisfied.map(({ req, doc }) => (
                                <div key={`shared-${req.role}-${req.doc_kind}-${req.side}`} className="doc-row">
                                  <div className="doc-row-main">
                                    <span className="doc-row-title">
                                      {TYPE_LABELS[req.doc_kind] ?? req.doc_kind}
                                      {req.side !== 'single' ? (
                                        <span className="doc-row-side">
                                          {' '}— {req.side === 'front' ? 'أمامي' : 'خلفي'}
                                        </span>
                                      ) : null}
                                    </span>
                                    <span className="doc-row-meta">
                                      مستوفى من دور {ROLE_LABELS[doc.role ?? 'captain'] ?? doc.role} — لا يُطلب مرة أخرى
                                    </span>
                                  </div>
                                  <div className="doc-row-actions">
                                    <Badge tone={doc.status === 'approved' ? 'ok' : 'warn'}>
                                      {doc.status === 'approved' ? 'معتمدة' : 'قيد المراجعة'}
                                    </Badge>
                                    {doc.file_url ? (
                                      <div className="doc-row-buttons">
                                        <button
                                          type="button"
                                          className={cx(ghostCls, 'btn-sm')}
                                          onClick={() => void previewFile(doc.file_url)}
                                        >
                                          معاينة
                                        </button>
                                      </div>
                                    ) : null}
                                  </div>
                                </div>
                              ))}
                              {missing.map((req) => (
                                <div key={`${req.role}-${req.doc_kind}-${req.side}`} className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-dashed border-red-500/40 bg-red-500/5 p-2.5">
                                  <div>
                                    <div className="text-sm font-semibold text-red-600">
                                      {TYPE_LABELS[req.doc_kind] ?? req.doc_kind}
                                      {req.side !== 'single' ? ` — ${req.side === 'front' ? 'أمامي' : 'خلفي'}` : ''}
                                    </div>
                                    <div className="text-2xs text-muted">مطلوب وغير موجود</div>
                                  </div>
                                  <Badge tone="danger">مطلوب وغير موجود</Badge>
                                </div>
                              ))}
                            </div>
                          </div>
                  ))}
                  {detail.documents.filter((d) => !detail.roles.some((r) => r.role === (d.role ?? 'captain'))).length > 0 ? (
                    <div className="rounded-md border border-line bg-surface2/40 p-2.5">
                      <div className="mb-2 text-sm font-bold text-ink">مستندات أخرى</div>
                      <div className="flex flex-col gap-2">
                        {detail.documents
                          .filter((d) => !detail.roles.some((r) => r.role === (d.role ?? 'captain')))
                          .map((doc) => (
                            <div key={doc.id} className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-line bg-surface2/60 p-2.5">
                              <div className="text-sm font-semibold text-ink">{TYPE_LABELS[doc.type] ?? doc.type}</div>
                              <Badge tone={doc.status === 'approved' ? 'ok' : doc.status === 'rejected' ? 'danger' : 'warn'}>
                                {doc.status === 'approved' ? 'معتمدة' : doc.status === 'rejected' ? 'مرفوضة' : doc.status === 'pending' ? 'قيد المراجعة' : 'غير مرفوعة'}
                              </Badge>
                            </div>
                          ))}
                      </div>
                    </div>
                  ) : null}
                </div>
              )}
            </Panel>

            {/* Gender verification */}
            <Panel title="توثيق الجنس" description="طلبات توثيق الجنس ونتائجها.">
              {detail.genderVerifications.length === 0 ? (
                <EmptyState icon="🪪" title="لا طلبات" message="لم يقدّم هذا المستخدم طلب توثيق جنس." />
              ) : (
                <div className="flex flex-col gap-2">
                  {detail.genderVerifications.map((verification) => (
                    <div key={verification.id} className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-line bg-surface2/60 p-2.5">
                      <div>
                        <div className="text-sm font-semibold text-ink">
                          {verification.declared_gender === 'female' ? 'أنثى' : verification.declared_gender === 'male' ? 'ذكر' : verification.declared_gender}
                        </div>
                        <div className="text-2xs text-muted">
                          {dateOnly(verification.created_at)}
                          {verification.reject_reason ? ` · ${verification.reject_reason}` : ''}
                        </div>
                        <div className="mt-1 flex gap-1.5">
                          {verification.id_front_path ? (
                            <button type="button" className={ghostCls} onClick={() => void previewFile(verification.id_front_path)}>
                              أمامي
                            </button>
                          ) : null}
                          {verification.id_back_path ? (
                            <button type="button" className={ghostCls} onClick={() => void previewFile(verification.id_back_path)}>
                              خلفي
                            </button>
                          ) : null}
                          {verification.selfie_path ? (
                            <button type="button" className={ghostCls} onClick={() => void previewFile(verification.selfie_path)}>
                              سيلفي
                            </button>
                          ) : null}
                        </div>
                      </div>
                      <div className="flex items-center gap-2">
                        <Badge
                          tone={verification.status === 'approved' ? 'ok' : verification.status === 'rejected' ? 'danger' : 'warn'}
                        >
                          {verification.status === 'approved' ? 'موثّق' : verification.status === 'rejected' ? 'مرفوض' : 'قيد المراجعة'}
                        </Badge>
                        <button type="button" className={ghostCls} onClick={() => void reviewGender(verification, 'approved')}>
                          اعتماد
                        </button>
                        <button type="button" className={ghostCls} onClick={() => void reviewGender(verification, 'rejected')}>
                          رفض
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </Panel>

            {/* Trips */}
            <Panel title="الرحلات" description="الطلبات التي شارك فيها كراكب أو كابتن.">
              {detail.trips.length === 0 ? (
                <EmptyState icon="🚗" title="لا رحلات" message="لا توجد رحلات مرتبطة بهذا المستخدم." />
              ) : (
                <div className="flex flex-col gap-1.5">
                  {detail.trips.slice(0, 20).map((trip) => (
                    <div key={trip.id} className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-line bg-surface2/60 p-2.5 text-xs">
                      <div>
                        <div className="font-semibold text-ink">{trip.id.slice(0, 8)}</div>
                        <div className="text-2xs text-muted">
                          {trip.pickup_address ?? '—'} → {trip.drop_address ?? '—'}
                        </div>
                      </div>
                      <div className="flex items-center gap-2">
                        <Badge tone={statusOf(trip.status).tone}>{statusOf(trip.status).label}</Badge>
                        <span className="text-2xs text-muted">{dateOnly(trip.created_at)}</span>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </Panel>

            {/* Ratings */}
            <Panel title="التقييمات" description="التقييمات المُستلَمة والمُمنَحة.">
              <div className="grid gap-3 lg:grid-cols-2">
                <div>
                  <h3 className="mb-1.5 text-sm font-bold text-ink">مُستلَمة ({detail.ratingsReceived.length})</h3>
                  {detail.ratingsReceived.length === 0 ? (
                    <p className="m-0 text-xs text-muted">لا تقييمات مستلَمة.</p>
                  ) : (
                    <ul className="m-0 flex list-none flex-col gap-1 p-0 text-xs">
                      {detail.ratingsReceived.slice(0, 10).map((rating) => (
                        <li key={rating.id} className="rounded-md border border-line bg-surface2/60 p-2">
                          <div className="font-semibold text-ink">{'★'.repeat(rating.stars)} ({rating.stars})</div>
                          {rating.comment ? <div className="text-muted">{rating.comment}</div> : null}
                          <div className="text-2xs text-muted">{dateOnly(rating.created_at)}</div>
                        </li>
                      ))}
                    </ul>
                  )}
                </div>
                <div>
                  <h3 className="mb-1.5 text-sm font-bold text-ink">مُمنَحة ({detail.ratingsGiven.length})</h3>
                  {detail.ratingsGiven.length === 0 ? (
                    <p className="m-0 text-xs text-muted">لا تقييمات ممنوحة.</p>
                  ) : (
                    <ul className="m-0 flex list-none flex-col gap-1 p-0 text-xs">
                      {detail.ratingsGiven.slice(0, 10).map((rating) => (
                        <li key={rating.id} className="rounded-md border border-line bg-surface2/60 p-2">
                          <div className="font-semibold text-ink">{'★'.repeat(rating.stars)} ({rating.stars})</div>
                          {rating.comment ? <div className="text-muted">{rating.comment}</div> : null}
                          <div className="text-2xs text-muted">{dateOnly(rating.created_at)}</div>
                        </li>
                      ))}
                    </ul>
                  )}
                </div>
              </div>
            </Panel>

            {/* Complaints & support */}
            <Panel title="الشكاوى والدعم" description="شكاوى المستخدم ونتائج قرارات الدعم.">
              {detail.complaints.length === 0 ? (
                <EmptyState icon="💬" title="لا شكاوى" message="لا توجد شكاوى من هذا المستخدم." />
              ) : (
                <div className="flex flex-col gap-2">
                  {detail.complaints.map((complaint) => (
                    <div key={complaint.id} className="rounded-md border border-line bg-surface2/60 p-2.5 text-xs">
                      <div className="flex items-center justify-between gap-2">
                        <div className="font-semibold text-ink">{complaint.subject}</div>
                        <Badge
                          tone={complaint.status === 'resolved' ? 'ok' : complaint.status === 'rejected' ? 'danger' : 'warn'}
                        >
                          {complaint.status === 'resolved' ? 'تم الحل' : complaint.status === 'rejected' ? 'مرفوضة' : complaint.status === 'under_review' ? 'قيد المراجعة' : 'مفتوحة'}
                        </Badge>
                      </div>
                      <div className="mt-1 text-muted">{complaint.body}</div>
                      {complaint.admin_reply ? (
                        <div className="mt-1 text-2xs text-ink">رد الدعم: {complaint.admin_reply}</div>
                      ) : null}
                      <div className="mt-1 text-2xs text-muted">{dateOnly(complaint.created_at)}</div>
                    </div>
                  ))}
                </div>
              )}
            </Panel>

            {/* Violations */}
            {detail.violations.length > 0 ? (
              <Panel title="المخالفات" description="المخالفات المسجّلة بحق الكابتن.">
                <div className="flex flex-col gap-1.5">
                  {detail.violations.map((violation) => (
                    <div key={violation.id} className="rounded-md border border-line bg-surface2/60 p-2.5 text-xs">
                      <div className="font-semibold text-ink">{violation.type}</div>
                      {violation.note ? <div className="text-muted">{violation.note}</div> : null}
                      <div className="text-2xs text-muted">
                        {dateOnly(violation.created_at)} · حظر {violation.block_days} يوم · {violation.penalty_amount}
                      </div>
                    </div>
                  ))}
                </div>
              </Panel>
            ) : null}

            {/* Notes */}
            <Panel title="الملاحظات" description="ملاحظات الادمن (داخلية).">
              <div className="mb-3 flex gap-2">
                <input
                  className={inputCls}
                  placeholder="أضف ملاحظة…"
                  value={noteDraft}
                  onChange={(event) => setNoteDraft(event.target.value)}
                />
                <button type="button" className={btnCls} onClick={() => void addNote()}>
                  إضافة
                </button>
              </div>
              {detail.notes.length === 0 ? (
                <p className="m-0 text-xs text-muted">لا توجد ملاحظات بعد.</p>
              ) : (
                <div className="flex flex-col gap-1.5">
                  {detail.notes.map((note) => (
                    <div key={note.id} className="rounded-md border border-line bg-surface2/60 p-2.5 text-xs">
                      <div className="text-ink">{note.note}</div>
                      <div className="mt-1 flex flex-wrap items-center gap-2 text-2xs text-muted">
                        {note.tag && NOTE_TAG_LABEL[note.tag] ? (
                          <Badge tone={note.tag === 'praise' ? 'ok' : note.tag === 'warning' ? 'danger' : 'info'}>
                            {NOTE_TAG_LABEL[note.tag]}
                          </Badge>
                        ) : null}
                        {note.order_kind && note.order_id ? (
                          <span>
                            {`من ${orderKindLabel(note.order_kind, serviceNames)} ${note.order_id.slice(0, 8)}`}
                          </span>
                        ) : null}
                        <span>{dateOnly(note.created_at)}</span>
                        {note.author ? <span>{`— ${note.author}`}</span> : null}
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </Panel>

            {/* One support conversation per account, and it is the only one. */}
            <Panel
              title="محادثة الدعم"
              description="محادثة واحدة على الحساب — أي رسالة تقدر تشاور على الطلب اللي هي بخصوصه."
            >
              <SupportThread userId={detail.user.id} userName={detail.user.name} height={320} />
            </Panel>
          </div>
        ) : null}
      </Modal>

      <Modal
        open={roleDraft != null}
        title="تغيير الدور النشط"
        onClose={() => setRoleDraft(null)}
        width="max-w-md"
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setRoleDraft(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} onClick={() => void changeRole()}>
              تأكيد التغيير
            </button>
          </>
        }
      >
        {roleDraft ? (
          <>
            <p className="m-0 mb-2 text-sm text-muted">
              الحساب: <strong className="text-ink">{roleDraft.user.name}</strong>
            </p>
            <p className="m-0 mb-2 text-sm text-muted">
              الأدوار المسجّلة:{' '}
              {roleDraft.user.roles.length === 0
                ? ROLE_LABELS[roleDraft.user.role] ?? roleDraft.user.role
                : roleDraft.user.roles
                    .map((assignment) => ROLE_LABELS[assignment.role] ?? assignment.role)
                    .join('، ')}
            </p>
            <Field
              label="الدور النشط الجديد"
              hint="التغيير بيخلّي الدور المختار هو النشط اللي التطبيق بيشتغل بيه، وباقي أدوار الحساب بتفضل مسجّلة لكن مش نشطة."
            >
              <select
                className={inputCls}
                value={roleDraft.role}
                onChange={(event) => setRoleDraft({ ...roleDraft, role: event.target.value })}
              >
                {ROLE_VALUES.map((role) => (
                  <option key={role} value={role}>
                    {ROLE_LABELS[role] ?? role}
                  </option>
                ))}
              </select>
            </Field>
          </>
        ) : null}
      </Modal>

      <Modal
        open={commissionDraft != null}
        title="عمولة خاصة"
        onClose={() => setCommissionDraft(null)}
        width="max-w-md"
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setCommissionDraft(null)}>
              إلغاء
            </button>
            {commissionDraft?.user.override ? (
              <button
                type="button"
                className="btn btn-danger"
                disabled={commissionBusy}
                onClick={() => void clearCommission()}
              >
                شيل العمولة الخاصة
              </button>
            ) : null}
            <button
              type="button"
              className={btnCls}
              disabled={commissionBusy}
              onClick={() => void saveCommission()}
            >
              {commissionBusy ? 'بيحفظ…' : 'حفظ'}
            </button>
          </>
        }
      >
        {commissionDraft ? (
          <>
            <p className="m-0 mb-2 text-sm text-muted">
              الحساب: <strong className="text-ink">{commissionDraft.user.name}</strong>
            </p>
            <p className="m-0 mb-3 text-2xs leading-relaxed text-muted">
              النسبة دي بتحل مكان نسبة الشركة للمدة اللي تحددها. لما المدة تخلص، الكابتن بيرجع لنسبة
              الشركة لوحده من غير أي إجراء. سيب تاريخ النهاية فاضي لو عايزها للعمر.
            </p>
            <div className="flex flex-col gap-3">
              <Field label="النسبة ٪ *" hint="من ٠ لـ ١٠٠. ٠٪ يعني من غير عمولة.">
                <input
                  className={inputCls}
                  dir="ltr"
                  inputMode="decimal"
                  value={commissionDraft.percentage}
                  onChange={(event) =>
                    setCommissionDraft({ ...commissionDraft, percentage: event.target.value })
                  }
                  placeholder="0"
                />
              </Field>
              <div className="grid gap-3 sm:grid-cols-2">
                <Field label="تبدأ من">
                  <input
                    type="date"
                    className={inputCls}
                    dir="ltr"
                    value={commissionDraft.start}
                    onChange={(event) =>
                      setCommissionDraft({ ...commissionDraft, start: event.target.value })
                    }
                  />
                </Field>
                <Field
                  label="تنتهي في"
                  hint={commissionDraft.lifetime ? 'للعمر — من غير نهاية' : undefined}
                >
                  <input
                    type="date"
                    className={inputCls}
                    dir="ltr"
                    disabled={commissionDraft.lifetime}
                    value={commissionDraft.end}
                    onChange={(event) =>
                      setCommissionDraft({ ...commissionDraft, end: event.target.value })
                    }
                  />
                </Field>
              </div>
              <label className="flex items-center gap-2 text-sm">
                <input
                  type="checkbox"
                  checked={commissionDraft.lifetime}
                  onChange={(event) =>
                    setCommissionDraft({
                      ...commissionDraft,
                      lifetime: event.target.checked,
                      end: event.target.checked ? '' : commissionDraft.end,
                    })
                  }
                />
                للعمر (من غير تاريخ انتهاء)
              </label>
            </div>
          </>
        ) : null}
      </Modal>

      <Modal
        open={addOpen}
        title="إضافة مستخدم جديد"
        onClose={() => setAddOpen(false)}
        width="max-w-lg"
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setAddOpen(false)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} disabled={addBusy} onClick={() => void createUser()}>
              {addBusy ? 'جارٍ الإنشاء…' : 'إنشاء المستخدم'}
            </button>
          </>
        }
      >
        <div className="flex flex-col gap-3">
          <p className="m-0 rounded-md border border-line bg-surface2/50 px-3 py-2 text-2xs leading-relaxed text-muted">
            يُنشئ الحساب بحالة نشطة ويضيفه إلى قائمة المستخدمين. المستخدم المسجّل بالهاتف يدخل للتطبيق بكود
            التحقق المعتاد، وحساب البريد يدخل بكلمة المرور التي تحددها.
          </p>
          <Field label="الاسم *">
            <input
              className={inputCls}
              value={addForm.name}
              onChange={(event) => setAddForm({ ...addForm, name: event.target.value })}
              placeholder="مثال: محمد أحمد"
            />
          </Field>
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="رقم الهاتف" hint="مثال: 01012345678">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="tel"
                value={addForm.phone}
                onChange={(event) => setAddForm({ ...addForm, phone: event.target.value })}
              />
            </Field>
            <Field label="البريد الإلكتروني" hint="اختياري لحساب الهاتف">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="email"
                value={addForm.email}
                onChange={(event) => setAddForm({ ...addForm, email: event.target.value })}
              />
            </Field>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="الدور الأساسي *">
              <select
                className={inputCls}
                value={addForm.role}
                onChange={(event) => setAddForm({ ...addForm, role: event.target.value })}
              >
                {ROLE_VALUES.map((role) => (
                  <option key={role} value={role}>
                    {ROLE_LABELS[role] ?? role}
                  </option>
                ))}
              </select>
            </Field>
            <Field label="كلمة المرور" hint="مطلوبة لحساب البريد فقط (8 أحرف على الأقل)">
              <input
                className={inputCls}
                dir="ltr"
                type="password"
                autoComplete="new-password"
                value={addForm.password}
                onChange={(event) => setAddForm({ ...addForm, password: event.target.value })}
              />
            </Field>
          </div>
        </div>
      </Modal>
    </>
  );
}

/** Documents verification tab: every captain document in one list. */
function DocsSection({
  data,
  loading,
  error,
  filter,
  onFilter,
  onReload,
  onPreview,
  onReview,
}: {
  data: DocsList | null;
  loading: boolean;
  error: string | null;
  filter: 'pending' | 'approved' | 'rejected' | 'all';
  onFilter: (next: 'pending' | 'approved' | 'rejected' | 'all') => void;
  onReload: () => void;
  onPreview: (path: string | null) => void;
  onReview: (doc: Doc, status: 'approved' | 'rejected') => void;
}) {
  if (error) return <ErrorState message={error} onRetry={onReload} />;
  if (loading || !data) return <SkeletonTable rows={5} cols={5} />;
  const counts = { pending: 0, approved: 0, rejected: 0, all: data.rows.length };
  for (const row of data.rows) {
    if (row.status === 'pending') counts.pending++;
    if (row.status === 'approved') counts.approved++;
    if (row.status === 'rejected') counts.rejected++;
  }
  const rows = filter === 'all' ? data.rows : data.rows.filter((row) => row.status === filter);
  return (
    <>
      <Tabs
        active={filter}
        onChange={(next) => onFilter(next as typeof filter)}
        items={[
          { id: 'pending', label: 'قيد المراجعة', count: counts.pending },
          { id: 'approved', label: 'معتمدة', count: counts.approved },
          { id: 'rejected', label: 'مرفوضة', count: counts.rejected },
          { id: 'all', label: 'الكل', count: counts.all },
        ]}
      />
      {rows.length === 0 ? (
        <EmptyState icon="📄" title="لا وثائق" message="لا توجد وثائق في هذه الحالة." />
      ) : (
        <div className="hidden md:block">
          <table className={tableCls}>
            <thead>
              <tr className="border-b border-line">
                <th className={thCls}>الكابتن</th>
                <th className={thCls}>الوثيقة</th>
                <th className={thCls}>الحالة</th>
                <th className={thCls}>التاريخ</th>
                <th className={thCls}>إجراءات</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((doc) => {
                const person = data.people[doc.user_id];
                return (
                  <tr key={doc.id} className="border-b border-line/60">
                    <td className={tdCls}>
                      <div className="font-semibold text-ink">{person?.name ?? 'كابتن'}</div>
                      <div className="text-2xs text-muted" dir="ltr">{person?.phone ?? doc.user_id.slice(0, 8)}</div>
                    </td>
                    <td className={tdCls}>
                      {TYPE_LABELS[doc.type] ?? doc.type}
                      {doc.side !== 'single' ? ` — ${doc.side === 'front' ? 'أمامي' : 'خلفي'}` : ''}
                      {doc.number ? <div className="text-2xs text-muted">{doc.number}</div> : null}
                      {doc.reject_reason ? <div className="text-2xs text-danger">{doc.reject_reason}</div> : null}
                    </td>
                    <td className={tdCls}>
                      <Badge tone={doc.status === 'approved' ? 'ok' : doc.status === 'rejected' ? 'danger' : 'warn'}>
                        {DOC_STATUS_LABEL[doc.status] ?? doc.status}
                      </Badge>
                    </td>
                    <td className={tdCls}>{dateOnly(doc.created_at)}</td>
                    <td className={tdCls}>
                      <div className="flex flex-wrap gap-1.5">
                        {doc.file_url ? (
                          <button type="button" className={ghostCls} onClick={() => onPreview(doc.file_url)}>
                            معاينة
                          </button>
                        ) : null}
                        <button type="button" className={ghostCls} onClick={() => onReview(doc, 'approved')}>
                          اعتماد
                        </button>
                        <button type="button" className={ghostCls} onClick={() => onReview(doc, 'rejected')}>
                          رفض
                        </button>
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </>
  );
}

/** Gender verification tab: every request with its three document photos. */
function GenderSection({
  data,
  loading,
  error,
  filter,
  onFilter,
  onReload,
  onPreview,
  onReview,
}: {
  data: GenderList | null;
  loading: boolean;
  error: string | null;
  filter: 'pending' | 'approved' | 'rejected' | 'all';
  onFilter: (next: 'pending' | 'approved' | 'rejected' | 'all') => void;
  onReload: () => void;
  onPreview: (path: string | null) => void;
  onReview: (row: Verification, status: 'approved' | 'rejected') => void;
}) {
  if (error) return <ErrorState message={error} onRetry={onReload} />;
  if (loading || !data) return <SkeletonTable rows={5} cols={5} />;
  const counts = { pending: 0, approved: 0, rejected: 0, all: data.rows.length };
  for (const row of data.rows) {
    if (row.status === 'pending') counts.pending++;
    if (row.status === 'approved') counts.approved++;
    if (row.status === 'rejected') counts.rejected++;
  }
  const rows = filter === 'all' ? data.rows : data.rows.filter((row) => row.status === filter);
  return (
    <>
      <Tabs
        active={filter}
        onChange={(next) => onFilter(next as typeof filter)}
        items={[
          { id: 'pending', label: 'قيد المراجعة', count: counts.pending },
          { id: 'approved', label: 'موثّقة', count: counts.approved },
          { id: 'rejected', label: 'مرفوضة', count: counts.rejected },
          { id: 'all', label: 'الكل', count: counts.all },
        ]}
      />
      {rows.length === 0 ? (
        <EmptyState icon="🪪" title="لا طلبات" message="لا توجد طلبات توثيق جنس في هذه الحالة." />
      ) : (
        <div className="hidden md:block">
          <table className={tableCls}>
            <thead>
              <tr className="border-b border-line">
                <th className={thCls}>المستخدم</th>
                <th className={thCls}>الدور</th>
                <th className={thCls}>النوع المطلوب</th>
                <th className={thCls}>الصور</th>
                <th className={thCls}>الحالة</th>
                <th className={thCls}>إجراءات</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => {
                const person = data.people[row.user_id];
                return (
                  <tr key={row.id} className="border-b border-line/60">
                    <td className={tdCls}>
                      <div className="font-semibold text-ink">{person?.name ?? 'مستخدم'}</div>
                      <div className="text-2xs text-muted" dir="ltr">{person?.phone ?? row.user_id.slice(0, 8)}</div>
                    </td>
                    <td className={tdCls}>
                      <Badge tone={row.role === 'captain' ? 'ok' : 'warn'}>
                        {row.role === 'captain' ? 'كابتن' : 'راكب'}
                      </Badge>
                    </td>
                    <td className={tdCls}>
                      {row.declared_gender === 'female' ? 'أنثى' : row.declared_gender === 'male' ? 'ذكر' : row.declared_gender}
                    </td>
                    <td className={tdCls}>
                      <div className="flex flex-wrap gap-1.5">
                        {row.id_front_path ? (
                          <button type="button" className={ghostCls} onClick={() => onPreview(row.id_front_path)}>
                            أمامي
                          </button>
                        ) : null}
                        {row.id_back_path ? (
                          <button type="button" className={ghostCls} onClick={() => onPreview(row.id_back_path)}>
                            خلفي
                          </button>
                        ) : null}
                        {row.selfie_path ? (
                          <button type="button" className={ghostCls} onClick={() => onPreview(row.selfie_path)}>
                            سيلفي
                          </button>
                        ) : null}
                      </div>
                    </td>
                    <td className={tdCls}>
                      <Badge tone={row.status === 'approved' ? 'ok' : row.status === 'rejected' ? 'danger' : 'warn'}>
                        {row.status === 'approved' ? 'موثّق' : row.status === 'rejected' ? 'مرفوض' : 'قيد المراجعة'}
                      </Badge>
                      {row.reject_reason ? <div className="text-2xs text-danger">{row.reject_reason}</div> : null}
                    </td>
                    <td className={tdCls}>
                      <div className="flex flex-wrap gap-1.5">
                        <button type="button" className={ghostCls} onClick={() => onReview(row, 'approved')}>
                          اعتماد
                        </button>
                        <button type="button" className={ghostCls} onClick={() => onReview(row, 'rejected')}>
                          رفض
                        </button>
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </>
  );
}

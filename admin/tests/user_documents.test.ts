import { describe, expect, it } from 'vitest';
import {
  buildRoleDocumentGroups,
  docKeyOf,
  type GenderVerificationDoc,
  type RequiredDocument,
  type RoleAssignment,
  type UserDocument,
} from '@/lib/user-documents';

const requiredDocuments: RequiredDocument[] = [
  { role: 'rider', doc_kind: 'selfie', side: 'single', required: true, sort_order: 1 },
  { role: 'rider', doc_kind: 'national_id', side: 'front', required: true, sort_order: 2 },
  { role: 'rider', doc_kind: 'national_id', side: 'back', required: true, sort_order: 3 },
  { role: 'captain', doc_kind: 'selfie', side: 'single', required: true, sort_order: 1 },
  { role: 'captain', doc_kind: 'national_id', side: 'front', required: true, sort_order: 2 },
  { role: 'captain', doc_kind: 'national_id', side: 'back', required: true, sort_order: 3 },
  { role: 'captain', doc_kind: 'driving_license', side: 'front', required: true, sort_order: 4 },
  { role: 'captain', doc_kind: 'vehicle_license', side: 'front', required: true, sort_order: 5 },
  { role: 'captain', doc_kind: 'vehicle_photo', side: 'single', required: true, sort_order: 6 },
  { role: 'artisan', doc_kind: 'police_record', side: 'single', required: false, sort_order: 4 },
];

const roles: RoleAssignment[] = [
  { role: 'rider', status: 'approved', active: true },
  { role: 'captain', status: 'approved', active: false },
  { role: 'guardian', status: 'pending', active: false },
  { role: 'artisan', status: 'rejected', active: false },
];

let nextId = 0;
const makeDoc = (
  type: string,
  side: string,
  overrides: Partial<UserDocument> = {},
): UserDocument => ({
  id: `doc-${++nextId}`,
  user_id: 'u1',
  role: 'captain',
  type,
  side,
  file_url: `u1/${type}-${side}.jpg`,
  status: 'approved',
  reject_reason: null,
  expires_at: null,
  created_at: '2026-12-20T10:00:00Z',
  number: null,
  ...overrides,
});

const captainIdentity = (overrides: Partial<UserDocument> = {}) => [
  makeDoc('selfie', 'single', overrides),
  makeDoc('national_id', 'front', overrides),
  makeDoc('national_id', 'back', overrides),
];

const groupOf = (
  groups: ReturnType<typeof buildRoleDocumentGroups>,
  role: string,
) => groups.find((g) => g.role === role)!;

describe('تجميع المستندات المشتركة بين الأدوار', () => {
  it('لا يطلب السيلفي والبطاقة المعتمدتين تحت الكابتن مرة أخرى من الراكب', () => {
    const documents = [
      ...captainIdentity(),
      makeDoc('driving_license', 'front'),
      makeDoc('vehicle_license', 'front'),
      makeDoc('vehicle_photo', 'single'),
    ];
    const groups = buildRoleDocumentGroups({ documents, genderVerifications: [], requiredDocuments, roles });

    const rider = groupOf(groups, 'rider');
    expect(rider.missing).toEqual([]);
    expect(rider.roleDocs).toEqual([]);
    expect(rider.sharedSatisfied.map((item) => item.req.doc_kind + ':' + item.req.side)).toEqual([
      'selfie:single',
      'national_id:front',
      'national_id:back',
    ]);
    expect(rider.sharedSatisfied.every((item) => item.doc.role === 'captain')).toBe(true);

    const captain = groupOf(groups, 'captain');
    expect(captain.sharedSatisfied).toEqual([]);
    expect(captain.missing).toEqual([]);
    expect(captain.roleDocs).toHaveLength(6);
  });

  it('لا يعرض أي مستند في أكثر من مكان داخل الدور نفسه', () => {
    const documents = [
      makeDoc('selfie', 'single', { role: 'captain', status: 'pending' }),
      makeDoc('national_id', 'front', { role: 'captain', status: 'approved' }),
    ];
    const groups = buildRoleDocumentGroups({ documents, genderVerifications: [], requiredDocuments, roles });

    for (const group of groups) {
      const roleDocKeys = group.roleDocs.map((d) => docKeyOf(d.type, d.side));
      const sharedKeys = group.sharedSatisfied.map((item) => docKeyOf(item.req.doc_kind, item.req.side));
      const missingKeys = group.missing.map((r) => docKeyOf(r.doc_kind, r.side));

      expect(new Set(roleDocKeys).size).toBe(roleDocKeys.length);
      expect(sharedKeys.filter((key) => roleDocKeys.includes(key))).toEqual([]);
      expect(missingKeys.filter((key) => sharedKeys.includes(key))).toEqual([]);
      expect(missingKeys.filter((key) => roleDocKeys.includes(key))).toEqual([]);
    }
  });

  it('المستند المرفوض لا يُحتسب مستوفى لدور آخر', () => {
    const documents = captainIdentity({ status: 'rejected', reject_reason: 'الصورة غير واضحة' });
    const groups = buildRoleDocumentGroups({ documents, genderVerifications: [], requiredDocuments, roles });

    const rider = groupOf(groups, 'rider');
    expect(rider.sharedSatisfied).toEqual([]);
    expect(rider.missing.map((r) => docKeyOf(r.doc_kind, r.side)).sort()).toEqual([
      'national_id:back',
      'national_id:front',
      'selfie:single',
    ]);

    const captain = groupOf(groups, 'captain');
    expect(captain.roleDocs.every((doc) => doc.status === 'rejected')).toBe(true);
  });

  it('المستند المشترك قيد المراجعة يظهر مستوفى ولا يُعرض كمطلوب وغير موجود', () => {
    const documents = [
      makeDoc('selfie', 'single', { role: 'captain', status: 'pending' }),
      makeDoc('national_id', 'front', { role: 'captain', status: 'pending' }),
      makeDoc('national_id', 'back', { role: 'captain', status: 'pending' }),
    ];
    const groups = buildRoleDocumentGroups({ documents, genderVerifications: [], requiredDocuments, roles });

    const rider = groupOf(groups, 'rider');
    expect(rider.missing).toEqual([]);
    expect(rider.sharedSatisfied).toHaveLength(3);
    expect(rider.sharedSatisfied.every((item) => item.doc.status === 'pending')).toBe(true);
  });

  it('يدمج مستندات توثيق الجنس كصفوف مستندات للراكب دون تكرار الموجود', () => {
    const gender: GenderVerificationDoc[] = [
      {
        id: 'gv1',
        user_id: 'u1',
        role: 'rider',
        id_front_path: 'u1/id-front.jpg',
        id_back_path: 'u1/id-back.jpg',
        selfie_path: 'u1/selfie.jpg',
        status: 'pending',
        reject_reason: null,
        created_at: '2026-12-20T11:00:00Z',
      },
    ];
    const groups = buildRoleDocumentGroups({
      documents: [makeDoc('national_id', 'front', { role: 'rider', status: 'rejected' })],
      genderVerifications: gender,
      requiredDocuments,
      roles,
    });

    const rider = groupOf(groups, 'rider');
    const frontRows = rider.roleDocs.filter((d) => d.type === 'national_id' && d.side === 'front');
    expect(frontRows).toHaveLength(1);
    expect(frontRows[0].fromGender).toBeUndefined();
    expect(rider.roleDocs.filter((d) => d.fromGender)).toHaveLength(2);
    // The rejected real row wins over the gender upload for the same side, so
    // only national_id:front stays missing; back + selfie are satisfied.
    expect(rider.missing.map((r) => docKeyOf(r.doc_kind, r.side))).toEqual(['national_id:front']);
    expect(rider.sharedSatisfied).toEqual([]);
  });

  it('المستندات القديمة بدون دور تُحسب للكابتن ولا تظهر كمستند مشترك', () => {
    const documents = [makeDoc('selfie', 'single', { role: null })];
    const groups = buildRoleDocumentGroups({ documents, genderVerifications: [], requiredDocuments, roles });

    const captain = groupOf(groups, 'captain');
    expect(captain.roleDocs.map((d) => d.type)).toEqual(['selfie']);
    expect(captain.sharedSatisfied).toEqual([]);
    expect(captain.missing.map((r) => docKeyOf(r.doc_kind, r.side))).not.toContain('selfie:single');
  });

  it('يعرض الأدوار المعتمدة أو قيد المراجعة فقط', () => {
    const groups = buildRoleDocumentGroups({
      documents: [],
      genderVerifications: [],
      requiredDocuments,
      roles,
    });
    expect(groups.map((g) => g.role)).toEqual(['rider', 'captain', 'guardian']);
    expect(groups.map((g) => g.role)).not.toContain('artisan');
  });
});

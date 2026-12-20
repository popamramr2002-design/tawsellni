/**
 * Pure aggregation of a user's documents by role for the users page.
 *
 * Shared identity documents (selfie, national ID) are uploaded once for the
 * whole account: a required document that already exists under another role is
 * reported as `sharedSatisfied`, never as missing, so it is not requested again.
 */

export type UserDocumentStatus = 'missing' | 'pending' | 'approved' | 'rejected';

export type UserDocument = {
  id: string;
  user_id: string;
  role: string | null;
  type: string;
  side: string;
  file_url: string | null;
  status: UserDocumentStatus;
  reject_reason: string | null;
  expires_at: string | null;
  created_at: string;
  number: string | null;
};

export type GenderVerificationDoc = {
  id: string;
  user_id: string;
  role: string;
  id_front_path: string | null;
  id_back_path: string | null;
  selfie_path: string | null;
  status: string;
  reject_reason: string | null;
  created_at: string;
};

export type RequiredDocument = {
  role: string;
  doc_kind: string;
  side: string;
  required: boolean;
  sort_order?: number;
};

export type RoleAssignment = {
  role: string;
  status: string;
  active?: boolean;
};

export type DocumentRow = UserDocument & { fromGender?: boolean };

export type SharedSatisfiedDoc = { req: RequiredDocument; doc: DocumentRow };

export type RoleDocumentGroup = {
  role: string;
  status: string;
  roleDocs: DocumentRow[];
  sharedSatisfied: SharedSatisfiedDoc[];
  missing: RequiredDocument[];
};

export type RoleDocumentInput = {
  documents: UserDocument[];
  genderVerifications: GenderVerificationDoc[];
  requiredDocuments: RequiredDocument[];
  roles: RoleAssignment[];
};

export const docKeyOf = (kind: string, side: string): string => `${kind}:${side}`;

export const docKey = (doc: Pick<UserDocument, 'type' | 'side'>): string => docKeyOf(doc.type, doc.side);

export const buildRoleDocumentGroups = ({
  documents,
  genderVerifications,
  requiredDocuments,
  roles,
}: RoleDocumentInput): RoleDocumentGroup[] => {
  // Gender verification uploads (selfie + national ID) satisfy the same-named
  // requirements for the role that submitted them.
  const genderDocRows: DocumentRow[] = [];
  for (const v of genderVerifications) {
    const role = v.role || 'rider';
    const status: UserDocumentStatus =
      v.status === 'approved' ? 'approved' : v.status === 'rejected' ? 'rejected' : 'pending';
    const pushGender = (type: string, side: string, fileUrl: string | null) => {
      if (!fileUrl) return;
      if (documents.some((d) => (d.role ?? 'captain') === role && d.type === type && d.side === side)) return;
      genderDocRows.push({
        id: `gv-${v.id}-${type}-${side}`,
        user_id: v.user_id,
        role,
        type,
        side,
        file_url: fileUrl,
        status,
        reject_reason: v.reject_reason,
        expires_at: null,
        created_at: v.created_at,
        number: null,
        fromGender: true,
      });
    };
    pushGender('national_id', 'front', v.id_front_path);
    pushGender('national_id', 'back', v.id_back_path);
    pushGender('selfie', 'single', v.selfie_path);
  }

  const allDocs: DocumentRow[] = [...documents, ...genderDocRows];

  // Docs shared by several roles (selfie, national ID) count once for the whole
  // account. Rejected docs do not satisfy a requirement for any role.
  const globalDocByKey = new Map<string, DocumentRow>();
  for (const doc of allDocs) {
    if (doc.status !== 'approved' && doc.status !== 'pending') continue;
    const key = docKey(doc);
    if (!globalDocByKey.has(key)) globalDocByKey.set(key, doc);
  }

  return roles
    .filter((r) => r.status === 'approved' || r.status === 'pending')
    .map((roleAssignment) => {
      const role = roleAssignment.role;
      const roleDocs = allDocs.filter((d) => (d.role ?? 'captain') === role);
      const roleRequired = requiredDocuments.filter((r) => r.role === role && r.required);
      const missing = roleRequired.filter((r) => !globalDocByKey.has(docKeyOf(r.doc_kind, r.side)));
      // Required docs already uploaded under another role: not asked again.
      const sharedSatisfied = roleRequired
        .map((r) => ({ req: r, doc: globalDocByKey.get(docKeyOf(r.doc_kind, r.side)) }))
        .filter(
          (item): item is SharedSatisfiedDoc =>
            Boolean(item.doc) &&
            (item.doc as DocumentRow).role !== role &&
            (item.doc as DocumentRow).role != null &&
            !roleDocs.some((d) => docKey(d) === docKeyOf(item.req.doc_kind, item.req.side)),
        );
      return { role, status: roleAssignment.status, roleDocs, sharedSatisfied, missing };
    });
};

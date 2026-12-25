import '../../auth/domain/entities/app_user.dart';
import 'entities/captain_document.dart';

/// One paper the platform can ask for, as the whole matrix sees it.
///
/// The documents screen used to answer one question: what does *this role* still
/// need? His words redesigned it into a different one — show every paper, and
/// beside each one the roles that need it, so a person can see what unlocking
/// another role would cost him. That shape only works if the roles come from
/// `role_required_documents` and each paper appears once, however many roles and
/// vehicle classes ask for it.
///
/// Nothing here decides words: it decides facts. The screen turns [roles] and
/// [sharedByEveryRole] into the sentence, so the sentence cannot outlive the
/// data that produced it.
class MatrixPaper {
  const MatrixPaper({
    required this.kind,
    required this.side,
    required this.status,
    required this.roles,
    required this.optionalIn,
    required this.group,
    required this.order,
    required this.sharedByEveryRole,
  });

  final DocumentKind kind;
  final DocumentSide side;
  final DocumentStatus status;

  /// The roles that require this paper, in the order the caller listed them.
  final List<UserRole> roles;

  /// The roles that merely offer it. A paper required by one role and optional
  /// by another is required, and the screen may say both.
  final List<UserRole> optionalIn;

  final MatrixGroup group;

  /// The smallest `sort_order` of the rows behind this paper, so the list reads
  /// in the platform's own order rather than alphabetically.
  final int order;

  String get key => '${kind.apiValue}:${side.name}';

  /// True when every role that has any papers at all requires this one: the
  /// licence between two driving roles is shared by some, the national ID by
  /// all. Derived, never written down — a hardcoded «مشترك في كل الأدوار» turns
  /// into a lie the first time the operator adds a role in the panel.
  final bool sharedByEveryRole;
}

/// Where a paper sits for this person, in the order the screen reads.
enum MatrixGroup {
  /// Required by a role he holds and not uploaded yet: the first thing he sees.
  mustUpload,

  /// Already approved, or waiting for review.
  haveIt,

  /// Only a role he does not hold needs it: what a new role would cost.
  otherRole,
}

/// One `role_required_documents` row, as the matrix needs it.
class MatrixRow {
  const MatrixRow({
    required this.role,
    required this.kind,
    required this.side,
    required this.required,
    required this.sortOrder,
  });

  final UserRole role;
  final DocumentKind kind;
  final DocumentSide side;
  final bool required;
  final int sortOrder;
}

/// Collapses every role's requirements into one row per (paper, side).
///
/// [heldRoles] decides what he must upload now; the roles on each paper decide
/// what the sentence beside it says. [documents] is every document row the
/// account has, from any role — a shared paper approved under one role is
/// approved, and the matrix must not ask for it again.
List<MatrixPaper> buildDocumentMatrix({
  required List<MatrixRow> rows,
  required List<RoleDocumentRow> documents,
  required List<UserRole> heldRoles,
}) {
  final Map<String, List<MatrixRow>> grouped = <String, List<MatrixRow>>{};
  for (final MatrixRow row in rows) {
    grouped.putIfAbsent('${row.kind.apiValue}:${row.side.name}', () => <MatrixRow>[]).add(row);
  }

  final Set<UserRole> withPapers = <UserRole>{
    for (final MatrixRow row in rows) row.role,
  };
  final List<MatrixPaper> papers = <MatrixPaper>[];
  grouped.forEach((String key, List<MatrixRow> group) {
    final DocumentKind kind = group.first.kind;
    final DocumentSide side = group.first.side;

    final List<UserRole> requiredIn = <UserRole>[];
    final List<UserRole> optionalIn = <UserRole>[];
    int order = group.first.sortOrder;
    for (final MatrixRow row in group) {
      final List<UserRole> into = row.required ? requiredIn : optionalIn;
      if (!into.contains(row.role)) into.add(row.role);
      if (row.sortOrder < order) order = row.sortOrder;
    }
    // A role that requires the paper is not also listed as offering it.
    optionalIn.removeWhere(requiredIn.contains);

    final DocumentStatus status = _statusOf(kind, side, requiredIn, documents);
    final bool owedByHeldRole = requiredIn.any(heldRoles.contains);

    final MatrixGroup group_;
    if (status == DocumentStatus.approved || status == DocumentStatus.pending) {
      group_ = MatrixGroup.haveIt;
    } else if (owedByHeldRole) {
      group_ = MatrixGroup.mustUpload;
    } else {
      group_ = MatrixGroup.otherRole;
    }

    papers.add(MatrixPaper(
      kind: kind,
      side: side,
      status: status,
      roles: requiredIn,
      optionalIn: optionalIn,
      group: group_,
      order: order,
      sharedByEveryRole: withPapers.length > 1 && requiredIn.length == withPapers.length,
    ));
  });

  papers.sort((MatrixPaper a, MatrixPaper b) {
    final int byGroup = a.group.index.compareTo(b.group.index);
    if (byGroup != 0) return byGroup;
    final int byOrder = a.order.compareTo(b.order);
    if (byOrder != 0) return byOrder;
    return a.key.compareTo(b.key);
  });
  return papers;
}

/// The best status the account holds for this paper: approved wins, then
/// pending, then rejected, then missing. A row from a role that requires the
/// paper counts; so does a shared paper from any role.
DocumentStatus _statusOf(
  DocumentKind kind,
  DocumentSide side,
  List<UserRole> requiredIn,
  List<RoleDocumentRow> documents,
) {
  final List<RoleDocumentRow> matches = documents
      .where((RoleDocumentRow d) =>
          d.type == kind.apiValue &&
          d.side == side.name &&
          (kind.isSharedAcrossRoles || requiredIn.any((UserRole r) => r.apiValue == d.effectiveRole)))
      .toList();
  for (final DocumentStatus status in <DocumentStatus>[
    DocumentStatus.approved,
    DocumentStatus.pending,
    DocumentStatus.rejected,
  ]) {
    if (matches.any((RoleDocumentRow d) => d.status == status)) return status;
  }
  return DocumentStatus.missing;
}

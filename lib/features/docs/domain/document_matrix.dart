import 'dart:math';

import '../../../core/l10n/app_localizations.dart';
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
    this.fileUrl,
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

  /// The paper's name in his language: the kind, and which side of it when it
  /// has two. Both come from the ARB, through the caller's localizations.
  String titleOf(AppLocalizations l10n) => side == DocumentSide.single
      ? l10n.t(kind.labelKey)
      : '${l10n.t(kind.labelKey)} — ${l10n.t('docSide_${side.name}')}';

  /// True when every role that has any papers at all requires this one: the
  /// licence between two driving roles is shared by some, the national ID by
  /// all. Derived, never written down — a hardcoded «مشترك في كل الأدوار» turns
  /// into a lie the first time the operator adds a role in the panel.
  final bool sharedByEveryRole;

  /// The uploaded image, when the account has one: the screen shows the paper
  /// itself, not only a tick that says it exists.
  final String? fileUrl;
}

/// Where a paper sits for this person, in the order the screen reads.
enum MatrixGroup {
  /// Required by a role he holds and not uploaded yet: the first thing he sees.
  mustUpload,

  /// Uploaded and waiting for the admin. It is not something he can do, so it
  /// is not in «ناقص ترفعه»: telling a person to upload a paper that is already
  /// in review is a screen lying about what it wants from him.
  pendingReview,

  /// Approved: done, and shown so «مرة واحدة» is something he can see.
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
    this.vehicleClass,
  });

  final UserRole role;
  final DocumentKind kind;
  final DocumentSide side;
  final bool required;
  final int sortOrder;

  /// `role_required_documents.vehicle_class`: the class of vehicle this row
  /// applies to, or null for every class of the role. A truck owes a commercial
  /// register and a licence grade; a private car owes neither, and the screen
  /// asked both of them for it until it read this column.
  final String? vehicleClass;
}

/// The classes a captain's rows are read for when his profile names none.
///
/// The same four `role_docs_complete` falls back to: a captain who has not said
/// what he drives owes the light set, not every paper on the platform.
const Set<String> kLightVehicleClasses = <String>{
  'private',
  'scooter',
  'tricycle',
  'van',
};

/// The classes a captain's requirement rows are read for.
///
/// **Mirrors `role_docs_complete`**, which is what actually stops a captain
/// working: his own class when the profile names one, the light set when it does
/// not. A screen that reads a different set from the gate tells a man he is
/// finished while the gate refuses him, or asks him for a paper the gate never
/// wanted.
Set<String> vehicleClassesFor(UserRole role, String? profileClass) {
  if (role != UserRole.captain) return const <String>{};
  final String cls = (profileClass ?? '').trim();
  if (cls.isEmpty) return kLightVehicleClasses;
  return <String>{cls};
}

/// Drops the rows that belong to a class he does not ride.
///
/// A row with no class applies to every class — that is the table's own rule,
/// and `role_docs_complete` reads it the same way. Only captain rows carry a
/// class; every other role's rows are class-less and pass through.
List<MatrixRow> rowsForVehicleClass(List<MatrixRow> rows, String? profileClass) {
  final Set<String> classes = vehicleClassesFor(UserRole.captain, profileClass);
  return <MatrixRow>[
    for (final MatrixRow row in rows)
      if (row.vehicleClass == null ||
          row.vehicleClass!.trim().isEmpty ||
          row.role != UserRole.captain ||
          classes.contains(row.vehicleClass!.trim()))
        row,
  ];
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

    final RoleDocumentRow? best = _bestDoc(kind, side, requiredIn, documents);
    final DocumentStatus status = best?.status ?? DocumentStatus.missing;
    final bool owedByHeldRole = requiredIn.any(heldRoles.contains);

    final MatrixGroup group_;
    if (status == DocumentStatus.approved) {
      group_ = MatrixGroup.haveIt;
    } else if (status == DocumentStatus.pending) {
      group_ = MatrixGroup.pendingReview;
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
      fileUrl: best?.fileUrl,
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

/// The row that speaks for this paper: approved wins, then pending, then
/// rejected. A row from a role that requires the paper counts; so does a shared
/// paper from any role.
RoleDocumentRow? _bestDoc(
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
    final RoleDocumentRow? hit =
        matches.where((RoleDocumentRow d) => d.status == status).firstOrNull;
    if (hit != null) return hit;
  }
  return null;
}

/// The numbers the invitation card and the bottom action show.
///
/// Counted from the same list the screen renders, in the same groups, so the
/// number on the button and the number of rows above it cannot disagree — two
/// different counts for one thing is how a person stops trusting a screen.
class MatrixSummary {
  const MatrixSummary({
    required this.missing,
    required this.pending,
    required this.approved,
    required this.closedRoles,
  });

  final int missing;
  final int pending;
  final int approved;

  /// Roles that have papers the account does not hold: what unlocking would add.
  final int closedRoles;

  static MatrixSummary of(List<MatrixPaper> papers, List<UserRole> heldRoles) {
    int missing = 0, pending = 0, approved = 0;
    final Set<UserRole> closed = <UserRole>{};
    for (final MatrixPaper paper in papers) {
      switch (paper.group) {
        case MatrixGroup.mustUpload:
          missing++;
        case MatrixGroup.pendingReview:
          pending++;
        case MatrixGroup.haveIt:
          approved++;
        case MatrixGroup.otherRole:
          // Both lists count: a paper can be required by one role and merely offered
    // by another, and «لو فعّلت دور تاني» is about the roles, not the papers.
    closed.addAll(<UserRole>[
      ...paper.roles,
      ...paper.optionalIn,
    ].where((UserRole r) => !heldRoles.contains(r)));
      }
    }
    return MatrixSummary(
      missing: missing,
      pending: pending,
      approved: approved,
      closedRoles: closed.length,
    );
  }
}

/// One entry per paper: the sides of a kind together, in the order given.
List<List<MatrixPaper>> mergePaperSides(List<MatrixPaper> papers) {
  final Map<String, List<MatrixPaper>> byKind = <String, List<MatrixPaper>>{};
  for (final MatrixPaper paper in papers) {
    byKind.putIfAbsent(paper.kind.apiValue, () => <MatrixPaper>[]).add(paper);
  }
  final List<List<MatrixPaper>> merged = byKind.values.toList();
  // A paper's group is the group of the merged paper, not of the side that
  // happened to come first: a licence whose front is under review and whose back
  // is missing belongs in «قيد المراجعة», and it must not be left sitting among
  // the missing papers and split that group in two.
  merged.sort((List<MatrixPaper> a, List<MatrixPaper> b) {
    final int byGroup = groupOfSides(a).index.compareTo(groupOfSides(b).index);
    if (byGroup != 0) return byGroup;
    final int aOrder = a.map((MatrixPaper p) => p.order).reduce(min);
    final int bOrder = b.map((MatrixPaper p) => p.order).reduce(min);
    if (aOrder != bOrder) return aOrder.compareTo(bOrder);
    return a.first.key.compareTo(b.first.key);
  });
  return merged;
}

/// Where a paper with both its sides sits. Under review comes before missing:
/// a person is never asked to upload what he has already handed in.
MatrixGroup groupOfSides(List<MatrixPaper> sides) {
  if (sides.every((MatrixPaper s) => s.status == DocumentStatus.approved)) {
    return MatrixGroup.haveIt;
  }
  if (sides.any((MatrixPaper s) => s.status == DocumentStatus.pending)) {
    return MatrixGroup.pendingReview;
  }
  return sides
      .map((MatrixPaper s) => s.group)
      .reduce((MatrixGroup a, MatrixGroup b) => a.index <= b.index ? a : b);
}

/// How many papers he still has to upload — counted per paper, not per side, so
/// the button and the group above it say the same number.
/// How many papers [role] still owes: what the screen's button counts.
///
/// **Scoped to the role, and derived from [roleProgress].** It used to count the
/// whole matrix, so a rider whose own papers were all approved still saw
/// «ارفع الناقص (2)» for papers another role wanted — the page said «3 من 3
/// معتمد» above a button asking for two more. One count, one function, and the
/// same one the strip and the role card paint from.
int missingPaperCount(List<MatrixPaper> papers, UserRole role) =>
    roleProgressOf(papers, role)?.missing ?? 0;

/// One role's progress, or null when the role has no papers at all.
RoleProgress? roleProgressOf(List<MatrixPaper> papers, UserRole role) {
  for (final RoleProgress progress in roleProgress(papers, <UserRole>[role])) {
    if (progress.role == role) return progress;
  }
  return null;
}

/// How many roles the account does not hold would gain papers from uploading
/// what is listed: what «لو فعّلت دور تاني» would open.
int heldRolesClosed(List<MatrixPaper> papers, List<UserRole> heldRoles) {
  final Set<UserRole> closed = <UserRole>{};
  for (final MatrixPaper paper in papers) {
    if (groupOfSides(<MatrixPaper>[paper]) != MatrixGroup.otherRole) continue;
    // Both lists count: a paper can be required by one role and merely offered
    // by another, and «لو فعّلت دور تاني» is about the roles, not the papers.
    closed.addAll(<UserRole>[...paper.roles, ...paper.optionalIn]
        .where((UserRole r) => !heldRoles.contains(r)));
  }
  return closed.length;
}

/// One role's progress, counted per **side** — the same rows the role card
/// lists, so the card's «6 من 10 معتمدة», the card above it and the sticky
/// button cannot print three answers to one question.
///
/// It used to count per merged paper while the role card counted sides: the same
/// captain read «4 معتمد» at the top and «6 من 10 معتمدة» at the bottom of one
/// screen, and a button said «كمّل الناقص (1)» over two upload rows.
class RoleProgress {
  const RoleProgress({
    required this.role,
    required this.approved,
    required this.pending,
    required this.missing,
    required this.uploads,
    required this.agreements,
    required this.total,
  });

  final UserRole role;
  final int approved;
  final int pending;

  /// Everything still owed: [uploads] + [agreements]. One number for one
  /// question — how much is left.
  final int missing;

  /// What it takes to close it. A paper is photographed; a declaration is read
  /// and agreed to, and nothing is uploaded. The screen said «ارفع» over both,
  /// and a cook went looking for two files when only one of them is a file.
  final int uploads;
  final int agreements;

  final int total;

  /// True when the role asks for nothing: the screen says so in words instead
  /// of printing «0 معتمد · 0 ناقص», which reads as a failure.
  bool get asksForNothing => total == 0;

  bool get complete => total > 0 && approved == total;
}

/// «تقدّمك في كل دور»: every role that has papers, with its counts per side.
List<RoleProgress> roleProgress(List<MatrixPaper> papers, List<UserRole> heldRoles) {
  final Map<UserRole, List<MatrixPaper>> byRole = <UserRole, List<MatrixPaper>>{};
  for (final MatrixPaper paper in papers) {
    // A role that requires the paper owes it; a role that merely offers it is
    // not counted as owing it, or a rider reads «ناقص» for a selfie nobody asks
    // him for.
    for (final UserRole role in <UserRole>{...paper.roles, ...paper.optionalIn}) {
      byRole.putIfAbsent(role, () => <MatrixPaper>[]).add(paper);
    }
  }
  final List<RoleProgress> out = <RoleProgress>[];
  for (final UserRole role in UserRole.values) {
    final List<MatrixPaper> all = byRole[role] ?? const <MatrixPaper>[];
    if (all.isEmpty) continue;
    final List<MatrixPaper> owed = all.where((MatrixPaper p) => p.roles.contains(role)).toList();
    int approved = 0, pending = 0, uploads = 0, agreements = 0;
    for (final MatrixPaper paper in owed) {
      switch (paper.group) {
        case MatrixGroup.haveIt:
          approved++;
        case MatrixGroup.pendingReview:
          pending++;
        case MatrixGroup.mustUpload:
        case MatrixGroup.otherRole:
          if (paper.kind == DocumentKind.foodSafetyDeclaration) {
            agreements++;
          } else {
            uploads++;
          }
      }
    }
    out.add(RoleProgress(
      role: role,
      approved: approved,
      pending: pending,
      missing: uploads + agreements,
      uploads: uploads,
      agreements: agreements,
      total: owed.length,
    ));
  }
  return out;
}

/// The papers **only** roles he does not hold ask for: what activating another
/// role would cost him.
///
/// A paper his own role also asks for is his own list, not this one. The screen
/// used to put every paper in one section, so a captain's page listed a cook's
/// health certificate under «مطلوب كمان لـ» — with the role name missing and a
/// count that belonged to another question.
List<MatrixPaper> papersForRolesNotHeld(
        List<MatrixPaper> papers, List<UserRole> heldRoles) =>
    <MatrixPaper>[
      for (final MatrixPaper paper in papers)
        if (paper.roles.isNotEmpty &&
            paper.roles.every((UserRole role) => !heldRoles.contains(role)))
          paper,
    ];

/// The roles a group of papers would open, named rather than counted.
List<UserRole> rolesOfPapers(List<MatrixPaper> papers) {
  final Set<UserRole> roles = <UserRole>{};
  for (final MatrixPaper paper in papers) {
    roles.addAll(paper.roles);
  }
  return <UserRole>[for (final UserRole role in UserRole.values) if (roles.contains(role)) role];
}

/// «ابدأ من هنا»: the one paper that would open the most roles he does not
/// hold, and that he can actually hand in.
///
/// Only a paper that is still missing counts. The card used to pick whatever was
/// not approved, so a paper already under review sat there with an «ارفع» button
/// over it — an invitation to upload a file the admin was reading.
List<MatrixPaper>? bestUnlock(List<MatrixPaper> papers, List<UserRole> heldRoles) {
  List<MatrixPaper>? best;
  int bestCount = 0;
  for (final List<MatrixPaper> sides in mergePaperSides(papers)) {
    final bool handable = sides.any((MatrixPaper s) =>
        s.status == DocumentStatus.missing || s.status == DocumentStatus.rejected);
    if (!handable) continue;
    final int opens =
        sides.first.roles.where((UserRole r) => !heldRoles.contains(r)).length;
    if (opens > bestCount) {
      bestCount = opens;
      best = sides;
    }
  }
  return bestCount > 0 ? best : null;
}

/// The roles a paper would open, in the order they are listed.
List<UserRole> rolesOpenedBy(MatrixPaper paper, List<UserRole> heldRoles) =>
    paper.roles.where((UserRole r) => !heldRoles.contains(r)).toList();

/// The roles this paper would **finish**: every other paper they ask for is
/// already approved.
///
/// «يفتح تاجر في نفس الوقت» was printed over a shop's commercial register while
/// the shop still owed its tax card — a card promising an unlock that the upload
/// does not deliver. Only a role one paper away from done is named here.
List<UserRole> rolesCompletedBy(
  List<MatrixPaper> papers,
  List<MatrixPaper> sides,
  List<UserRole> heldRoles,
) {
  final String kind = sides.first.kind.apiValue;
  final List<UserRole> out = <UserRole>[];
  for (final UserRole role in rolesOpenedBy(sides.first, heldRoles)) {
    final bool waitingOnSomethingElse = papers.any((MatrixPaper paper) =>
        paper.kind.apiValue != kind &&
        paper.roles.contains(role) &&
        paper.status != DocumentStatus.approved);
    if (!waitingOnSomethingElse) out.add(role);
  }
  return out;
}

/// Roles he does not hold whose papers are already complete: he can activate
/// them today. A lock is for a role he cannot have; this is the opposite, and
/// the screen must not paint it as a lock.
int readyToActivateCount(List<MatrixPaper> papers, List<UserRole> heldRoles) =>
    roleProgress(papers, heldRoles)
        .where((RoleProgress p) => !heldRoles.contains(p.role) && p.complete)
        .length;

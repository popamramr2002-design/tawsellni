import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/docs/domain/document_matrix.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';

RoleDocumentRow _doc(String type, String side, String role, DocumentStatus status) =>
    RoleDocumentRow(type: type, side: side, role: role, status: status);

MatrixRow _req(UserRole role, DocumentKind kind, DocumentSide side, int order,
        {bool required = true}) =>
    MatrixRow(role: role, kind: kind, side: side, required: required, sortOrder: order);

void main() {
  group('the document matrix', () {
    test('one row per paper, however many classes and roles ask for it', () {
      final List<MatrixPaper> papers = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.captain],
        rows: <MatrixRow>[
          // Two vehicle classes, the same eight papers each.
          for (int i = 0; i < 2; i++) ...<MatrixRow>[
            _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.front, 3),
            _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.back, 4),
            _req(UserRole.captain, DocumentKind.nationalId, DocumentSide.front, 5),
          ],
        ],
        documents: const <RoleDocumentRow>[],
      );
      expect(papers.where((MatrixPaper p) => p.kind == DocumentKind.drivingLicense).length, 2,
          reason: 'front and back, not four rows');
      final MatrixPaper front = papers.firstWhere((MatrixPaper p) =>
          p.kind == DocumentKind.drivingLicense && p.side == DocumentSide.front);
      expect(front.roles, <UserRole>[UserRole.captain]);
      expect(front.group, MatrixGroup.mustUpload);
    });

    test('the licence is shared by the roles that drive, and the ID by every role', () {
      final List<MatrixPaper> papers = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.captain],
        rows: <MatrixRow>[
          _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.front, 3),
          _req(UserRole.deliveryAgent, DocumentKind.drivingLicense, DocumentSide.front, 3),
          _req(UserRole.captain, DocumentKind.nationalId, DocumentSide.front, 5),
          _req(UserRole.deliveryAgent, DocumentKind.nationalId, DocumentSide.front, 5),
          _req(UserRole.cook, DocumentKind.nationalId, DocumentSide.front, 1),
          _req(UserRole.cook, DocumentKind.healthCertificate, DocumentSide.single, 3,
              required: false),
        ],
        documents: const <RoleDocumentRow>[],
      );
      final MatrixPaper licence = papers.firstWhere((MatrixPaper p) =>
          p.kind == DocumentKind.drivingLicense && p.side == DocumentSide.front);
      expect(licence.roles, <UserRole>[UserRole.captain, UserRole.deliveryAgent]);
      expect(licence.sharedByEveryRole, isFalse,
          reason: 'the cook has papers and does not need a licence');

      final MatrixPaper id = papers.firstWhere((MatrixPaper p) =>
          p.kind == DocumentKind.nationalId && p.side == DocumentSide.front);
      expect(id.roles.length, 3);
      expect(id.sharedByEveryRole, isTrue);
    });

    test('an approved licence counts for the other driving role, and the list reads in order', () {
      final List<MatrixPaper> papers = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.captain, UserRole.deliveryAgent],
        rows: <MatrixRow>[
          _req(UserRole.captain, DocumentKind.nationalId, DocumentSide.front, 5),
          _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.front, 3),
          _req(UserRole.deliveryAgent, DocumentKind.drivingLicense, DocumentSide.front, 3),
          _req(UserRole.cook, DocumentKind.healthCertificate, DocumentSide.single, 9),
        ],
        documents: <RoleDocumentRow>[
          _doc('driving_license', 'front', 'captain', DocumentStatus.approved),
        ],
      );
      final MatrixPaper licence = papers.firstWhere((MatrixPaper p) =>
          p.kind == DocumentKind.drivingLicense && p.side == DocumentSide.front);
      expect(licence.status, DocumentStatus.approved);
      expect(licence.group, MatrixGroup.haveIt);

      // Required and not uploaded first, then what he has, then other roles.
      expect(papers.first.group, MatrixGroup.mustUpload);
      expect(papers.first.kind, DocumentKind.nationalId);
      expect(papers.last.group, MatrixGroup.otherRole);
      expect(papers.last.kind, DocumentKind.healthCertificate);
    });

    test('a paper only another role needs is not asked of him', () {
      final List<MatrixPaper> papers = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.rider],
        rows: <MatrixRow>[
          _req(UserRole.rider, DocumentKind.selfie, DocumentSide.single, 1),
          _req(UserRole.cook, DocumentKind.healthCertificate, DocumentSide.single, 3),
        ],
        documents: const <RoleDocumentRow>[],
      );
      final MatrixPaper health = papers
          .firstWhere((MatrixPaper p) => p.kind == DocumentKind.healthCertificate);
      expect(health.group, MatrixGroup.otherRole);
      expect(health.roles, <UserRole>[UserRole.cook]);
    });
  });

  group('progress and the start-here paper', () {
    test('progress counts papers per role, and the current role is not special', () {
      final List<MatrixPaper> papers = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.captain, UserRole.deliveryAgent],
        rows: <MatrixRow>[
          _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.front, 3),
          _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.back, 4),
          _req(UserRole.captain, DocumentKind.vehiclePhoto, DocumentSide.single, 8),
          _req(UserRole.deliveryAgent, DocumentKind.drivingLicense, DocumentSide.front, 3),
          _req(UserRole.deliveryAgent, DocumentKind.drivingLicense, DocumentSide.back, 4),
        ],
        documents: <RoleDocumentRow>[
          _doc('driving_license', 'front', 'captain', DocumentStatus.approved),
          _doc('driving_license', 'back', 'captain', DocumentStatus.pending),
        ],
      );
      final List<RoleProgress> progress = roleProgress(papers, <UserRole>[UserRole.captain]);
      final RoleProgress captain =
          progress.firstWhere((RoleProgress p) => p.role == UserRole.captain);
      // Two papers: the licence (one, both sides) and the vehicle photo.
      expect(captain.total, 2);
      expect(captain.approved, 0);
      expect(captain.pending, 1, reason: 'the licence has a side under review');
      expect(captain.missing, 1);
      expect(captain.complete, isFalse);
      final RoleProgress rider =
          progress.firstWhere((RoleProgress p) => p.role == UserRole.deliveryAgent);
      expect(rider.total, 1, reason: 'the same licence, counted once');
    });

    test('the start-here paper is the one that opens the most roles he lacks', () {
      final List<MatrixPaper> papers = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.rider],
        rows: <MatrixRow>[
          _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.front, 3),
          _req(UserRole.deliveryAgent, DocumentKind.drivingLicense, DocumentSide.front, 3),
          _req(UserRole.captain, DocumentKind.vehiclePhoto, DocumentSide.single, 8),
        ],
        documents: const <RoleDocumentRow>[],
      );
      final List<MatrixPaper>? best = bestUnlock(papers, <UserRole>[UserRole.rider]);
      expect(best, isNotNull);
      expect(best!.first.kind, DocumentKind.drivingLicense,
          reason: 'opens both كابتن and مندوب, the vehicle photo opens one');
      expect(rolesOpenedBy(best.first, <UserRole>[UserRole.rider]).length, 2);

      // Nothing to start from when every paper is already his.
      final List<MatrixPaper> none = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.captain],
        rows: <MatrixRow>[
          _req(UserRole.captain, DocumentKind.selfie, DocumentSide.single, 1),
        ],
        documents: const <RoleDocumentRow>[],
      );
      expect(bestUnlock(none, <UserRole>[UserRole.captain]), isNull);
    });
  });

  test('a paper sits in its merged group, and does not split a group in two', () {
    final List<MatrixPaper> papers = buildDocumentMatrix(
      heldRoles: <UserRole>[UserRole.captain],
      rows: <MatrixRow>[
        _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.front, 3),
        _req(UserRole.captain, DocumentKind.drivingLicense, DocumentSide.back, 4),
        _req(UserRole.captain, DocumentKind.vehicleLicense, DocumentSide.front, 5),
        _req(UserRole.captain, DocumentKind.vehicleLicense, DocumentSide.back, 6),
        _req(UserRole.captain, DocumentKind.vehiclePhoto, DocumentSide.single, 8),
      ],
      documents: <RoleDocumentRow>[
        _doc('vehicle_license', 'front', 'captain', DocumentStatus.pending),
      ],
    );
    final List<List<MatrixPaper>> merged = mergePaperSides(papers);
    final List<MatrixGroup> groups = merged.map(groupOfSides).toList();
    // missing, missing, then review: never missing, review, missing.
    expect(groups, <MatrixGroup>[
      MatrixGroup.mustUpload,
      MatrixGroup.mustUpload,
      MatrixGroup.pendingReview,
    ]);
    expect(merged.map((List<MatrixPaper> m) => m.first.kind).toList(), <DocumentKind>[
      DocumentKind.drivingLicense,
      DocumentKind.vehiclePhoto,
      DocumentKind.vehicleLicense,
    ]);
  });
}

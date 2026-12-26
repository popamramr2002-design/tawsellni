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
    test('progress counts one unit per row the role card lists: a side, not a paper', () {
      // The screen printed two answers for one role — «4 معتمد» in the card at
      // the top and «6 من 10 معتمدة» on the card below — because this counted
      // merged papers while the role card counted sides. It counts sides now.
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
      // Three rows: the licence's two sides and the vehicle photo.
      expect(captain.total, 3);
      expect(captain.approved, 1);
      expect(captain.pending, 1, reason: 'the licence back is under review');
      expect(captain.missing, 1, reason: 'the vehicle photo is still his to upload');
      expect(captain.complete, isFalse);
      final RoleProgress courier =
          progress.firstWhere((RoleProgress p) => p.role == UserRole.deliveryAgent);
      // The same licence, counted for the courier too, and its approved front
      // counts there: a shared paper is approved for every role that asks.
      expect(courier.total, 2);
      expect(courier.approved, 1);
      expect(courier.pending, 1);
    });

    test('a role that asks for nothing is not a role he has failed', () {
      final List<MatrixPaper> papers = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.rider],
        rows: <MatrixRow>[
          MatrixRow(
            role: UserRole.rider,
            kind: DocumentKind.selfie,
            side: DocumentSide.single,
            required: false,
            sortOrder: 1,
          ),
        ],
        documents: const <RoleDocumentRow>[],
      );
      final RoleProgress rider = roleProgress(papers, <UserRole>[UserRole.rider]).single;
      expect(rider.total, 0);
      expect(rider.asksForNothing, isTrue);
      expect(rider.complete, isFalse, reason: 'nothing owed is not «finished»');
    });

    test('the papers of another role are the ones no role he holds asks for', () {
      final List<MatrixPaper> papers = buildDocumentMatrix(
        heldRoles: <UserRole>[UserRole.captain],
        rows: <MatrixRow>[
          _req(UserRole.captain, DocumentKind.vehicleLicense, DocumentSide.front, 1),
          _req(UserRole.cook, DocumentKind.healthCertificate, DocumentSide.single, 3),
          _req(UserRole.merchant, DocumentKind.commercialLicense, DocumentSide.single, 1),
          _req(UserRole.merchant, DocumentKind.taxCard, DocumentSide.single, 2),
        ],
        documents: const <RoleDocumentRow>[],
      );
      final List<DocumentKind> forOthers = papersForRolesNotHeld(papers, <UserRole>[UserRole.captain])
          .map((MatrixPaper p) => p.kind)
          .toList();
      // Sorted the way the list is: the shop's two papers by their order, then
      // the cook's.
      expect(forOthers, <DocumentKind>[
        DocumentKind.commercialLicense,
        DocumentKind.taxCard,
        DocumentKind.healthCertificate,
      ]);
    });

    test('a paper of a class he does not ride is not his paper', () {
      // `role_required_documents` is keyed by vehicle class. A private car does
      // not owe a commercial register or a licence grade; a truck does. Reading
      // the table without the class is how a captain on a private car was asked
      // for both, and told the register was «مشترك بين تاجر وكابتن».
      const List<MatrixRow> rows = <MatrixRow>[
        MatrixRow(
            role: UserRole.captain,
            kind: DocumentKind.drivingLicense,
            side: DocumentSide.front,
            required: true,
            sortOrder: 3),
        MatrixRow(
            role: UserRole.captain,
            kind: DocumentKind.commercialLicense,
            side: DocumentSide.single,
            required: true,
            sortOrder: 20,
            vehicleClass: 'truck'),
        MatrixRow(
            role: UserRole.captain,
            kind: DocumentKind.licenseGrade,
            side: DocumentSide.single,
            required: true,
            sortOrder: 21,
            vehicleClass: 'truck'),
        MatrixRow(
            role: UserRole.cook,
            kind: DocumentKind.healthCertificate,
            side: DocumentSide.single,
            required: true,
            sortOrder: 3),
      ];
      List<DocumentKind> kinds(String? profileClass) => rowsForVehicleClass(rows, profileClass)
          .map((MatrixRow r) => r.kind)
          .toList();
      expect(kinds('private'), <DocumentKind>[
        DocumentKind.drivingLicense,
        DocumentKind.healthCertificate,
      ]);
      expect(kinds(null), <DocumentKind>[
        DocumentKind.drivingLicense,
        DocumentKind.healthCertificate,
      ], reason: 'no class on the profile reads the light set, as the gate does');
      expect(kinds('truck'), <DocumentKind>[
        DocumentKind.drivingLicense,
        DocumentKind.commercialLicense,
        DocumentKind.licenseGrade,
        DocumentKind.healthCertificate,
      ]);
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

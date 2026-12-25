import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/auth/presentation/role_activation_screen.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/document_matrix.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';

import 'golden_harness.dart';

/// The defect he photographed: a rider whose three papers are approved, and a
/// button at the foot asking him to upload two more.
///
/// The page said «3 من 3 معتمد» and «كل المطلوب معتمد», and the button counted
/// the whole matrix — including papers only a captain owes. Two counts, one
/// screen. This test is the picture of the fix: the three counts on the page and
/// the button now come from `roleProgressOf(papers, role)`.
const AppUser _rider = AppUser(
  id: 'doc-user',
  phone: '201000000011',
  name: 'كريم',
  role: UserRole.rider,
  roles: <UserRole>[UserRole.rider],
  roleSelected: true,
);

class _RiderDocs extends DocumentsRepository {
  _RiderDocs() : super(client: null, demo: true, userId: 'doc-user');

  @override
  Future<List<MatrixPaper>> documentMatrix(List<UserRole> heldRoles) async =>
      <MatrixPaper>[
        // His own three, approved.
        for (final (DocumentKind kind, DocumentSide side, String key) paper in <(DocumentKind, DocumentSide, String)>[
          (DocumentKind.selfie, DocumentSide.single, 'selfie'),
          (DocumentKind.nationalId, DocumentSide.front, 'id-front'),
          (DocumentKind.nationalId, DocumentSide.back, 'id-back'),
        ])
          MatrixPaper(
            kind: paper.$1,
            side: paper.$2,
            status: DocumentStatus.approved,
            roles: const <UserRole>[UserRole.rider],
            optionalIn: const <UserRole>[],
            group: MatrixGroup.haveIt,
            order: 1,
            sharedByEveryRole: true,
          ),
        // Two a captain owes and he does not.
        for (final (DocumentKind kind, DocumentSide side) paper in <(DocumentKind, DocumentSide)>[
          (DocumentKind.drivingLicense, DocumentSide.front),
          (DocumentKind.vehicleLicense, DocumentSide.front),
        ])
          MatrixPaper(
            kind: paper.$1,
            side: paper.$2,
            status: DocumentStatus.missing,
            roles: const <UserRole>[UserRole.captain],
            optionalIn: const <UserRole>[],
            group: MatrixGroup.mustUpload,
            order: 2,
            sharedByEveryRole: false,
          ),
      ];

  @override
  Future<RoleActivationState> roleActivation(UserRole role,
          {List<RoleDocumentSpec>? specs}) async =>
      RoleActivationState(
        role: role.apiValue,
        stage: RoleActivationStage.approved,
        roleStatus: 'approved',
        docs: <RoleRequiredDoc>[
          RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single, DocumentStatus.approved),
          RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front, DocumentStatus.approved),
          RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back, DocumentStatus.approved),
        ],
      );

  @override
  Future<DocumentSummary> summary() async => DocumentSummary.from(const <CaptainDocument>[]);

  @override
  Future<void> requestRoleActivation([UserRole role = UserRole.captain]) async {}
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('an approved rider is not asked for papers another role owes',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 900);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(_rider),
        documentsRepositoryProvider.overrideWithValue(_RiderDocs()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: goldenApp(const RoleActivationScreen(initialRole: UserRole.rider)),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    // The strip and the button are one answer: two approved, none missing. The
    // two papers a captain owes are listed, and they do not become this rider's
    // bill.
    expect(find.text('2 معتمد'), findsOneWidget);
    expect(find.text('0 ناقص ترفعه'), findsOneWidget);
    // …and the strip says whose numbers they are.
    expect(find.text('راكب'), findsWidgets);
    // And the button that used to contradict it — «ارفع الناقص (2)» for papers a
    // captain owes — is gone.
    expect(find.byKey(const ValueKey<String>('documents-upload-missing')), findsNothing);

    // The gate he asked for: one word, one number. The per-role progress card is
    // the one place several numbers belong, because each line names its own
    // role; everywhere else on the page a word carries a single number, and
    // «ناقص» printed as 0 above a heading saying 2 is exactly what this catches.
    final Finder progressCard = find.byKey(const ValueKey<String>('documents-progress-card'));
    final Set<Element> inCard = tester.elementList(
      find.descendant(of: progressCard, matching: find.byType(Text)),
    ).toSet();

    final Map<String, Set<int>> seen = <String, Set<int>>{};
    final RegExp pair = RegExp(r'(\d+)\s+(معتمد|ناقص ترفعه|أدوار تقدر تفعلها دلوقتي)');
    for (final Element element in tester.elementList(find.byType(Text))) {
      if (inCard.contains(element)) continue;
      final Text text = element.widget as Text;
      for (final RegExpMatch m in pair.allMatches(text.data ?? '')) {
        seen.putIfAbsent(m.group(2)!, () => <int>{}).add(int.parse(m.group(1)!));
      }
    }
    for (final MapEntry<String, Set<int>> entry in seen.entries) {
      expect(
        entry.value.length,
        1,
        reason: '«${entry.key}» appears with more than one number on this screen: '
            '${entry.value.join(', ')}',
      );
    }

    await expectLater(
      find.byType(RoleActivationScreen),
      matchesGoldenFile('baselines/documents_rider_consistent_390.png'),
    );
  });
}

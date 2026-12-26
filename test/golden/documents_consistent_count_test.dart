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

    // One answer, in the unit the role card counts: the rider's three papers,
    // all approved, and a role that asks for nothing said in words rather than
    // as «0 معتمد · 0 ناقص».
    expect(find.text('3 من 3 معتمدة'), findsOneWidget);
    expect(find.text('معتمدة'), findsWidgets);
    // The two papers a captain owes are listed as the captain's, under a heading
    // that names him — not counted into this rider's bill.
    expect(find.text('مستندات ناقصة لدور كابتن'), findsOneWidget);
    expect(find.text('مستندين ناقصين'), findsOneWidget);
    // …and the strip says whose numbers they are.
    expect(find.text('راكب'), findsWidgets);
    // And the button that used to contradict it — «ارفع الناقص (2)» for papers a
    // captain owes — is gone.
    expect(find.byKey(const ValueKey<String>('documents-upload-missing')), findsNothing);

    // The gate he asked for: one word, one number. The exception is per **line
    // that names its role**, not per card: a row may carry its own count only
    // when the role it belongs to is printed in the same row. Remove the role
    // name and this fails.
    final Map<String, Set<int>> seen = <String, Set<int>>{};
    // The vocabulary follows the words the screen prints: what is approved,
    // what is left, and the two actions that close it — a paper to upload and a
    // declaration to agree to. A count that names one action while the row under
    // it names another is exactly the defect this gate exists for.
    final RegExp pair = RegExp(
        r'(\d+)\s+(معتمد|ناقص|ترفعه|توافق عليه|أدوار تقدر تفعلها دلوقتي)');
    final RegExp number = RegExp(r'\d');
    final List<String> roleLabels = <String>[
      for (final UserRole role in UserRole.values) role.label,
    ];

    for (final Element element in tester.elementList(find.byType(Text))) {
      final Text text = element.widget as Text;
      final String data = text.data ?? '';
      if (!pair.hasMatch(data)) continue;
      // Walk up to the row this text sits in, and ask whether that row names a
      // role. A line that carries a number without a role is the defect.
      bool named = false;
      element.visitAncestorElements((Element ancestor) {
        final Iterable<Text> inRow = tester.widgetList<Text>(find.descendant(
            of: find.byElementPredicate((Element e) => e == ancestor),
            matching: find.byType(Text)));
        if (inRow.any((Text t) => roleLabels.contains((t.data ?? '').trim()))) {
          named = true;
          return false;
        }
        return true;
      });
      if (!named) {
        for (final RegExpMatch m in pair.allMatches(data)) {
          seen.putIfAbsent(m.group(2)!, () => <int>{}).add(int.parse(m.group(1)!));
        }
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

    // One name for the role, from the constant every screen reads.
    expect(find.text(UserRole.rider.label), findsWidgets);
    expect(find.textContaining('رائد'), findsNothing);

    await expectLater(
      find.byType(RoleActivationScreen),
      matchesGoldenFile('baselines/documents_rider_consistent_390.png'),
    );
  });
}

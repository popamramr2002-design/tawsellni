@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/auth/presentation/role_activation_screen.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';

import 'golden_harness.dart';

/// «مستنداتي» at 360x800, with a captain whose documents are approved.
///
/// This is the capture for the defect he sent: «فتح شاشة كابتن» used to sit
/// under a see-through app bar and read as clipped.
class _Docs extends DocumentsRepository {
  _Docs(this.state) : super(client: null, demo: true, userId: 'golden-docs');

  final RoleActivationState state;

  @override
  Future<RoleActivationState> roleActivation(UserRole role,
          {List<RoleDocumentSpec>? specs}) async =>
      state;

  @override
  Future<DocumentSummary> summary() async =>
      DocumentSummary.from(const <CaptainDocument>[]);

  @override
  Future<void> requestRoleActivation(
      [UserRole role = UserRole.captain]) async {}
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('documents — one role, approved, at 360x800',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    AppColors.setDark(false);
    const AppUser user = AppUser(
      id: 'golden-docs',
      phone: '201000000011',
      name: 'كريم',
      role: UserRole.captain,
      roles: <UserRole>[UserRole.rider, UserRole.captain],
      roleSelected: true,
    );
    final RoleActivationState captain = RoleActivationState(
      role: 'captain',
      stage: RoleActivationStage.approved,
      roleStatus: 'approved',
      docs: <RoleRequiredDoc>[
        const RoleRequiredDoc(
            DocumentKind.selfie, DocumentSide.single, DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front,
            DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back,
            DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.front,
            DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.vehicleLicense, DocumentSide.front,
            DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.vehiclePhoto, DocumentSide.single,
            DocumentStatus.approved),
      ],
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(user),
        documentsRepositoryProvider.overrideWithValue(_Docs(captain)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: RoleActivationScreen(initialRole: UserRole.captain),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(RoleActivationScreen),
      matchesGoldenFile('baselines/documents_screen_ar.png'),
    );
  });

  testWidgets('documents — activating a role she does not hold, at 360x800',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    AppColors.setDark(false);
    const AppUser user = AppUser(
      id: 'golden-docs',
      phone: '201000000011',
      name: 'كريم',
      role: UserRole.captain,
      roles: <UserRole>[UserRole.rider, UserRole.captain],
      roleSelected: true,
    );
    final RoleActivationState guardian = RoleActivationState(
      role: 'guardian',
      stage: RoleActivationStage.needsUpload,
      docs: <RoleRequiredDoc>[
        // Already approved while activating the captain role: counted, not
        // asked for again, and therefore not in this list at all.
        const RoleRequiredDoc(
          DocumentKind.selfie,
          DocumentSide.single,
          DocumentStatus.approved,
          fromRole: 'captain',
        ),
        const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front,
            DocumentStatus.missing),
        const RoleRequiredDoc(
            DocumentKind.nationalId, DocumentSide.back, DocumentStatus.rejected,
            rejectReason: 'الصورة غير واضحة'),
      ],
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(user),
        documentsRepositoryProvider.overrideWithValue(_Docs(guardian)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: RoleActivationScreen(initialRole: UserRole.guardian),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(RoleActivationScreen),
      matchesGoldenFile('baselines/documents_activate_ar.png'),
    );
  });

  testWidgets('documents — the whole screen, thumbnails included, at 360x1400',
      (WidgetTester tester) async {
    // Taller than a phone so the whole matrix is in one picture: the cards, the
    // three states, and the uploaded papers themselves. The demo repository
    // serves bundled images, because a widget test cannot fetch the network and
    // a screenshot without the papers is a screenshot of the wrong screen.
    useGoldenScreen(tester, height: 1400);
    AppColors.setDark(false);
    const AppUser user = AppUser(
      id: 'golden-docs',
      phone: '201000000011',
      name: 'كريم',
      role: UserRole.captain,
      roles: <UserRole>[UserRole.rider, UserRole.captain],
      roleSelected: true,
    );
    final RoleActivationState captain = RoleActivationState(
      role: 'captain',
      stage: RoleActivationStage.needsUpload,
      roleStatus: 'pending',
      docs: <RoleRequiredDoc>[
        const RoleRequiredDoc(
            DocumentKind.selfie, DocumentSide.single, DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front,
            DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back,
            DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.front,
            DocumentStatus.missing),
        const RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.back,
            DocumentStatus.missing),
        const RoleRequiredDoc(DocumentKind.vehicleLicense, DocumentSide.front,
            DocumentStatus.pending),
        const RoleRequiredDoc(DocumentKind.vehiclePhoto, DocumentSide.single,
            DocumentStatus.missing),
      ],
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(user),
        documentsRepositoryProvider.overrideWithValue(_Docs(captain)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: RoleActivationScreen(initialRole: UserRole.captain),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(RoleActivationScreen),
      matchesGoldenFile('baselines/documents_tall_ar.png'),
    );
  });
}

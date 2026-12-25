@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/auth/presentation/role_details_screen.dart';
import 'package:tawsellni/features/vehicles/domain/entities/vehicle_type.dart';
import 'package:tawsellni/features/vehicles/presentation/providers/vehicle_type_providers.dart';

import 'golden_harness.dart';

/// The form a person fills in after picking «كابتن / مندوب»: a render of the
/// code, not a capture of the live app.
void main() {
  setUpAll(loadGoldenFonts);

  /// The kinds the admin keeps active. The form must render these and only
  /// these — a type switched off in the panel is not offered here.
  const List<VehicleType> catalogue = <VehicleType>[
    VehicleType(key: 'scooter', nameAr: 'موتوسيكل'),
    VehicleType(key: 'tricycle', nameAr: 'توك توك'),
    VehicleType(key: 'private', nameAr: 'سيارة ملاكي'),
    VehicleType(key: 'van', nameAr: 'فان'),
  ];

  testWidgets('role details — the busiest form, at 390x1100',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 1100);
    AppColors.setDark(false);
    const AppUser user = AppUser(
      id: 'golden-details',
      phone: '201148414661',
      name: 'كريم',
      role: UserRole.captain,
      roles: <UserRole>[UserRole.captain, UserRole.deliveryAgent],
      roleSelected: true,
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(user),
        vehicleTypeCatalogueProvider
            .overrideWith((Ref ref) => catalogue),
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
            child: RoleDetailsScreen(
              roles: <UserRole>[UserRole.captain, UserRole.deliveryAgent],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(RoleDetailsScreen),
      matchesGoldenFile('baselines/role_details_390_ar.png'),
    );
  });
  testWidgets('role details — the rider form, at 390x844',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    AppColors.setDark(false);
    const AppUser user = AppUser(
      id: 'golden-details',
      phone: '201148414661',
      name: 'كريم',
      role: UserRole.rider,
      roles: <UserRole>[UserRole.rider],
      roleSelected: true,
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[currentUserProvider.overrideWithValue(user)],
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
            child: RoleDetailsScreen(roles: <UserRole>[UserRole.rider]),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(RoleDetailsScreen),
      matchesGoldenFile('baselines/role_details_rider_390_ar.png'),
    );
  });
}

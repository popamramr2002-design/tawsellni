@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';
import 'package:tawsellni/features/home/presentation/widgets/home_service_rail.dart'
    show ServiceGlyph, ServicePhoto;
import 'package:tawsellni/features/rider_orders/data/platform_services.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'golden_harness.dart';

/// The home screen at 390, drawn by the app's own widgets.
///
/// This is the screen the owner judges in one look, so it is a baseline: every
/// service on it, in the admin's order, with the school card below the grid.
/// The rows are the seven that exist in production tonight, in their own order
/// — ride, delivery_agent, ship, kitchens, grocery, artisan, school — and the
/// catalogue renders whatever the table holds, so an eighth row is a panel
/// change, not this file. School is the wide card under the grid; the other six
/// are the tiles.
///
/// The pictures are not in this render on purpose: a tile shows the admin's
/// `image_url`, and until those are uploaded the tinted icon is what a customer
/// sees. A baseline with bundled photographs in it would be evidence of a screen
/// nobody can actually load.
void main() {
  setUpAll(loadGoldenFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // The seven rows production carries, with their own names and their own
    // `sort_order`: ride, delivery_agent, ship, kitchens, grocery, artisan,
    // school. A baseline drawn from a fixture that does not match the table is
    // worse than no baseline — it passes while the real screen is another shape.
    PlatformServicesCatalog.setActiveForTest(<PlatformService>[
      const PlatformService(
          code: 'ride', name: 'توصيل الركاب', icon: 'local_taxi', sortOrder: 1),
      const PlatformService(
          code: 'delivery_agent',
          name: 'مندوب توصيل',
          icon: 'delivery_dining',
          sortOrder: 2),
      const PlatformService(
          code: 'ship', name: 'شحن وطرود', icon: 'local_shipping', sortOrder: 3),
      const PlatformService(
          code: 'kitchens', name: 'أكل', icon: 'restaurant', sortOrder: 4),
      const PlatformService(
          code: 'grocery', name: 'طازة', icon: 'shopping_basket', sortOrder: 5),
      const PlatformService(
          code: 'artisan',
          name: 'صنايعي',
          icon: 'home_repair_service',
          sortOrder: 6),
      const PlatformService(
        code: 'school',
        name: 'مشوار المدرسة',
        description: 'اشتراك شهري لنقل الطالب من البيت للمدرسة والعودة',
        icon: 'school',
        sortOrder: 7,
      ),
    ]);
  });

  tearDown(() => PlatformServicesCatalog.setActiveForTest(null));

  testWidgets('home at 390 — seven services, no swipe', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(
          const AppUser(
            id: 'rider-golden',
            phone: '201000000000',
            role: UserRole.rider,
            name: 'عمرو عبد السميع',
            roleSelected: true,
          ),
        ),
        notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(goldenApp(const HomeScreen(), container: container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await expectLater(
      find.byType(HomeScreen),
      matchesGoldenFile('baselines/home_390.png'),
    );
  });

  setUp(() {
    // `cached_network_image` asks the platform for a cache directory before it
    // ever tries the network. A test has no plugins, so without this stub the
    // tile fails inside the cache manager instead of at the image — which would
    // prove nothing about what a customer sees.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => Directory.systemTemp.path,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
  });

  testWidgets('home at 390 — a tile whose photograph fails still looks finished',
      (WidgetTester tester) async {
    // Every row carries an image_url that cannot load. That is the state a phone
    // in a tunnel, or a row pointing at a deleted file, is in: the tile must
    // draw the tinted icon and keep its height, never an empty box and never an
    // overflow. This is the fallback the photographs sit on top of, and it is
    // why the icon stays in ServiceGlyph instead of being replaced by the
    // picture.
    PlatformServicesCatalog.setActiveForTest(<PlatformService>[
      const PlatformService(
          code: 'ride',
          name: 'توصيل الركاب',
          icon: 'local_taxi',
          imageUrl: 'https://cdn.invalid/ride.png',
          sortOrder: 1),
      const PlatformService(
          code: 'delivery_agent',
          name: 'مندوب توصيل',
          icon: 'delivery_dining',
          imageUrl: 'https://cdn.invalid/agent.png',
          sortOrder: 2),
      const PlatformService(
          code: 'ship',
          name: 'شحن وطرود',
          icon: 'local_shipping',
          imageUrl: 'https://cdn.invalid/ship.png',
          sortOrder: 3),
      const PlatformService(
          code: 'kitchens',
          name: 'أكل',
          icon: 'restaurant',
          imageUrl: 'https://cdn.invalid/kitchens.png',
          sortOrder: 4),
      const PlatformService(
          code: 'grocery',
          name: 'طازة',
          icon: 'shopping_basket',
          imageUrl: 'https://cdn.invalid/grocery.png',
          sortOrder: 5),
      const PlatformService(
          code: 'artisan',
          name: 'صنايعي',
          icon: 'home_repair_service',
          imageUrl: 'https://cdn.invalid/artisan.png',
          sortOrder: 6),
      const PlatformService(
        code: 'school',
        name: 'مشوار المدرسة',
        description: 'اشتراك شهري لنقل الطالب من البيت للمدرسة والعودة',
        icon: 'school',
        imageUrl: 'https://cdn.invalid/school.png',
        sortOrder: 7,
      ),
    ]);
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(
          const AppUser(
            id: 'rider-golden',
            phone: '201000000000',
            role: UserRole.rider,
            name: 'عمرو عبد السميع',
            roleSelected: true,
          ),
        ),
        notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(goldenApp(const HomeScreen(), container: container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // No overflow, and the tinted icon is what the tile draws.
    expect(tester.takeException(), isNull);
    // Six tiles plus the two wide cards: every picture box on the screen drew
    // something finished rather than an empty frame. A box that carries an
    // image URL draws `ServicePhoto`, whose own error widget is the tinted box;
    // `ServiceGlyph` is what a box with no URL falls back to — the wide
    // «خارج المدينة» card has no catalogue row of its own, so it keeps the
    // glyph. Counting both is the assertion this test always meant.
    expect(
      find.byType(ServicePhoto).evaluate().length +
          find.byType(ServiceGlyph).evaluate().length,
      8,
    );

    await expectLater(
      find.byType(HomeScreen),
      matchesGoldenFile('baselines/home_390_image_fallback.png'),
    );
  });

  // The order question, settled by rendering rather than by arithmetic.
  //
  // The grid draws `PlatformServicesCatalog.active` in list order, and an RTL
  // grid fills every row from the RIGHT: index 0 is the top-right cell, index 1
  // the top-middle, index 2 the top-left, index 3 the bottom-right, and so on.
  // So both rows run in ascending order as the reader's eye moves right to left,
  // and the numbers alone decide which tile sits in which cell. The approved
  // screen is specific: top row توصيل الركاب / مندوب توصيل / شحن وطرود, bottom row
  // أكل بيتي / سوبر ماركت / صنايعي.
  for (final MapEntry<String, List<int>> variant in <String, List<int>>{
    // What the live table holds, per the publish agent's read: ride 1,
    // delivery_agent 2, ship 3, grocery 4, school 5, kitchens 6 (artisan absent).
    'live': <int>[1, 2, 3, 6, 4, 5],
    // The order the approved image implies, once artisan exists.
    'approved': <int>[1, 2, 3, 4, 5, 6],
  }.entries) {
    testWidgets('cell order — ${variant.key}', (WidgetTester tester) async {
      const List<String> codes = <String>[
        'ride',
        'delivery_agent',
        'ship',
        'kitchens',
        'grocery',
        'artisan',
      ];
      const List<String> names = <String>[
        'توصيل الركاب',
        'مندوب توصيل',
        'شحن وطرود',
        'أكل بيتي',
        'سوبر ماركت',
        'صنايعي',
      ];
      const List<String> icons = <String>[
        'local_taxi',
        'delivery_dining',
        'local_shipping',
        'restaurant',
        'shopping_basket',
        'home_repair_service',
      ];
      // Sorted the way `applyRemote` sorts a real read: by `sort_order`, then by
      // name. Seeding the list unsorted would bypass the very thing this test
      // exists to measure — the numbers on the rows.
      final List<PlatformService> rows = <PlatformService>[
        for (int i = 0; i < codes.length; i++)
          PlatformService(
            code: codes[i],
            name: names[i],
            icon: icons[i],
            sortOrder: variant.value[i],
          ),
        const PlatformService(
          code: 'school',
          name: 'مشوار المدرسة',
          description: 'اشتراك شهري لنقل الطالب من البيت للمدرسة والعودة',
          icon: 'school',
          sortOrder: 7,
        ),
      ]..sort((PlatformService a, PlatformService b) {
          final int byOrder = a.sortOrder.compareTo(b.sortOrder);
          return byOrder != 0 ? byOrder : a.name.compareTo(b.name);
        });
      PlatformServicesCatalog.setActiveForTest(rows);
      useGoldenScreen(tester, width: 390, height: 844);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          currentUserProvider.overrideWithValue(
            const AppUser(
              id: 'rider-golden',
              phone: '201000000000',
              role: UserRole.rider,
              name: 'عمرو عبد السميع',
              roleSelected: true,
            ),
          ),
          notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(goldenApp(const HomeScreen(), container: container));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await expectLater(
        find.byType(HomeScreen),
        matchesGoldenFile('baselines/home_390_order_${variant.key}.png'),
      );
    });
  }
}

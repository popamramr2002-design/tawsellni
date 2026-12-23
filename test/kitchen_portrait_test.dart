import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';

/// Her face where the cover sits.
///
/// The kitchen page used to open on a photograph of food. The cook's own
/// photograph belongs there instead, and the cover stays as the fallback so a
/// kitchen that has not sent one still draws something real.
class _OneKitchen extends DemoKitchenRepository {
  _OneKitchen(this.kitchen);

  final Kitchen kitchen;

  @override
  Future<Kitchen?> kitchenById(String id) async => kitchen;

  @override
  Future<List<KitchenDish>> dishes(String kitchenId) async => const <KitchenDish>[];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpKitchen(WidgetTester tester, Kitchen kitchen) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(_OneKitchen(kitchen)),
        notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: KitchenScreen(kitchenId: 'kitchen-1'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  const Kitchen base = Kitchen(
    id: 'kitchen-1',
    name: 'مطبخ الوعد',
    area: 'فيصل',
    description: 'بطبخ لأهل الحتة من عشر سنين.',
    coverUrl: 'https://example.invalid/cover.jpg',
  );

  testWidgets('her portrait takes the cover\'s place when she has one',
      (WidgetTester tester) async {
    await pumpKitchen(
      tester,
      const Kitchen(
        id: 'kitchen-1',
        name: 'مطبخ الوعد',
        area: 'فيصل',
        coverUrl: 'https://example.invalid/cover.jpg',
        cookPortraitUrl: 'https://example.invalid/her-face.jpg',
      ),
    );

    final KitchenImage image = tester.widget<KitchenImage>(
      find.byKey(const ValueKey<String>('kitchen-portrait')),
    );
    expect(image.url, 'https://example.invalid/her-face.jpg');
  });

  testWidgets('a kitchen with no portrait falls back to its cover',
      (WidgetTester tester) async {
    await pumpKitchen(tester, base);

    final KitchenImage image = tester.widget<KitchenImage>(
      find.byKey(const ValueKey<String>('kitchen-portrait')),
    );
    expect(image.url, 'https://example.invalid/cover.jpg');
  });

  test('the card mapping carries the portrait column', () {
    final Kitchen kitchen = Kitchen.fromMap(<String, dynamic>{
      'id': 'kitchen-1',
      'name': 'مطبخ الوعد',
      'area': 'فيصل',
      'cook_portrait_url': 'https://example.invalid/her-face.jpg',
    });
    expect(kitchen.cookPortraitUrl, 'https://example.invalid/her-face.jpg');
  });
}

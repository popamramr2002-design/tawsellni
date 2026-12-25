@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden_harness.dart';

/// The cook's order queue, at the size she holds it.
///
/// This is the screen an order waits on: if it does not show her the order, the
/// customer waits forever and the cook never knows why.

KitchenOrder _order({
  required String id,
  required String? reference,
  required DateTime at,
  required KitchenOrderStatus status,
  required List<KitchenOrderItem> items,
  required double total,
}) =>
    KitchenOrder(
      id: id,
      userId: 'u-1',
      kitchenId: 'k-1',
      status: status,
      total: total,
      items: items,
      address: const KitchenAddress(
        id: 'a-1',
        label: 'البيت',
        details: '١٢ شارع العشرين، فيصل',
        phone: '01012345678',
      ),
      paymentMethod: 'cash',
      createdAt: at,
      customerName: 'منى إبراهيم',
      reference: reference,
    );

void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    await initializeDateFormatting('ar', null);
  });

  for (final double width in <double>[360, 390]) {
    testWidgets('cook orders at $width', (WidgetTester tester) async {
      useGoldenScreen(tester, width: width, height: 844);
      // Fixed orders, not the demo repository: the demo builds its times from
      // `now()`, so a baseline rendered at 09:53 failed at 10:02 — a golden that
      // depends on the wall clock is a golden that goes red for no reason. The
      // reference and the times below are the fixture, and they never move.
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          myKitchensProvider.overrideWith((Ref ref) async => <CookKitchen>[
                const CookKitchen(
                  id: 'k-1',
                  name: 'مطبخ أم سلمى',
                  area: 'فيصل',
                  isOpen: true,
                  memberRole: 'owner',
                ),
              ]),
          cookOrdersProvider.overrideWith(
            (Ref ref, String kitchenId) async => <KitchenOrder>[
              _order(
                id: 'o-1',
                reference: 'K-0008',
                at: DateTime(2026, 12, 25, 9, 53),
                status: KitchenOrderStatus.pending,
                items: <KitchenOrderItem>[
                  const KitchenOrderItem(
                      dishId: 'd-1',
                      name: 'محشي ورق عنب',
                      qty: 1,
                      unitPrice: 95,
                      unit: 'كيلو'),
                  const KitchenOrderItem(
                      dishId: 'd-2',
                      name: 'كوارع',
                      qty: 1,
                      unitPrice: 110,
                      unit: 'كيلو'),
                ],
                total: 223,
              ),
              _order(
                id: 'o-2',
                reference: null,
                at: DateTime(2026, 12, 25, 9, 35),
                status: KitchenOrderStatus.preparing,
                items: <KitchenOrderItem>[
                  const KitchenOrderItem(
                      dishId: 'd-3',
                      name: 'ملوخية بالدجاج',
                      qty: 1,
                      unitPrice: 70,
                      unit: 'كيلو'),
                ],
                total: 88,
              ),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
          goldenApp(const CookOrdersScreen(), container: container));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await expectLater(
        find.byType(CookOrdersScreen),
        matchesGoldenFile('baselines/cook_orders_${width.toInt()}.png'),
      );
    });

    testWidgets('cook orders empty at $width', (WidgetTester tester) async {
      useGoldenScreen(tester, width: width, height: 844);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          myKitchensProvider.overrideWith((Ref ref) async => <CookKitchen>[
                const CookKitchen(
                  id: 'k-1',
                  name: 'مطبخ أم سلمى',
                  area: 'فيصل',
                  isOpen: true,
                  memberRole: 'owner',
                ),
              ]),
          cookOrdersProvider.overrideWith(
              (Ref ref, String kitchenId) async => <KitchenOrder>[]),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
          goldenApp(const CookOrdersScreen(), container: container));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await expectLater(
        find.byType(CookOrdersScreen),
        matchesGoldenFile('baselines/cook_orders_empty_${width.toInt()}.png'),
      );
    });

    testWidgets('cook orders failed read at $width',
        (WidgetTester tester) async {
      useGoldenScreen(tester, width: width, height: 844);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          myKitchensProvider.overrideWith((Ref ref) async => <CookKitchen>[
                const CookKitchen(
                  id: 'k-1',
                  name: 'مطبخ أم سلمى',
                  area: 'فيصل',
                  isOpen: true,
                  memberRole: 'owner',
                ),
              ]),
          cookOrdersProvider.overrideWith((Ref ref, String kitchenId) async =>
              throw const KitchenException('offline')),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
          goldenApp(const CookOrdersScreen(), container: container));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await expectLater(
        find.byType(CookOrdersScreen),
        matchesGoldenFile('baselines/cook_orders_failed_${width.toInt()}.png'),
      );
    });
  }
}

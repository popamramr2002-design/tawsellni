@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/widgets/page_bar.dart';
import 'package:tawsellni/features/captain/presentation/screens/kitchen_delivery_screen.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_order_roles_api.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_order_roles.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/cook_order_detail.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_order_roles_providers.dart';

import 'golden_harness.dart';

/// One order, both halves, at the 360 × 800 surface every golden uses.
///
/// These two baselines are the design review: the cook's sheet and the captain's
/// screen side by side are the whole of "the order is split by role". What they
/// have to prove is the negative as much as the positive — no customer name,
/// address or number on the cook's sheet, and no dish, quantity or unit price on
/// the captain's.
class _FixedRoles implements KitchenOrderRolesReader {
  _FixedRoles({this.handoverAnswer, this.dueAnswer});

  final KitchenHandover? handoverAnswer;

  /// The amount the captain collects. It is its own read, so a fake that only
  /// answers the delivery leaves the money card in its "could not be read" state
  /// — which is a real state and a baseline of its own, but not this one.
  final KitchenDeliveryDue? dueAnswer;

  @override
  Future<KitchenHandover?> handover(String orderId) async => handoverAnswer;

  @override
  Future<KitchenDelivery?> delivery(String requestId) async => null;

  @override
  Future<KitchenDeliveryDue?> deliveryDue(String requestId) async => dueAnswer;
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    // The sheet prints the time the order was placed through `Dates.full`, whose
    // words come from the `ar` locale. `flutter test` starts with no date symbols
    // loaded, and a golden that renders a stack trace instead of a date would be
    // a baseline of the wrong thing.
    await initializeDateFormatting('ar', null);
  });

  final KitchenOrder order = KitchenOrder(
    id: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
    userId: 'demo-customer-1',
    kitchenId: 'kitchen-umm-salma',
    status: KitchenOrderStatus.preparing,
    subtotal: 300,
    deliveryFee: 15,
    serviceFee: 3,
    total: 318,
    items: <KitchenOrderItem>[
      KitchenOrderItem(
          dishId: 'dish-mahshi', name: 'محشي ورق عنب', qty: 2, unitPrice: 95),
      KitchenOrderItem(
          dishId: 'dish-kaware', name: 'كوارع', qty: 1, unitPrice: 110),
    ],
    address: KitchenAddress(id: 'demo-address', label: '', details: 'فيصل'),
    paymentMethod: 'cash',
    createdAt: DateTime(2026, 12, 24, 1, 58),
    notes: 'بدون شطة، والرقاق يكون سخن',
    customerName: 'منى إبراهيم',
  );

  testWidgets('kitchen order — the cook sees the food and the captain',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenOrderRolesApiProvider.overrideWithValue(
          _FixedRoles(
            handoverAnswer: KitchenHandover(
              stage: KitchenHandoverStage.coming,
              captainName: 'أحمد سيد',
              captainPhone: '01098765432',
              etaMinutes: 12,
              assignedAt: DateTime(2026, 12, 24, 2, 10),
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    // Captured on the sheet's own boundary: the review is of the sheet, and a
    // 200-pixel band of empty backdrop above it is not part of it.
    await tester.pumpWidget(goldenApp(
      Scaffold(
        backgroundColor: AppColors.background,
        body: Align(
          alignment: Alignment.bottomCenter,
          child: RepaintBoundary(
            key: const ValueKey<String>('cook-sheet-boundary'),
            child: CookOrderDetailSheet(order: order),
          ),
        ),
      ),
      container: container,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await expectLater(
      find.byKey(const ValueKey<String>('cook-sheet-boundary')),
      matchesGoldenFile('baselines/kitchen_order_cook.png'),
    );
  });

  testWidgets('kitchen order — the captain sees two doors and the money',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    await tester.pumpWidget(goldenApp(
      Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppPageBar(title: 'طلب مطبخ'),
        body: const KitchenDeliveryView(
          delivery: KitchenDelivery(
            orderId: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
            requestId: 'b96effc8-0000-0000-0000-000000000001',
            kitchenName: 'مطبخ أم سلمى',
            pickupAddress: 'فيصل، شارع الملك فيصل، عمارة 12، الدور التالت',
            dropAddress: 'الهرم، شارع ترسا، عمارة 8، جنب مسجد الرحمة',
            kitchenPhone: '01000000001',
            customerName: 'منى إبراهيم',
            customerPhone: '01012345678',
            // The same order the cook's sheet shows: 300 of food, 15 delivery,
            // 3 service. He collects the total, and his 15 is inside it.
            collectTotal: 318,
            deliveryFee: 15,
            paymentMethod: 'cash',
            stage: KitchenDeliveryStage.toKitchen,
          ),
          // A cash order with nothing paid up front: the card shows the whole
          // 318 as the amount to collect, and that is what this baseline is for.
          due: KitchenDeliveryDue(
            total: 318,
            paidAmount: 0,
            dueAmount: 318,
            dueMethod: 'cash',
            reference: 'K-0008',
          ),
        ),
      ),
    ));
    await tester.pump();

    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('baselines/kitchen_order_captain.png'),
    );
  });
}

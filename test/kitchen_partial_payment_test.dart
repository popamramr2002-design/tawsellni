import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// A split order is three numbers that must agree, and a choice that must reach
/// the server.
///
/// The database refuses a row whose parts do not add up (20270204), so the app's
/// job is smaller and sharper: carry the choice from the screen to the RPC
/// unchanged, and never show a receipt that leaves the remainder out.
void main() {
  KitchenOrder order({int percent = 50, double paid = 44, double due = 44}) => KitchenOrder(
        id: 'o1',
        userId: 'u1',
        kitchenId: 'k1',
        status: KitchenOrderStatus.pending,
        subtotal: 70,
        deliveryFee: 15,
        serviceFee: 3,
        total: 88,
        items: const <KitchenOrderItem>[
          KitchenOrderItem(dishId: 'd1', name: 'ملوخية', qty: 1, unitPrice: 70),
        ],
        address: const KitchenAddress(
          id: 'a1',
          label: 'البيت',
          details: 'فيصل',
          phone: '01012345678',
          isDefault: true,
        ),
        paymentMethod: 'wallet',
        paidPercent: percent,
        paidAmount: paid,
        dueAmount: due,
      );

  test('the choice reaches the draft the RPC is called with', () {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(kitchenCheckoutProvider.notifier).selectPaidPercent(75);
    expect(container.read(kitchenCheckoutProvider).paidPercent, 75);

    final KitchenOrderDraft draft = KitchenOrderDraft(
      kitchenId: 'k1',
      items: const <KitchenOrderItem>[],
      address: const KitchenAddress(
        id: 'a1',
        label: 'البيت',
        details: 'فيصل',
        phone: '01012345678',
        isDefault: true,
      ),
      paymentMethod: 'wallet',
      paidPercent: container.read(kitchenCheckoutProvider).paidPercent,
    );
    expect(draft.paidPercent, 75);
  });

  test('the default is to pay it all, so an untouched checkout is unchanged', () {
    expect(const KitchenCheckoutState().paidPercent, 100);
    expect(const KitchenOrderDraft(
      kitchenId: 'k1',
      items: <KitchenOrderItem>[],
      address: KitchenAddress(
        id: 'a1',
        label: 'البيت',
        details: 'فيصل',
        phone: '01012345678',
        isDefault: true,
      ),
      paymentMethod: 'wallet',
    ).paidPercent, 100);
  });

  test('a split order knows it has a split, and a whole one does not', () {
    expect(order().hasSplit, isTrue);
    expect(order(percent: 100, paid: 88, due: 0).dueAmount, 0);
    // An order written before the columns existed carries nulls, and the screens
    // then show the total alone rather than inventing a split.
    final KitchenOrder legacy = KitchenOrder(
      id: 'o2',
      userId: 'u1',
      kitchenId: 'k1',
      status: KitchenOrderStatus.pending,
      subtotal: 70,
      deliveryFee: 15,
      serviceFee: 3,
      total: 88,
      items: const <KitchenOrderItem>[],
      address: const KitchenAddress(
        id: 'a1',
        label: 'البيت',
        details: 'فيصل',
        phone: '01012345678',
        isDefault: true,
      ),
      paymentMethod: 'cash',
    );
    expect(legacy.hasSplit, isFalse);
  });

  test('the row reads the split out of the server map', () {
    final KitchenOrder parsed = KitchenOrder.fromMap(<String, dynamic>{
      'id': 'o3',
      'user_id': 'u1',
      'kitchen_id': 'k1',
      'status': 'pending',
      'subtotal': 70,
      'delivery_fee': 15,
      'service_fee': 3,
      'discount': 0,
      'total': 88,
      'items': <dynamic>[],
      'address': <String, dynamic>{},
      'payment_method': 'wallet',
      'paid_percent': 50,
      'paid_amount': 44,
      'due_amount': 44,
    });
    expect(parsed.paidPercent, 50);
    expect(parsed.paidAmount, 44);
    expect(parsed.dueAmount, 44);
    expect(parsed.hasSplit, isTrue);
  });
}

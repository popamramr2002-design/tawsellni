import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/widgets/app_toast.dart';
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'dish_page.dart';
import 'dish_unit_sheet.dart';

/// The things a customer can do with a dish, in one place.
///
/// A dish is offered in three places now — the kitchen page's list, the strip
/// inside a kitchen card on `/kitchens`, and the dish sheet itself — and the
/// rules behind the control are not obvious enough to copy: another kitchen's
/// food in the cart has to be asked about before it is replaced, the sheet has
/// to close before that question is put, and the confirmation has to be the same
/// sentence everywhere. Two copies of that would drift; this is the one.

/// The units [dish] is sold in, the head first, from the kitchen's own menu.
///
/// Falls back to the dish alone when the menu cannot be read: a control that
/// opens nothing is worse than a dish that asks nothing.
Future<List<KitchenDish>> kitchenDishUnits(
  WidgetRef ref,
  Kitchen kitchen,
  KitchenDish dish,
) async {
  try {
    final List<KitchenDish> menu =
        await ref.read(kitchenDishesProvider(kitchen.id).future);
    return dishUnits(menu, dish);
  } catch (_) {
    return <KitchenDish>[dish];
  }
}

/// Puts [dish] in the cart, asking first when the cart holds another kitchen's
/// food.
///
/// [qty] is the quantity the dish page collected; a tap on a control adds one.
Future<void> addKitchenDish(
  BuildContext context,
  WidgetRef ref,
  Kitchen kitchen,
  KitchenDish dish, {
  int qty = 1,
}) async {
  // Two refusals before any question is asked. The screens already hide the
  // control in both cases, but the control is not the only caller: a dish page,
  // a sheet and a deep link all arrive here, and a basket holding food that does
  // not exist is refused by the cook at the worst possible moment.
  if (!kitchen.orderable) {
    AppToast.error(context, context.l10n.t('kitchenClosedNow'));
    return;
  }
  if (!dish.available) {
    AppToast.error(context, context.l10n.t('kitchenUnavailable'));
    return;
  }
  final KitchenCart cart = ref.read(kitchenCartProvider);
  if (!cart.accepts(dish) && cart.isNotEmpty) {
    final bool? replace = await showDialog<bool>(
      context: context,
      builder: (BuildContext inner) => AlertDialog(
        title: Text(context.l10n.t('kitchenOtherKitchenTitle')),
        content: Text(context.l10n.t('kitchenOtherKitchenBody')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(inner).pop(false),
            child: Text(context.l10n.t('cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('kitchen-start-over-confirm'),
            onPressed: () => Navigator.of(inner).pop(true),
            child: Text(context.l10n.t('kitchenStartOver')),
          ),
        ],
      ),
    );
    if (replace != true) return;
    ref
        .read(kitchenCartProvider.notifier)
        .startOver(dish, kitchenName: kitchen.name);
  } else {
    ref
        .read(kitchenCartProvider.notifier)
        .add(dish, kitchenName: kitchen.name, qty: qty);
  }
  if (context.mounted) {
    AppToast.success(context, context.l10n.t('kitchenAddedToCart'));
  }
}

/// The control that sits on a dish in a list.
///
/// One unit: it goes straight in, one tap, no sheet. More than one: the sheet
/// lists them with their prices and the customer picks, so the app never puts a
/// unit in the cart that nobody chose. Tapping the dish itself is a different
/// job — that opens the dish page.
Future<void> addKitchenDishFromCard(
  BuildContext context,
  WidgetRef ref,
  Kitchen kitchen,
  KitchenDish dish,
) async {
  final List<KitchenDish> units = await kitchenDishUnits(ref, kitchen, dish);
  if (!context.mounted) return;
  if (units.length <= 1) {
    await addKitchenDish(context, ref, kitchen, dish);
    return;
  }
  final KitchenDish? chosen = await showDishUnitSheet(
    context,
    kitchen: kitchen,
    dish: dish,
    units: units,
  );
  if (chosen == null || !context.mounted) return;
  await addKitchenDish(context, ref, kitchen, chosen);
}

/// Opens [dish]'s page over whatever is on screen, with its units, and puts what
/// the customer chose from it in the cart.
///
/// The sheet closes first, before any question about another kitchen's food, so
/// the dialog is never stacked on a sheet that is about to go.
Future<void> openKitchenDish(
  BuildContext context,
  WidgetRef ref,
  Kitchen kitchen,
  KitchenDish dish,
) async {
  final List<KitchenDish> units = await kitchenDishUnits(ref, kitchen, dish);
  if (!context.mounted) return;
  await showDishPage(
    context,
    kitchen: kitchen,
    dish: dish,
    units: units,
    onAdd: (KitchenDish unit, int qty) {
      Navigator.of(context).pop();
      addKitchenDish(context, ref, kitchen, unit, qty: qty);
    },
  );
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/widgets/app_toast.dart';
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'dish_page.dart';

/// The two things a customer can do with a dish, in one place.
///
/// A dish is offered in three places now — the kitchen page's list, the strip
/// inside a kitchen card on `/kitchens`, and the dish sheet itself — and the
/// rules behind the control are not obvious enough to copy: another kitchen's
/// food in the cart has to be asked about before it is replaced, the sheet has
/// to close before that question is put, and the confirmation has to be the same
/// sentence everywhere. Two copies of that would drift; this is the one.

/// Puts [dish] in the cart, asking first when the cart holds another kitchen's
/// food.
///
/// [qty] is the quantity the dish sheet collected; a tap on a card's control
/// adds one.
Future<void> addKitchenDish(
  BuildContext context,
  WidgetRef ref,
  Kitchen kitchen,
  KitchenDish dish, {
  int qty = 1,
}) async {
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
    ref.read(kitchenCartProvider.notifier).startOver(dish, kitchenName: kitchen.name);
  } else {
    ref.read(kitchenCartProvider.notifier).add(dish, kitchenName: kitchen.name, qty: qty);
  }
  if (context.mounted) {
    AppToast.success(context, context.l10n.t('kitchenAddedToCart'));
  }
}

/// Opens [dish]'s page over whatever is on screen, and puts what the customer
/// chose from it in the cart.
///
/// The sheet closes first, before any question about another kitchen's food, so
/// the dialog is never stacked on a sheet that is about to go.
Future<void> openKitchenDish(
  BuildContext context,
  WidgetRef ref,
  Kitchen kitchen,
  KitchenDish dish,
) {
  return showDishPage(
    context,
    kitchen: kitchen,
    dish: dish,
    onAdd: (int qty) {
      Navigator.of(context).pop();
      addKitchenDish(context, ref, kitchen, dish, qty: qty);
    },
  );
}

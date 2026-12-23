import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_widgets.dart';

/// One kitchen's page: who she is, the area (never the address), the facts that
/// decide an order, and her menu grouped by section with a per-dish add control.
///
/// The header is deliberately plain: a photograph, a name, a sentence about the
/// food. There is no rating, no review count and no "popular" badge, because the
/// app has no such data and inventing one would be a lie to a neighbour.
class KitchenScreen extends ConsumerWidget {
  const KitchenScreen({super.key, required this.kitchenId});

  final String kitchenId;

  static const String screenKey = 'kitchen-screen';

  Future<void> _add(BuildContext context, WidgetRef ref, Kitchen kitchen, KitchenDish dish) async {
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
      ref.read(kitchenCartProvider.notifier).add(dish, kitchenName: kitchen.name);
    }
    if (context.mounted) AppToast.success(context, context.l10n.t('kitchenAddedToCart'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<Kitchen?> kitchen = ref.watch(kitchenProvider(kitchenId));
    final AsyncValue<List<KitchenDish>> dishes = ref.watch(kitchenDishesProvider(kitchenId));

    return ServiceScaffold(
      serviceId: 'kitchens',
      title: kitchen.valueOrNull?.name ?? context.l10n.t('kitchenListTitle'),
      screenKey: const ValueKey<String>(KitchenScreen.screenKey),
      actions: <Widget>[
        Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? child) {
            final int count = ref.watch(kitchenCartProvider).itemCount;
            return IconButton(
              key: const ValueKey<String>('kitchen-cart-button'),
              onPressed: () => context.pushKitchenCart(),
              icon: Badge(
                isLabelVisible: count > 0,
                label: Text(
                  '$count',
                  style: AppTextStyles.caption11(Colors.white),
                ),
                child: const Icon(Icons.shopping_cart_rounded),
              ),
            );
          },
        ),
      ],
      body: kitchen.when(
        loading: () => const LoadingSkeleton(itemCount: 3, height: 180),
        error: (Object error, _) => Padding(
          padding: AppSpacing.page,
          child: ErrorState(
            message: kitchenErrorText(
              context,
              error is KitchenException ? error.code : 'generic',
            ),
            onRetry: () => ref.invalidate(kitchenProvider(kitchenId)),
          ),
        ),
        data: (Kitchen? value) {
          if (value == null) {
            return Padding(
              padding: AppSpacing.page,
              child: ErrorState(
                title: context.l10n.t('kitchenNotFoundTitle'),
                message: context.l10n.t('kitchenNotFoundBody'),
              ),
            );
          }
          return ServicePageBody(
            onRefresh: () async {
              ref.invalidate(kitchenProvider(kitchenId));
              ref.invalidate(kitchenDishesProvider(kitchenId));
            },
            children: <Widget>[
              _Header(kitchen: value),
              AppSpacing.h16,
              ..._menu(context, ref, value, dishes),
              AppSpacing.h24,
            ],
          );
        },
      ),
    );
  }

  List<Widget> _menu(
    BuildContext context,
    WidgetRef ref,
    Kitchen kitchen,
    AsyncValue<List<KitchenDish>> dishes,
  ) {
    return dishes.when(
      loading: () => <Widget>[const LoadingSkeleton(itemCount: 4, height: 76)],
      error: (Object error, _) => <Widget>[
        ErrorState(
          message: kitchenErrorText(context, kitchenReadErrorCode(error, oneKitchen: true)),
          onRetry: () => ref.invalidate(kitchenDishesProvider(kitchenId)),
        ),
      ],
      data: (List<KitchenDish> list) {
        if (list.isEmpty) {
          return <Widget>[
            EmptyState(
              title: context.l10n.t('kitchenDishesEmpty'),
              message: context.l10n.t('kitchenListEmptyHint'),
              icon: Icons.rice_bowl_rounded,
            ),
          ];
        }
        final Map<String, List<KitchenDish>> grouped = groupDishes(list);
        final KitchenCart cart = ref.watch(kitchenCartProvider);
        return <Widget>[
          for (final MapEntry<String, List<KitchenDish>> section in grouped.entries) ...<Widget>[
            if (section.key.isNotEmpty) ...<Widget>[
              Text(
                section.key,
                style: AppTextStyles.h3(AppColors.textPrimary),
              ),
              AppSpacing.h8,
            ],
            for (final KitchenDish dish in section.value) ...<Widget>[
              DishTile(
                dish: dish,
                qty: cart.kitchenId == kitchen.id ? cart.qtyOf(dish.id) : 0,
                onAdd: kitchen.orderable
                    ? () => _add(context, ref, kitchen, dish)
                    : null,
                onIncrement: () =>
                    ref.read(kitchenCartProvider.notifier).increment(dish.id),
                onDecrement: () =>
                    ref.read(kitchenCartProvider.notifier).decrement(dish.id),
              ),
              AppSpacing.h8,
            ],
            AppSpacing.h8,
          ],
        ];
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.kitchen});

  final Kitchen kitchen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Her face, not a plate: the portrait takes the cover's place when she
        // has one, and the cover is the fallback rather than a hole.
        KitchenImage(
          url: kitchen.cookPortraitUrl ?? kitchen.coverUrl,
          height: 180,
          key: const ValueKey<String>('kitchen-portrait'),
        ),
        AppSpacing.h12,
        Text(
          kitchen.name,
          key: const ValueKey<String>('kitchen-name'),
          style: AppTextStyles.h1(AppColors.textPrimary),
        ),
        if (kitchen.description.isNotEmpty) ...<Widget>[
          AppSpacing.h4,
          Text(
            kitchen.description,
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
        ],
        AppSpacing.h12,
        AppCard(
          child: Column(
            children: <Widget>[
              _Row(
                label: context.l10n.t('kitchenAddressLabel'),
                value: kitchen.area,
                valueKey: 'kitchen-header-area',
              ),
              // A minimum of zero is not information: it printed «أقل طلب 0.00 ج.م»
              // on every kitchen that has none, which reads as a rule that is not
              // there. Same rule as the service fee: a zero line is hidden.
              if (kitchen.minOrder > 0) ...<Widget>[
                AppSpacing.h8,
                _Row(
                  label: context.l10n.t('kitchenMinOrder'),
                  value: kitchenMoney(kitchen.minOrder),
                  valueKey: 'kitchen-header-min',
                ),
              ],
              AppSpacing.h8,
              _Row(
                label: context.l10n.t('kitchenDeliveryFee'),
                value: kitchenMoney(kitchen.deliveryFee),
                valueKey: 'kitchen-header-fee',
              ),
              if (kitchen.prepMinutes > 0) ...<Widget>[
                AppSpacing.h8,
                _Row(
                  label: context.l10n.t('kitchenPrep'),
                  value: '${kitchen.prepMinutes} ${context.l10n.t('kitchenMinutes')}',
                  valueKey: 'kitchen-header-prep',
                ),
              ],
            ],
          ),
        ),
        if (!kitchen.orderable) ...<Widget>[
          AppSpacing.h8,
          Text(
            context.l10n.t('kitchenClosed'),
            style: AppTextStyles.caption11(AppColors.danger),
          ),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, required this.valueKey});

  final String label;
  final String value;
  final String valueKey;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
        ),
        Text(
          value,
          key: ValueKey<String>(valueKey),
          style: AppTextStyles.body13(AppColors.textPrimary),
        ),
      ],
    );
  }
}

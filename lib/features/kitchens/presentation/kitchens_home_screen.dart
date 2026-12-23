import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_widgets.dart';

/// `/kitchens` — the home-food entry: every kitchen the operator published.
///
/// This is the screen the «أكل» tile opens. It carries the two things a
/// customer needs before tapping anything: where the kitchens are (an area, not
/// an address) and how the cart is doing.
class KitchensHomeScreen extends ConsumerWidget {
  const KitchensHomeScreen({super.key});

  static const String screenKey = 'kitchens-home-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Kitchen>> async = ref.watch(kitchensProvider(null));
    final Map<String, List<KitchenDish>> previews =
        ref.watch(kitchenPreviewsProvider).valueOrNull ??
            const <String, List<KitchenDish>>{};

    return ServiceScaffold(
      serviceId: 'kitchens',
      title: context.l10n.t('kitchenListTitle'),
      screenKey: const ValueKey<String>(KitchensHomeScreen.screenKey),
      actions: const <Widget>[_KitchenCartButton()],
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.s16,
              AppSpacing.s12,
              AppSpacing.s16,
              0,
            ),
            child: ServicePageNote(text: context.l10n.t('kitchenListNote')),
          ),
          Expanded(
            child: async.when(
              loading: () => const LoadingSkeleton(itemCount: 3, height: 220),
              error: (Object error, _) => ServicePageBody(
                onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                children: <Widget>[
                  ErrorState(
                    message: kitchenErrorText(
                      context,
                      kitchenReadErrorCode(error),
                    ),
                    onRetry: () => ref.invalidate(kitchensProvider(null)),
                  ),
                ],
              ),
              data: (List<Kitchen> kitchens) {
                if (kitchens.isEmpty) {
                  return ServicePageBody(
                    onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                    children: <Widget>[
                      EmptyState(
                        title: context.l10n.t('kitchenListEmpty'),
                        message: context.l10n.t('kitchenListEmptyHint'),
                        icon: Icons.restaurant_menu_rounded,
                        actionLabel: context.l10n.t('kitchenOpenKitchen'),
                        onAction: () => context.pushCookApply(),
                      ),
                    ],
                  );
                }
                return ServicePageBody(
                  onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                  children: <Widget>[
                    for (final Kitchen kitchen in kitchens) ...<Widget>[
                      KitchenCard(
                        kitchen: kitchen,
                        dishes: previews[kitchen.id] ?? const <KitchenDish>[],
                        onTap: () => context.pushKitchen(kitchen.id),
                      ),
                      AppSpacing.h12,
                    ],
                    AppSpacing.h8,
                    // The way in for the other side of the marketplace: a cook
                    // who opens the app as a customer must still find this. It
                    // is an invitation, not a grey button: the card says what
                    // she gets and the button is the door.
                    AppCard(
                      key: const ValueKey<String>('kitchens-invite'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            context.l10n.t('kitchenInviteTitle'),
                            style: AppTextStyles.h3(AppColors.textPrimary),
                          ),
                          AppSpacing.h4,
                          Text(
                            context.l10n.t('kitchenInviteBody'),
                            style: AppTextStyles.body13(AppColors.textSecondary),
                          ),
                          AppSpacing.h12,
                          FilledButton.icon(
                            key: const ValueKey<String>('kitchens-open-kitchen'),
                            onPressed: () => context.pushCookApply(),
                            icon: const Icon(Icons.soup_kitchen_rounded, size: 18),
                            label: Text(context.l10n.t('kitchenOpenKitchen')),
                          ),
                        ],
                      ),
                    ),
                    AppSpacing.h24,
                    Text(
                      context.l10n.t('kitchenAreaOnlyNote'),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The cart button in the app bar, with the count badge — the same shape the
/// grocery screen uses, so the two carts read the same.
class _KitchenCartButton extends ConsumerWidget {
  const _KitchenCartButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int count = ref.watch(kitchenCartProvider).itemCount;
    return Semantics(
      button: true,
      label: context.l10n.t('kitchenViewCart'),
      child: IconButton(
        key: const ValueKey<String>('kitchen-cart-button'),
        onPressed: () => context.pushKitchenCart(),
        icon: Badge(
          isLabelVisible: count > 0,
          label: Text(
            '$count',
            key: const ValueKey<String>('kitchen-cart-badge'),
            style: AppTextStyles.caption11(Colors.white),
          ),
          child: const Icon(Icons.shopping_cart_rounded),
        ),
      ),
    );
  }
}

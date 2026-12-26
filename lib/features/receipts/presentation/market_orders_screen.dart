import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../../market/domain/entities/market_models.dart';
import '../../market/presentation/providers/market_providers.dart';
import 'market_receipt_screen.dart';

/// The customer's «محلك» orders, and the door to their receipts.
///
/// `MarketRepository.myOrders()` existed and nothing rendered it, so a market
/// order had no home in the app: it appeared as a delivery request while it was
/// moving and vanished once it arrived. This is that home, and a closed order
/// opens its receipt from here.
class MarketOrdersScreen extends ConsumerWidget {
  const MarketOrdersScreen({super.key});

  static const String screenKey = 'market-orders-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<List<MarketOrder>> orders = ref.watch(marketOrdersProvider);

    return Scaffold(
      key: const ValueKey<String>(MarketOrdersScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.t('marketOrdersTitle'))),
      body: orders.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: SkeletonList(itemCount: 3, height: 96),
        ),
        error: (Object error, StackTrace stack) => EmptyState(
          key: const ValueKey<String>('market-orders-error'),
          title: l10n.t('marketOrdersFailed'),
          message: '',
          icon: Icons.error_outline_rounded,
        ),
        data: (List<MarketOrder> list) {
          if (list.isEmpty) {
            return EmptyState(
              key: const ValueKey<String>('market-orders-empty'),
              title: l10n.t('marketOrdersEmpty'),
              message: l10n.t('marketOrdersEmptyHint'),
              icon: Icons.storefront_outlined,
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: list.length,
            separatorBuilder: (_, __) => AppSpacing.h12,
            itemBuilder: (BuildContext context, int index) {
              final MarketOrder order = list[index];
              final bool closed = order.status == MarketOrderStatus.delivered ||
                  order.status == MarketOrderStatus.cancelled;
              return AppCard(
                key: ValueKey<String>('market-order-${order.id}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            order.reference != null && order.reference!.trim().isNotEmpty
                                ? '${l10n.t('groceryReceiptOrder')} ${order.reference!.trim()}'
                                : l10n.t('marketOrdersTitle'),
                            style: AppTextStyles.h4(AppColors.textPrimary),
                          ),
                        ),
                        Text(
                          Numbers.money(order.total),
                          style: AppTextStyles.h4(AppColors.success),
                        ),
                      ],
                    ),
                    if (order.createdAt != null) ...<Widget>[
                      AppSpacing.h4,
                      Text(
                        Dates.dayTime(order.createdAt!),
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    ],
                    if (closed) ...<Widget>[
                      AppSpacing.h8,
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: ValueKey<String>('market-order-receipt-${order.id}'),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => MarketReceiptScreen(order: order),
                            ),
                          ),
                          icon: const Icon(Icons.receipt_long_rounded, size: 18),
                          label: Text(l10n.t('tripReceiptOpen')),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

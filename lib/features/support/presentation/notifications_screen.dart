import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/sign_in_required.dart';
import '../domain/entities/support_models.dart';
import '../data/support_repository.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../../core/l10n/locale_controller.dart';

final FutureProvider<List<AppNotification>> notificationsProvider =
    FutureProvider<List<AppNotification>>((ref) => ref.watch(supportRepositoryProvider).notifications());

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    if (ref.watch(signedOutProvider)) {
      return ServiceScaffold(
        serviceId: 'notifications',
        title: context.l10n.t('drawer_notifications'),
        body: SignInRequired(title: context.l10n.t('signInRequiredTitle')),
      );
    }
    final AsyncValue<List<AppNotification>> notifications = ref.watch(notificationsProvider);
    final List<AppNotification> unread = <AppNotification>[
      for (final AppNotification n
          in notifications.valueOrNull ?? const <AppNotification>[])
        if (n.isUnread) n,
    ];

    return ServiceScaffold(
      serviceId: 'notifications',
      title: context.l10n.t('drawer_notifications'),
      // One action for the screen, not a button on every card: what a person
      // wants is "I have read these", not nine taps. It is absent when there is
      // nothing unread, so the header never offers a no-op.
      actions: <Widget>[
        if (unread.isNotEmpty)
          IconButton(
            key: const ValueKey<String>('notifications-mark-all-read'),
            tooltip: context.l10n.t('notificationsMarkAllRead'),
            icon: const Icon(Icons.done_all_rounded),
            onPressed: () async {
              final SupportRepository repo = ref.read(supportRepositoryProvider);
              for (final AppNotification n in unread) {
                await repo.markRead(n.id);
              }
              ref.invalidate(notificationsProvider);
            },
          ),
      ],
      body: notifications.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: SkeletonList(itemCount: 4, height: 80),
        ),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(notificationsProvider),
        ),
        data: (List<AppNotification> list) {
          if (list.isEmpty) {
            return StateViews.empty(
              title: 'لا توجد إشعارات',
              message: 'هنبلغك هنا بأي تحديث على طلباتك أو وثائقك.',
              icon: Icons.notifications_off_outlined,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(notificationsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
              itemCount: list.length,
              separatorBuilder: (_, __) => AppSpacing.h8,
              itemBuilder: (BuildContext context, int index) {
                final AppNotification item = list[index];
                // The green dot was the only unread signal, and a dot is
                // nothing to a screen reader. The row announces its own state
                // in words, once, instead of reading the title and leaving the
                // listener to guess.
                return Semantics(
                  container: true,
                  button: true,
                  excludeSemantics: true,
                  // `excludeSemantics` drops the card's own tap from the tree,
                  // so the row would announce itself as a button that does
                  // nothing. Same handler, one place.
                  onTap: () => _openNotification(context, ref, item),
                  label: <String>[
                    item.isUnread
                        ? context.l10n.t('notificationsUnread')
                        : context.l10n.t('notificationsRead'),
                    item.title,
                    item.body,
                    Dates.relative(item.createdAt),
                  ].join('. '),
                  child: AppCard(
                  onTap: () => _openNotification(context, ref, item),
                  color: item.isUnread ? AppColors.primarySoft : null,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        item.isUnread ? Icons.mark_email_unread_rounded : Icons.drafts_rounded,
                        color: item.isUnread ? AppColors.primary : theme.colorScheme.onSurfaceVariant,
                      ),
                      AppSpacing.w12,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(item.title, style: theme.textTheme.titleSmall),
                            AppSpacing.h4,
                            Text(item.body, style: theme.textTheme.bodySmall),
                            AppSpacing.h4,
                            Text(Dates.relative(item.createdAt), style: theme.textTheme.labelSmall),
                          ],
                        ),
                      ),
                      if (item.isUnread)
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Marks one notification read and opens whatever it is about.
///
/// A bell row that only marks itself read is a dead end: the two notifications
/// this screen shows most are about a parcel the sender has to confirm and a
/// trip the rider is still waiting on, and both ids are already in `payload`.
/// A payload with neither still marks itself read and goes no further.
Future<void> _openNotification(
  BuildContext context,
  WidgetRef ref,
  AppNotification item,
) async {
  await ref.read(supportRepositoryProvider).markRead(item.id);
  ref.invalidate(notificationsProvider);

  final String shipmentId = '${item.payload['shipment_id'] ?? ''}';
  if (shipmentId.isNotEmpty && context.mounted) {
    await context.pushShipTracking(shipmentId);
    return;
  }
  final String tripId = '${item.payload['trip_id'] ?? ''}';
  if (tripId.isNotEmpty && context.mounted) {
    await context.pushRideTracking(tripId);
    return;
  }
  // Kitchen orders have their own key, `kitchen_order_id`, and their own
  // screen. `20270211_kitchen_operator_notifications.sql` writes it on both the
  // admin's «طلب مطبخ مستني كابتن» and the cook's quiet line, and neither row
  // opened anything.
  final String kitchenOrderId = '${item.payload['kitchen_order_id'] ?? ''}';
  if (kitchenOrderId.isNotEmpty && context.mounted) {
    await context.pushKitchenOrder(kitchenOrderId);
  }
}

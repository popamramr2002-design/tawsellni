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

    return ServiceScaffold(
      serviceId: 'notifications',
      title: context.l10n.t('drawer_notifications'),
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
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 32),
              itemCount: list.length,
              separatorBuilder: (_, __) => AppSpacing.h8,
              itemBuilder: (BuildContext context, int index) {
                final AppNotification item = list[index];
                return AppCard(
                  onTap: () async {
                    await ref.read(supportRepositoryProvider).markRead(item.id);
                    ref.invalidate(notificationsProvider);
                    // A notification that names a shipment opens that shipment:
                    // the sender's return confirmation lives on the parcel, and a
                    // bell row that only marks itself read leaves him nowhere to
                    // confirm from.
                    final String shipmentId = '${item.payload['shipment_id'] ?? ''}';
                    if (shipmentId.isNotEmpty && context.mounted) {
                      await context.pushShipTracking(shipmentId);
                    }
                  },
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
                );
              },
            ),
          );
        },
      ),
    );
  }
}

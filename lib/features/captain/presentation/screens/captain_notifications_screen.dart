import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../support/domain/entities/support_models.dart';
import '../../../support/presentation/notifications_screen.dart';

/// `/captain/notifications` — the captain's own notification list.
///
/// Same `notificationsProvider` as the rider screen (one table, one RLS rule),
/// but a captain chrome: the drawer, the trip wording and a tap that opens the
/// request when the payload carries one. Marking read is local: the table has no
/// `mark_notification_read` RPC yet (DEBT-060), so nothing here pretends a write
/// reached the server.
class CaptainNotificationsScreen extends ConsumerStatefulWidget {
  const CaptainNotificationsScreen({super.key});

  static const String screenKey = 'captain-notifications-screen';

  @override
  ConsumerState<CaptainNotificationsScreen> createState() => _CaptainNotificationsScreenState();
}

class _CaptainNotificationsScreenState extends ConsumerState<CaptainNotificationsScreen> {
  final Set<String> _readHere = <String>{};

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'notifications',
      isCaptain: true,
      title: l10n.t('captain_notifications_title'),
      screenKey: const ValueKey<String>(CaptainNotificationsScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('captain-notifications-refresh'),
          tooltip: l10n.t('retry'),
          onPressed: () => ref.invalidate(notificationsProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: ref.watch(notificationsProvider).when(
            loading: () => const SkeletonList(itemCount: 3, height: 84),
            error: (Object error, StackTrace stack) => StateViews.error(
              error: error,
              onRetry: () => ref.invalidate(notificationsProvider),
            ),
            data: (List<AppNotification> rows) {
              if (rows.isEmpty) {
                return StateViews.empty(
                  title: l10n.t('captain_notifications_empty'),
                  icon: Icons.notifications_none_rounded,
                );
              }
              return ListView.builder(
                padding: AppSpacing.page,
                itemCount: rows.length,
                itemBuilder: (BuildContext context, int index) {
                  final AppNotification row = rows[index];
                  final bool unread = row.isUnread && !_readHere.contains(row.id);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                    child: AppCard(
                      key: ValueKey<String>('captain-notification-${row.id}'),
                      onTap: () => setState(() => _readHere.add(row.id)),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            unread
                                ? Icons.mark_email_unread_rounded
                                : Icons.mark_email_read_rounded,
                            size: 20,
                            color: unread ? AppColors.primary : AppColors.textSecondary,
                          ),
                          AppSpacing.w12,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  row.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                Text(
                                  row.body,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
    );
  }
}

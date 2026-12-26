import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/config/app_config.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../domain/entities/support_models.dart';
import 'notifications_screen.dart' show notificationsProvider;

/// How far a notification floats above the bottom of the screen.
///
/// Clear of the bottom bar, so the bar and the primary action under it stay
/// reachable while a notification is showing.
const double _snackBarLift = 96;

/// Live stream of new rows in `notifications` for the signed-in user.
///
/// The table is part of `supabase_realtime`, so a document review or role
/// approval reaches the app immediately (no screen refresh needed). When
/// realtime is disabled or unavailable the stream stays silent and the normal
/// pull-to-refresh / 30-second badge refresh still applies.
final StreamProvider<AppNotification> notificationCenterProvider =
    StreamProvider<AppNotification>((ref) {
  final AppUser? user = ref.watch(currentUserProvider);
  final sb.SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (user == null || client == null || AppConfig.demoMode) {
    return const Stream<AppNotification>.empty();
  }

  final StreamController<AppNotification> controller =
      StreamController<AppNotification>.broadcast();
  sb.RealtimeChannel? channel;
  if (FeatureFlags.realtimeEnabled) {
    try {
      channel = client
          .channel('user-notifications:${user.id}')
          .onPostgresChanges(
            event: sb.PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            filter: sb.PostgresChangeFilter(
              type: sb.PostgresChangeFilterType.eq,
              column: 'user_id',
              value: user.id,
            ),
            callback: (sb.PostgresChangePayload payload) {
              final Map<String, dynamic> record =
                  Map<String, dynamic>.from(payload.newRecord);
              final AppNotification item = AppNotification.fromMap(record);
              if (item.id.isEmpty) return;
              if (!controller.isClosed) controller.add(item);
              ref.invalidate(notificationsProvider);
            },
          )
          .subscribe();
    } catch (_) {
      channel = null;
    }
  }

  // Light safety net: keeps the unread badge fresh even if a realtime frame
  // was dropped while the device was offline.
  final Timer timer = Timer.periodic(const Duration(seconds: 30), (_) {
    ref.invalidate(notificationsProvider);
  });

  ref.onDispose(() {
    timer.cancel();
    final sb.RealtimeChannel? active = channel;
    if (active != null) unawaited(client.removeChannel(active));
    unawaited(controller.close());
  });
  return controller.stream;
});

/// Listens for live notifications and presents them inside the app (banner)
/// plus as a system/local notification while the app process is alive.
class NotificationHost extends ConsumerWidget {
  const NotificationHost({
    super.key,
    required this.child,
    required this.messengerKey,
    this.onOpen,
  });

  final Widget child;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AsyncValue<AppNotification>>(
      notificationCenterProvider,
      (AsyncValue<AppNotification>? previous, AsyncValue<AppNotification> next) {
        final AppNotification? item = next.valueOrNull;
        if (item == null) return;
        final String type = item.payload['type']?.toString() ?? '';
        if (type == 'document_review' || type == 'role_activated') {
          unawaited(ref.read(authControllerProvider.notifier).refreshProfile());
        }
        unawaited(NotificationService().show(
          title: item.title,
          body: item.body,
          payload: jsonEncode(item.payload),
        ));
        final ScaffoldMessengerState? messenger = messengerKey.currentState;
        if (messenger == null) return;
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            // Above the bottom bar, never on top of it. A notification is
            // worth six seconds of the customer's screen; it is not worth
            // standing on the button that places the order, which is what a
            // zero-margin floating snackbar did on every form.
            margin: const EdgeInsets.fromLTRB(
              AppSpacing.s12,
              0,
              AppSpacing.s12,
              _snackBarLift,
            ),
            duration: const Duration(seconds: 6),
            dismissDirection: DismissDirection.horizontal,
            content: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: messenger.hideCurrentSnackBar,
              child: Row(
                children: <Widget>[
                  const Icon(Icons.notifications_active_rounded, color: Colors.white),
                  AppSpacing.w8,
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.title,
                          style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                        Text(
                          item.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            action: onOpen == null
                ? null
                : SnackBarAction(
                    label: 'عرض',
                    textColor: AppColors.accent,
                    onPressed: () {
                      messenger.hideCurrentSnackBar();
                      onOpen?.call();
                    },
                  ),
          ),
        );
      },
    );
    return child;
  }
}

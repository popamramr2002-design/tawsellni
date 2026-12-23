import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/environment.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/network/supabase_providers.dart';
import 'kitchen_providers.dart';

/// How her order list is being kept current.
enum CookChannelState {
  /// Subscribed to `kitchen_orders` for her kitchen: a new order appears as the
  /// database writes it.
  live,

  /// No channel — no backend, realtime switched off, or the subscribe threw. The
  /// list still refreshes every 25 seconds, so it lags by seconds rather than by
  /// however long the screen has been open.
  polling,
}

/// Keeps her orders current, and tells the screen which way it is doing it.
///
/// The failure this is built against is a realtime channel that stops delivering
/// without saying so: the screen then looks exactly like a kitchen where nobody
/// ordered, and a cook has no reason to doubt it. So the screen is told the mode
/// and shows it, and the poll keeps the data moving either way. A dropped socket
/// costs seconds of delay and a visible line, never a silent empty list.
final AutoDisposeNotifierProviderFamily<CookOrdersChannelController, CookChannelState, String>
    cookOrdersChannelProvider = NotifierProvider.autoDispose
        .family<CookOrdersChannelController, CookChannelState, String>(
  CookOrdersChannelController.new,
);

class CookOrdersChannelController
    extends AutoDisposeFamilyNotifier<CookChannelState, String> {
  /// How often the list is re-read. Short enough that a missed realtime frame
  /// costs her seconds, long enough that a phone on mobile data is not polling
  /// a database every few seconds.
  static const Duration pollInterval = Duration(seconds: 25);

  RealtimeChannel? _channel;
  Timer? _poll;

  @override
  CookChannelState build(String kitchenId) {
    ref.onDispose(_teardown);

    final SupabaseClient? client = ref.watch(supabaseClientProvider);
    final bool canSubscribe =
        client != null && EnvironmentConfig.useBackend && FeatureFlags.realtimeEnabled;

    if (canSubscribe) {
      try {
        _channel = client
            .channel('cook-orders:$kitchenId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'kitchen_orders',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'kitchen_id',
                value: kitchenId,
              ),
              callback: (PostgresChangePayload _) {
                ref.invalidate(cookOrdersProvider(kitchenId));
              },
            )
            .subscribe();
      } catch (error) {
        // The loud half of the failure: a subscribe that throws. A subscribe
        // that succeeds and later goes quiet is covered by the poll below.
        debugPrint('[cook-orders] realtime subscribe failed for $kitchenId: $error');
        _channel = null;
      }
    }

    _poll = Timer.periodic(pollInterval, (Timer _) {
      ref.invalidate(cookOrdersProvider(kitchenId));
    });

    final CookChannelState state =
        _channel == null ? CookChannelState.polling : CookChannelState.live;
    if (state == CookChannelState.polling) {
      debugPrint('[cook-orders] no realtime for $kitchenId — polling every '
          '${pollInterval.inSeconds}s');
    }
    return state;
  }

  void _teardown() {
    _poll?.cancel();
    _poll = null;
    final RealtimeChannel? channel = _channel;
    _channel = null;
    if (channel == null) return;
    final SupabaseClient? client = ref.read(supabaseClientProvider);
    if (client != null) unawaited(client.removeChannel(channel));
  }
}

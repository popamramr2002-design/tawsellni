import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show RTCVideoRenderer;

import '../../../core/config/environment.dart';
import '../../../core/network/supabase_providers.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../order_chat/providers/order_chat_providers.dart';
import '../data/call_engine.dart';
import '../data/call_signaling.dart';
import '../data/demo_order_call_repository.dart';
import '../data/order_call_repository.dart';
import '../data/supabase_order_call_repository.dart';
import '../domain/order_call_models.dart';

/// Demo when there is no project (or `DEMO_MODE`), Supabase otherwise, the same
/// switch every other feature makes.
final Provider<OrderCallRepository> orderCallRepositoryProvider =
    Provider<OrderCallRepository>((Ref ref) {
  final client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(currentUserProvider)?.id;
  if (!EnvironmentConfig.useBackend || client == null || ref.watch(demoModeProvider)) {
    return DemoOrderCallRepository(userId: userId ?? 'demo-me');
  }
  return SupabaseOrderCallRepository(client: client, userId: userId);
});

/// Builds the audio engine for one call.
///
/// A factory rather than a provider holding an engine: an engine owns a
/// microphone and a peer connection, so it belongs to one screen for the length
/// of one call, not to the whole app.
final Provider<CallEngine Function()> callEngineFactoryProvider =
    Provider<CallEngine Function()>((Ref ref) {
  final client = ref.watch(supabaseClientProvider);
  if (!EnvironmentConfig.useBackend || client == null || ref.watch(demoModeProvider)) {
    return () => DemoCallEngine();
  }
  return () => WebRtcCallEngine(
        signaling: SupabaseCallSignaling(client: client),
        renderer: RTCVideoRenderer(),
      );
});

/// The call ringing at me right now, on any order.
///
/// Mounted at the root of the app, not on one screen: a ring that only reaches
/// the person when they happen to have the right order open is a ring that
/// mostly does not arrive.
final StreamProvider<OrderCall?> orderCallIncomingGlobalProvider =
    StreamProvider<OrderCall?>(
  (Ref ref) => ref.watch(orderCallRepositoryProvider).watchIncoming(),
);

/// Every call on this order the caller may read, live.
///
/// `call_records` was outside `supabase_realtime` until the migration beside
/// this file added it, so a ring would have been as invisible as a chat message
/// on a table nobody subscribed to.
final StreamProviderFamily<List<OrderCall>, OrderChatOrder> orderCallsProvider =
    StreamProvider.family<List<OrderCall>, OrderChatOrder>(
  (Ref ref, OrderChatOrder key) =>
      ref.watch(orderCallRepositoryProvider).watch(key.kind, key.orderId),
);

/// The call that is happening right now on this order, if any.
///
/// One at a time: the newest call that is still ringing or connected. A second
/// ringing call on the same order would mean two people each holding a phone
/// and neither able to hear the other.
final ProviderFamily<OrderCall?, OrderChatOrder> orderCallLiveProvider =
    Provider.family<OrderCall?, OrderChatOrder>((Ref ref, OrderChatOrder key) {
  final List<OrderCall>? calls = ref.watch(orderCallsProvider(key)).valueOrNull;
  if (calls == null) return null;
  for (final OrderCall call in calls.reversed) {
    if (call.isLive) return call;
  }
  return null;
});

/// The call ringing at me right now, if one is: what the app answers with the
/// answer and decline buttons rather than a missed call it never showed.
final ProviderFamily<OrderCall?, OrderChatOrder> orderCallIncomingProvider =
    Provider.family<OrderCall?, OrderChatOrder>((Ref ref, OrderChatOrder key) {
  final OrderCall? live = ref.watch(orderCallLiveProvider(key));
  final String? myId = ref.watch(currentUserProvider)?.id;
  if (live == null || myId == null) return null;
  return live.status == OrderCallStatus.ringing && live.isMine(myId) ? live : null;
});

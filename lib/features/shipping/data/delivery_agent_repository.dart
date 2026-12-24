import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/network/supabase_providers.dart';

/// The «مندوب التوصيل» service switch, and nothing else.
///
/// One boolean per account (`delivery_agent_profiles`), written through
/// `set_delivery_service` — the table has no insert or update policy, so the
/// client cannot write it any other way. Who may flip it is decided in the
/// database: a captain or a delivery agent, nobody else.
///
/// A missing row reads as: a delivery agent has the service on (his documents
/// are approved; he should not have to find a switch before his first job), a
/// captain has it off until he chooses it (the service adds work to his day, so
/// it is his decision).
class DeliveryAgentRepository {
  DeliveryAgentRepository({required bool demo, sb.SupabaseClient? client})
      : _demo = demo,
        _client = client;

  final bool _demo;
  final sb.SupabaseClient? _client;

  /// Demo mode answers from memory so a test or a preview build is not blank.
  static bool demoServiceOn = false;

  Future<bool> serviceOn() async {
    if (_demo) return demoServiceOn;
    final sb.SupabaseClient? db = _client;
    if (db == null) return true;
    try {
      final Map<String, dynamic>? row = await db
          .from('delivery_agent_profiles')
          .select('available')
          .maybeSingle();
      if (row == null) return true;
      return row['available'] as bool? ?? true;
    } catch (_) {
      // A read that failed is not "off": hiding a courier's board because the
      // network blipped would stop him from working for no reason.
      return true;
    }
  }

  Future<void> setServiceOn(bool value) async {
    if (_demo) {
      demoServiceOn = value;
      return;
    }
    final sb.SupabaseClient? db = _client;
    if (db == null) return;
    await db.rpc('set_delivery_service', params: <String, dynamic>{
      'p_enabled': value,
    });
  }
}

final Provider<DeliveryAgentRepository> deliveryAgentRepositoryProvider =
    Provider<DeliveryAgentRepository>((ref) {
  return DeliveryAgentRepository(
    demo: ref.watch(demoModeProvider),
    client: ref.watch(supabaseClientProvider),
  );
});

/// What the settings switch and the board read. Null while the answer is in
/// flight.
final FutureProvider<bool> deliveryServiceOnProvider = FutureProvider<bool>((ref) {
  return ref.watch(deliveryAgentRepositoryProvider).serviceOn();
});

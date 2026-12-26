import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/errors/app_exception.dart';
import '../../../core/network/supabase_providers.dart';

/// The «مندوب التوصيل» service switch, and nothing else.
///
/// The switch is one predicate answered by the database. Both directions go
/// through the functions and neither touches the table:
///
///   * read  — `my_delivery_service_on()` reads `delivery_agent_profiles.active`
///     and falls back to the role when there is no row, so a client that never
///     sees the table still gets one answer;
///   * write — `set_delivery_service(p_enabled)`, which is also where "who may
///     flip it" is decided: a verified captain or a verified delivery agent,
///     nobody else.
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
      // One predicate, answered where the column lives. Reading the table here
      // would be a second source of truth for the same switch.
      final Object? answer = await db.rpc('my_delivery_service_on');
      if (answer is bool) return answer;
      if (answer == null) return true;
      return answer.toString() == 'true';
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
    try {
      await db.rpc('set_delivery_service', params: <String, dynamic>{
        'p_enabled': value,
      });
    } catch (error) {
      // `not_eligible` (P0001) is the gate answering, not a fault: the papers
      // are not complete. It reached the courier as «حدث خطأ غير متوقع», which
      // told him nothing and sent him nowhere — while «مستنداتي» in the same
      // app already lists the five documents he owes. The refusal now says what
      // is missing and where to fix it.
      if ('$error'.contains('not_eligible')) {
        throw const AppException(
          'مستنداتك لسه مش مكتملة. كمّل صورة شخصية، وبطاقة الرقم القومي (أمامي وخلفي)، '
          'ورخصة القيادة من «مستنداتي»، وبعد المراجعة تقدر تشغّل الخدمة.',
          code: 'not_eligible',
          cause: null,
        );
      }
      rethrow;
    }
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

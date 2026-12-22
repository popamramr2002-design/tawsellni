import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_providers.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import 'female_only_window.dart';

/// The rider's «سائقات فقط» window and her per-ride widening (0076).
///
/// Kept beside [SafetyRepository] rather than inside it on purpose: the three
/// window columns and `requests.female_only_relaxed` arrive with 0076, and adding
/// them to the shared safety column list would break every safety read on a
/// database where 0076 has not run yet (the same reason the delivery-code switch
/// reads its column separately). Every read here fails soft to `null`, which the
/// UI treats as "no window" — i.e. the plain switch it already understands.
class FemaleOnlyStore {
  const FemaleOnlyStore(this._client, this._userId);

  final SupabaseClient _client;
  final String _userId;

  static const String _columns =
      'female_driver_only, female_only_from, female_only_to, female_only_timezone';

  /// The stored window, or `null` when the columns are not there yet.
  Future<FemaleOnlyWindow?> read() async {
    try {
      final Map<String, dynamic>? row = await _client
          .from('user_safety_settings')
          .select(_columns)
          .eq('user_id', _userId)
          .maybeSingle();
      if (row == null) return FemaleOnlyWindow.off;
      return FemaleOnlyWindow.fromRow(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }

  /// Writes the boolean and the window together so the two cannot disagree.
  Future<void> write(FemaleOnlyWindow window) async {
    await _client.from('user_safety_settings').upsert(
      <String, dynamic>{
        'user_id': _userId,
        ...window.toColumns(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'user_id',
    );
  }

  /// Her choice when no female captain is around: widen this ride, keep the
  /// preference. The database re-checks that she owns the ride and that it is
  /// still open.
  Future<void> relaxRequest(String requestId) async {
    await _client.rpc(
      'relax_female_only',
      params: <String, dynamic>{'p_request_id': requestId},
    );
  }

  /// The server's own answer to "is her window open right now". Used for the
  /// words on the screen only; enforcement lives in SQL.
  Future<bool> isActiveNow() async {
    try {
      final Object? answer = await _client.rpc<dynamic>('female_only_now');
      return answer == true;
    } catch (_) {
      return false;
    }
  }
}

final Provider<FemaleOnlyStore?> femaleOnlyStoreProvider = Provider<FemaleOnlyStore?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(currentUserProvider)?.id;
  if (client == null || userId == null || userId.isEmpty) return null;
  return FemaleOnlyStore(client, userId);
});

/// `null` = 0076 is not applied (or there is no session): callers fall back to
/// the plain `female_driver_only` switch and show no window controls.
final FutureProvider<FemaleOnlyWindow?> femaleOnlyWindowProvider =
    FutureProvider<FemaleOnlyWindow?>((Ref ref) async {
  final FemaleOnlyStore? store = ref.watch(femaleOnlyStoreProvider);
  if (store == null) return null;
  return store.read();
});

/// Rides this session already widened, so the card disappears the moment she
/// taps instead of waiting for a round trip. The database is still the record.
final StateProvider<Set<String>> relaxedRidesProvider =
    StateProvider<Set<String>>((Ref ref) => <String>{});

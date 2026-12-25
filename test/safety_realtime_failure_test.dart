import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/data/supabase_safety_repository.dart';

/// The field bug, as a test.
///
/// The emergency-contacts screen streams the owner's row. The channel
/// authenticates with the session token, and a token that expired while the app
/// was closed is refused when the channel joins — after the REST read has
/// already succeeded. The stream then carried an error, the screen swapped its
/// data for an error view, and the contact appeared and disappeared in the same
/// second under «تحقّق من الاتصال».
///
/// What has to stay true: a realtime error never removes a value that has
/// already been delivered, and the stream keeps listening afterwards.
void main() {
  Map<String, dynamic> row(String name) => <String, dynamic>{
        'user_id': 'u-1',
        'emergency_contacts': <Map<String, dynamic>>[
          <String, dynamic>{'name': name, 'phone': '01000000000', 'relation': 'أخ'},
        ],
        'updated_at': '2026-12-25T05:00:00Z',
      };

  test('a realtime failure does not erase the value already delivered', () async {
    final StreamController<List<Map<String, dynamic>>> rows =
        StreamController<List<Map<String, dynamic>>>();

    final List<SafetySettings> seen = <SafetySettings>[];
    final List<Object> errors = <Object>[];

    final StreamSubscription<SafetySettings> sub =
        SupabaseSafetyRepository.liveSettings(rows.stream).listen(
      seen.add,
      onError: errors.add,
    );

    rows.add(<Map<String, dynamic>>[row('منى')]);
    await Future<void>.delayed(Duration.zero);

    // The channel join is refused: the error arrives after the data.
    rows.addError(StateError('JwtSignatureError: Failed to validate JWT signature'));
    await Future<void>.delayed(Duration.zero);

    // And the screen still shows her, with no error handed to it.
    expect(errors, isEmpty, reason: 'a channel failure must not reach the screen');
    expect(seen, isNotEmpty);
    expect(seen.last.contacts.first.name, 'منى');

    // The stream is still open: a later update still lands.
    rows.add(<Map<String, dynamic>>[row('هدى')]);
    await Future<void>.delayed(Duration.zero);
    expect(seen.last.contacts.first.name, 'هدى');

    await sub.cancel();
    await rows.close();
  });
}

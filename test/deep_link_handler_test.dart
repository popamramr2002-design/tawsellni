import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/deeplink/deep_link_handler.dart';

/// F11.1 — links are untrusted input; only two shapes reach the router.
void main() {
  group('DeepLinkHandler', () {
    test('parses ride and order links', () {
      final DeepLinkTarget? ride =
          DeepLinkHandler.parse(Uri.parse('tawsila://ride/b90e34fc-2271-4b51-9c14'));
      expect(ride, isNotNull);
      expect(ride!.kind, DeepLinkKind.ride);
      expect(ride.route, '/ride/tracking/b90e34fc-2271-4b51-9c14');

      final DeepLinkTarget? order =
          DeepLinkHandler.parse(Uri.parse('tawsila://order/12345'));
      expect(order, isNotNull);
      expect(order!.kind, DeepLinkKind.order);
      expect(order.route, '/orders/12345');
    });

    test('accepts the slash form and rejects a foreign scheme or host', () {
      expect(DeepLinkHandler.parse(Uri.parse('tawsila:///ride/abcd'))?.id, 'abcd');
      expect(DeepLinkHandler.parse(Uri.parse('https://ride/abcd')), isNull);
      expect(DeepLinkHandler.parse(Uri.parse('tawsila://admin/abcd')), isNull);
      expect(DeepLinkHandler.parse(Uri.parse('tawsila://ride')), isNull);
    });

    test('rejects traversal, extra segments and short ids', () {
      expect(DeepLinkHandler.parse(Uri.parse('tawsila://ride/..%2Fadmin')), isNull);
      expect(DeepLinkHandler.parse(Uri.parse('tawsila://ride/abcd/extra')), isNull);
      expect(DeepLinkHandler.parse(Uri.parse('tawsila://ride/ab')), isNull);
      expect(DeepLinkHandler.tryParse(null), isNull);
      expect(DeepLinkHandler.tryParse('  '), isNull);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/utils/json_utils.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';

/// A role is stored as its api value, and the app must read it that way.
///
/// The defect this pins, from his phone: an approved, activated delivery agent
/// was missing from «أدوارك» and still offered as «كن مندوب توصيل», while
/// مستنداتي showed the role approved. `user_roles.role` holds `delivery_agent`;
/// the profile read matched on the Dart name `deliveryAgent`, found nothing, and
/// fell back to `rider` — so the row became a second rider and the role was
/// invisible to every screen that asks `hasRole`.
void main() {
  group('roles are read by the value the database stores', () {
    test('delivery_agent arrives as deliveryAgent, not as a second rider', () {
      final AppUser user = AppUser.fromMap(<String, dynamic>{
        'id': 'user-1',
        'phone': '201000000011',
        'role': 'rider',
        'roles': <dynamic>['rider', 'delivery_agent'],
      });

      expect(user.roles, contains(UserRole.deliveryAgent));
      expect(user.hasRole(UserRole.deliveryAgent), isTrue);
      // The bug's signature: the row silently became another rider.
      expect(user.roles.where((UserRole r) => r == UserRole.rider).length, 1);
      expect(user.roles.length, 2);
    });

    test('every role string still maps to itself', () {
      // The five that already worked must not move, and the sixth is the one
      // that did not.
      const Map<String, UserRole> expected = <String, UserRole>{
        'rider': UserRole.rider,
        'captain': UserRole.captain,
        'artisan': UserRole.artisan,
        'guardian': UserRole.guardian,
        'cook': UserRole.cook,
        'admin': UserRole.admin,
        'delivery_agent': UserRole.deliveryAgent,
      };
      for (final MapEntry<String, UserRole> entry in expected.entries) {
        expect(
          enumByApiValue(
            UserRole.values,
            entry.key,
            UserRole.rider,
            apiValueOf: (UserRole role) => role.apiValue,
          ),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('the single role column is read the same way', () {
      final AppUser user = AppUser.fromMap(<String, dynamic>{
        'id': 'user-1',
        'phone': '201000000011',
        'role': 'delivery_agent',
      });

      expect(user.role, UserRole.deliveryAgent);
      expect(user.isDeliveryAgent, isTrue);
    });

    test('an unknown role still falls back instead of throwing', () {
      expect(
        enumByApiValue(
          UserRole.values,
          'driver_of_sorts',
          UserRole.rider,
          apiValueOf: (UserRole role) => role.apiValue,
        ),
        UserRole.rider,
      );
    });
  });
}

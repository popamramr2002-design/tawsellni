import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/config/roles_offered.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';

void main() {
  tearDown(RolesOffered.resetForTest);

  group('roles offered', () {
    test('reads the operator list, and keeps the picker order', () {
      final Set<UserRole>? parsed =
          RolesOffered.parse(<String, Object?>{'roles': <String>['captain', 'rider']});
      expect(parsed, <UserRole>{UserRole.rider, UserRole.captain});
      RolesOffered.setForTest(parsed!);
      // The stored order is not the display order: the picker's own order wins.
      expect(RolesOffered.enabled, <UserRole>[UserRole.rider, UserRole.captain]);
      expect(RolesOffered.isEnabled(UserRole.cook), isFalse);
    });

    test('a value that says nothing usable keeps every role', () {
      expect(RolesOffered.parse(null), isNull);
      expect(RolesOffered.parse(<String, Object?>{}), isNull);
      expect(RolesOffered.parse(<String, Object?>{'roles': <String>[]}), isNull);
      expect(RolesOffered.parse(<String, Object?>{'roles': <String>['nonsense']}), isNull);
      // The merchant ships dark: it is offered only when the panel says so.
      expect(RolesOffered.enabled.length, RolesOffered.all.length - 1);
      expect(RolesOffered.isEnabled(UserRole.merchant), isFalse);
    });

    test('the delivery agent is spelled the way the database spells it', () {
      final Set<UserRole>? parsed =
          RolesOffered.parse(<String, Object?>{'roles': <String>['delivery_agent']});
      expect(parsed, <UserRole>{UserRole.deliveryAgent});
    });
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';

/// A role's name is never blank.
///
/// The sentence «مطلوب لدور .» on the documents screen needs a role name that
/// renders as nothing. The app's only source for that name is
/// `roleLabel_<name>` in the ARB, and `UserRole.label` falls back to the enum's
/// own name when the key is missing — so a blank value is the one way to get an
/// empty name out of it. This is the class of defect, closed: every key exists,
/// and none of them is blank.
void main() {
  test('every role has a name, and no name is blank', () {
    for (final UserRole role in UserRole.values) {
      final String key = 'roleLabel_${role.name}';
      expect(kArabicStrings.containsKey(key), isTrue,
          reason: '$key is missing from the ARB');
      expect(kArabicStrings[key]!.trim(), isNotEmpty,
          reason: '$key is blank: a sentence that prints it has a hole');
      expect(role.label.trim(), isNotEmpty, reason: '${role.name} has no label');
    }
  });

  test('no label key in the ARB is blank', () {
    // Not only the roles the enum knows: a stale `roleLabel_*` for a role that
    // was removed is the same trap one release later.
    for (final MapEntry<String, String> entry in kArabicStrings.entries) {
      if (!entry.key.startsWith('roleLabel_')) continue;
      expect(entry.value.trim(), isNotEmpty, reason: '${entry.key} is blank');
    }
  });

  test('the sentence that names a role refuses to print without one', () {
    // The rendered form of «مطلوب لدور {roles}.» with an empty list is exactly
    // what he photographed: a space, a full stop, nothing between them. The
    // template cannot prevent that; the caller has to, and this is the caller.
    final String source = File(
      'lib/features/auth/presentation/documents_grouped_view.dart',
    ).readAsStringSync();
    expect(
      source.contains('if (paper.roles.isEmpty && paper.optionalIn.isEmpty)') &&
          source.contains("l10n.t('docRequiredGeneral')"),
      isTrue,
      reason: 'the role sentence lost the guard that stops it printing a hole',
    );
    // A paper nobody requires but some role offers is «اختياري», not «مطلوب»
    // with the role missing — the row was tagged «اختياري» and the line under it
    // said «مطلوب».
    expect(source.contains("l10n.t('documentsOptionalForRoles'"), isTrue,
        reason: 'an optional paper must say it is optional');
  });
}

import 'package:material_ui/material_ui.dart';

import 'locale_controller.dart';

/// Look-up used by the rider-UX surfaces (map picker and phonebook picker).
///
/// The copy itself lives in `lib/l10n/app_ar.arb` and `lib/l10n/app_en.arb` —
/// the two assets [AppLocalizations] loads — so there is no second source of
/// strings here. New code should call `context.l10n.t('key')` directly.
class UxStrings {
  const UxStrings._();

  static String of(BuildContext context, String key) => context.l10n.t(key);
}

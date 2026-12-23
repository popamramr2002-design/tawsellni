import 'package:material_ui/material_ui.dart';

import 'app_text_styles.dart';

/// Backwards-compatible façade over [AppTextStyles].
///
/// Existing screens call `AppTypography.textTheme(...)` and `fontFamily`; both
/// stay valid and now resolve to the Tajawal scale.
class AppTypography {
  const AppTypography._();

  static const String fontFamily = AppTextStyles.fontFamily;

  static TextTheme textTheme(Color primary, Color secondary) => AppTextStyles.textTheme(
        title: primary,
        body: secondary,
        note: secondary,
      );
}

// `material_ui`, like every other widget in the app: it is the library the
// MaterialApp in `main.dart` comes from, and a dialog built from
// `flutter/material` looks for a MaterialLocalizations the app never provides.
import 'package:material_ui/material_ui.dart';

import '../l10n/locale_controller.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// One confirmation dialog for the whole app.
///
/// It exists because a destructive control with no undo needs a question, and a
/// question written inline on every screen drifts: different button order,
/// different words, a red button on one screen and a green one on the next. The
/// cart's two — remove a line, empty the basket — are the first callers.
///
/// Returns true only when the person confirmed. Dismissing the dialog, tapping
/// outside it or pressing back all return null, and every caller treats
/// anything but `true` as "no".
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String? cancelLabel,
  String? confirmKey,
  bool destructive = true,
}) async {
  final bool? answer = await showDialog<bool>(
    context: context,
    builder: (BuildContext inner) => AlertDialog(
      title: Text(title, style: AppTextStyles.h4(AppColors.textPrimary)),
      content: Text(body, style: AppTextStyles.body13(AppColors.textSecondary)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(inner).pop(false),
          child: Text(cancelLabel ?? context.l10n.t('cancel')),
        ),
        FilledButton(
          key: confirmKey == null ? null : ValueKey<String>(confirmKey),
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: AppColors.danger)
              : null,
          onPressed: () => Navigator.of(inner).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return answer ?? false;
}

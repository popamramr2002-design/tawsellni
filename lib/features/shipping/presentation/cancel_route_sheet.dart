import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';

/// The two routes out of a parcel he is carrying — his shape (أ): two buttons at
/// the moment he taps cancel.
///
/// * «رجّع الشحنة» — the parcel goes back to the sender, the sender confirms, and
///   then it returns to the queue and his paid amount comes back in full.
/// * «ألغى وتحمّل القيمة» — the order closes and he bears the parcel's value: if
///   he paid, nothing comes back; if he did not, the value is taken from his
///   balance.
///
/// Returns `'return'`, `'bear'`, or null when he backs out.
Future<String?> showCancelRouteSheet(
  BuildContext context,
  AppLocalizations l10n,
) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.s8,
            ),
            child: Text(l10n.t('courierCancelTitle'), style: AppTextStyles.h3()),
          ),
          ListTile(
            key: const ValueKey<String>('cancel-route-return'),
            leading: Icon(Icons.undo_rounded, color: AppColors.primary),
            title: Text(l10n.t('courierCancelReturnRoute')),
            subtitle: Text(l10n.t('courierCancelReturnRouteHint')),
            onTap: () => Navigator.of(sheetContext).pop('return'),
          ),
          ListTile(
            key: const ValueKey<String>('cancel-route-bear'),
            leading: Icon(Icons.close_rounded, color: AppColors.danger),
            title: Text(l10n.t('courierCancelBearRoute')),
            subtitle: Text(l10n.t('courierCancelBearRouteHint')),
            onTap: () => Navigator.of(sheetContext).pop('bear'),
          ),
          const SizedBox(height: AppSpacing.s16),
        ],
      ),
    ),
  );
}

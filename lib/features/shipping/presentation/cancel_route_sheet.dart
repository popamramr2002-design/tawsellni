import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../domain/entities/shipment_models.dart';
import '../providers/shipment_providers.dart';

/// What he chose: the route, and the reason when the route is a return.
class CancelChoice {
  const CancelChoice(this.route, {this.reason});

  /// `return` or `bear`.
  final String route;

  /// A `shipment_return_reasons.code`, or null when he skipped the list.
  final String? reason;
}

/// The two routes out of a parcel he is carrying — his shape (أ): two buttons at
/// the moment he taps cancel, and then the reason for a return.
///
/// * «رجّع الشحنة» — the parcel goes back to the sender, the sender confirms, and
///   then it returns to the queue and his paid amount comes back in full. This
///   is the route that gets his money back, so it is the visually primary one.
/// * «ألغى وتحمّل القيمة» — the order closes and he bears the parcel's value: if
///   he paid, nothing comes back; if he did not, the value is taken from his
///   balance. Quiet on purpose: it costs him money.
///
/// The reason list comes from `shipment_return_reasons`, which the admin owns,
/// and the fault on the chosen row is what the database decides the freight by.
/// Returns null when he backs out.
Future<CancelChoice?> showCancelRouteSheet(
  BuildContext context,
  AppLocalizations l10n,
) {
  return showModalBottomSheet<CancelChoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    // The sheet takes the theme's surface: half a theme is a bug, and a fixed
    // white sheet on a warm-mocha board read as a different app.
    backgroundColor: AppColors.surface,
    builder: (BuildContext sheetContext) => SafeArea(
      child: _CancelSheet(l10n: l10n),
    ),
  );
}

class _CancelSheet extends ConsumerStatefulWidget {
  const _CancelSheet({required this.l10n});

  final AppLocalizations l10n;

  @override
  ConsumerState<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends ConsumerState<_CancelSheet> {
  bool _choosingReason = false;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = widget.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.s8,
          ),
          child: Text(
            _choosingReason ? l10n.t('courierCancelReasonTitle') : l10n.t('courierCancelTitle'),
            style: AppTextStyles.h3(),
          ),
        ),
        if (_choosingReason) ..._reasonStep(l10n) else ..._routeStep(l10n),
        const SizedBox(height: AppSpacing.s16),
      ],
    );
  }

  List<Widget> _routeStep(AppLocalizations l10n) {
    return <Widget>[
      _RouteRow(
        rowKey: 'cancel-route-return',
        icon: Icons.undo_rounded,
        title: l10n.t('courierCancelReturnRoute'),
        hint: l10n.t('courierCancelReturnRouteHint'),
        // The route that gets his money back leads.
        primary: true,
        tone: AppColors.primary,
        onTap: () => setState(() => _choosingReason = true),
      ),
      const SizedBox(height: AppSpacing.s8),
      _RouteRow(
        rowKey: 'cancel-route-bear',
        icon: Icons.close_rounded,
        title: l10n.t('courierCancelBearRoute'),
        hint: l10n.t('courierCancelBearRouteHint'),
        primary: false,
        tone: AppColors.danger,
        onTap: () => Navigator.of(context).pop(const CancelChoice('bear')),
      ),
    ];
  }

  List<Widget> _reasonStep(AppLocalizations l10n) {
    final AsyncValue<List<ShipmentReturnReason>> reasons =
        ref.watch(returnReasonsProvider);
    return <Widget>[
      reasons.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, __) => _skipRow(l10n),
        data: (List<ShipmentReturnReason> list) {
          if (list.isEmpty) return _skipRow(l10n);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final ShipmentReturnReason reason in list)
                ListTile(
                  key: ValueKey<String>('cancel-reason-${reason.code}'),
                  title: Text(reason.label, style: AppTextStyles.h4()),
                  // The fault is shown, because it is what decides whether the
                  // freight comes to him: he should not have to guess.
                  subtitle: Text(
                    reason.isOutside
                        ? l10n.t('courierCancelReasonOutside')
                        : l10n.t('courierCancelReasonMine'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.of(context)
                      .pop(CancelChoice('return', reason: reason.code)),
                ),
              _skipRow(l10n),
            ],
          );
        },
      ),
    ];
  }

  Widget _skipRow(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.md,
        AppSpacing.s4,
        AppSpacing.md,
        0,
      ),
      child: TextButton(
        key: const ValueKey<String>('cancel-reason-skip'),
        onPressed: () =>
            Navigator.of(context).pop(const CancelChoice('return')),
        child: Text(l10n.t('courierCancelReasonSkip')),
      ),
    );
  }
}

/// A row he presses: its own surface, a border, and a chevron that says the
/// press goes somewhere.
class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.rowKey,
    required this.icon,
    required this.title,
    required this.hint,
    required this.primary,
    required this.tone,
    required this.onTap,
  });

  final String rowKey;
  final IconData icon;
  final String title;
  final String hint;
  final bool primary;
  final Color tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color border = primary ? tone.withValues(alpha: 0.55) : AppColors.border;
    final Color fill = primary ? tone.withValues(alpha: 0.07) : AppColors.surface;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.md,
        AppSpacing.s4,
        AppSpacing.md,
        0,
      ),
      child: Material(
        color: fill,
        borderRadius: AppRadius.mdAll,
        child: InkWell(
          key: ValueKey<String>(rowKey),
          onTap: onTap,
          borderRadius: AppRadius.mdAll,
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.s12),
            decoration: BoxDecoration(
              border: Border.all(color: border, width: primary ? 1.4 : 1),
              borderRadius: AppRadius.mdAll,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(icon, size: 20, color: tone),
                const SizedBox(width: AppSpacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: (primary ? AppTextStyles.h3(tone) : AppTextStyles.h4())
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                      AppSpacing.h4,
                      Text(
                        hint,
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_left_rounded, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/kitchen_models.dart';
import '../../providers/kitchen_providers.dart';

/// The one entry point for the other side of the marketplace.
///
/// It used to be a button that always said «افتحي مطبخك», which was a lie for
/// every woman who already had a kitchen or an application under review — and
/// the app showed it to them anyway, because nothing read her state. Now the
/// button is whatever her state actually is:
///
///   none      → «افتحي مطبخك», the way in
///   pending   → the date she applied and what happens next
///   approved  → her kitchen's name, opening her own panel (orders and menu)
///   rejected  → the operator's note and a way to fix it and resend
///
/// Three rules it keeps, all of them the same rule:
///   * the state is read once, before anything is drawn, so the start button
///     never flashes for a user who has a kitchen;
///   * a read that fails is a failure, not a `none` — falling back to the start
///     button would be wrong for exactly the users who have one;
///   * one source: `my_kitchen_status()`, the same tables the panel and the
///     storefront read.
class KitchenOwnerEntry extends ConsumerWidget {
  const KitchenOwnerEntry({super.key, this.compact = false});

  /// The empty-state variant draws a centred block; the footer variant draws a
  /// single row. Same states, same source.
  final bool compact;

  static const String loadingKey = 'kitchen-owner-loading';
  static const String pendingKey = 'kitchen-owner-pending';
  static const String approvedKey = 'kitchen-owner-approved';
  static const String approvedUnlinkedKey = 'kitchen-owner-approved-unlinked';
  static const String rejectedKey = 'kitchen-owner-rejected';
  static const String errorKey = 'kitchen-owner-error';
  static const String startKey = 'kitchen-owner-start';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<KitchenOwnerStatus> status =
        ref.watch(kitchenOwnerStatusProvider);

    return status.when(
      // Neutral: a quiet line where the button will be. Never the start CTA.
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
        child: Center(
          child: SizedBox(
            key: const ValueKey<String>(loadingKey),
            height: 18,
            width: 18,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: AppColors.primary),
          ),
        ),
      ),
      error: (Object error, StackTrace _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
        child: Column(
          key: const ValueKey<String>(errorKey),
          children: <Widget>[
            Text(
              context.l10n.t('kitchenOwnerUnavailable'),
              textAlign: TextAlign.center,
              style: AppTextStyles.body13(AppColors.textSecondary),
            ),
            TextButton(
              onPressed: () => ref.invalidate(kitchenOwnerStatusProvider),
              child: Text(context.l10n.t('kitchenOwnerRetry')),
            ),
          ],
        ),
      ),
      data: (KitchenOwnerStatus value) => switch (value.state) {
        KitchenOwnerState.none => _StartButton(compact: compact),
        KitchenOwnerState.pending => _Pending(status: value),
        KitchenOwnerState.approved => _Approved(status: value),
        KitchenOwnerState.rejected => _Rejected(status: value),
      },
    );
  }
}

class _StartButton extends StatelessWidget {
  const _StartButton({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      // Inside the storefront's invite card. The invitation is the card's own
      // words — what she gets — and the button under them is the door. Both
      // only appear for a woman who has not started: for anyone else the entry
      // draws her state instead, and the invitation would be a lie.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('kitchenInviteTitle'),
            style: AppTextStyles.h3(AppColors.textPrimary),
          ),
          AppSpacing.h4,
          Text(
            context.l10n.t('kitchenInviteBody'),
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
          AppSpacing.h12,
          FilledButton.icon(
            key: const ValueKey<String>(KitchenOwnerEntry.startKey),
            onPressed: () => context.pushCookApply(),
            icon: const Icon(Icons.soup_kitchen_rounded, size: 18),
            label: Text(context.l10n.t('kitchenOpenKitchen')),
          ),
        ],
      );
    }
    return Center(
      child: TextButton.icon(
        key: const ValueKey<String>(KitchenOwnerEntry.startKey),
        onPressed: () => context.pushCookApply(),
        icon: const Icon(Icons.soup_kitchen_rounded, size: 18),
        label: Text(context.l10n.t('kitchenOpenKitchen')),
      ),
    );
  }
}

class _Pending extends StatelessWidget {
  const _Pending({required this.status});

  final KitchenOwnerStatus status;

  @override
  Widget build(BuildContext context) {
    // `Dates`, not `MaterialLocalizations`: the date carries digits, and the
    // digits follow the numeral system the owner published. MaterialLocalizations
    // printed ٢١ for a locale the app shows as 21.
    final String date =
        status.submittedAt == null ? '' : Dates.dayYear(status.submittedAt!);
    return _Card(
      keyValue: KitchenOwnerEntry.pendingKey,
      icon: Icons.hourglass_top_rounded,
      color: AppColors.warningBg,
      title: context.l10n.t('kitchenOwnerPendingTitle'),
      body: context.l10n
          .t('kitchenOwnerPendingBody', <String, Object?>{'date': date}),
    );
  }
}

class _Approved extends StatelessWidget {
  const _Approved({required this.status});

  final KitchenOwnerStatus status;

  @override
  Widget build(BuildContext context) {
    // Approved but not linked to an account yet: a button that opens nothing is
    // worse than a sentence that says what is missing.
    if (!status.hasKitchen) {
      return _Card(
        keyValue: KitchenOwnerEntry.approvedUnlinkedKey,
        icon: Icons.soup_kitchen_rounded,
        color: AppColors.successBg,
        title: context.l10n.t('kitchenApprovedUnlinkedTitle'),
        body: context.l10n.t('kitchenApprovedUnlinkedBody'),
      );
    }
    return Center(
      child: FilledButton.icon(
        key: const ValueKey<String>(KitchenOwnerEntry.approvedKey),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.secondary,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 44),
        ),
        // Her management screens, not the customer's view of her kitchen: the
        // storefront page shows dishes to a customer, with no way to run a
        // kitchen. `/cook` is hers — the guard lets an approved owner in.
        onPressed: () => context.pushCook(),
        icon: const Icon(Icons.soup_kitchen_rounded, size: 18),
        label: Text(
          status.kitchenName == null || status.kitchenName!.isEmpty
              ? context.l10n.t('kitchenOwnerApproved')
              : status.kitchenName!,
          style: AppTextStyles.h4(Colors.white),
        ),
      ),
    );
  }
}

class _Rejected extends StatelessWidget {
  const _Rejected({required this.status});

  final KitchenOwnerStatus status;

  @override
  Widget build(BuildContext context) {
    final String note = (status.note ?? '').trim();
    return _Card(
      keyValue: KitchenOwnerEntry.rejectedKey,
      icon: Icons.report_gmailerrorred_rounded,
      color: AppColors.dangerBg,
      title: context.l10n.t('kitchenOwnerRejectedTitle'),
      body: note.isEmpty
          ? null
          : context.l10n
              .t('kitchenOwnerRejectedBody', <String, Object?>{'note': note}),
      action: TextButton(
        onPressed: () => context.pushCookApply(),
        child: Text(context.l10n.t('kitchenOwnerResubmit')),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.keyValue,
    required this.icon,
    required this.color,
    required this.title,
    this.body,
    this.action,
  });

  final String keyValue;
  final IconData icon;
  final Color color;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey<String>(keyValue),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
          color: color, borderRadius: BorderRadius.circular(AppSpacing.s12)),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: AppColors.textPrimary),
          AppSpacing.w8,
          Expanded(
            child: Column(
              // `min`, because this card is drawn inside loose constraints in
              // the storefront footer and a Column that fills them turns a
              // three-line sentence into a full-screen coloured box. The render
              // showed exactly that: one hourglass floating in 700 empty points.
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppTextStyles.h4(AppColors.textPrimary)),
                if (body != null && body!.isNotEmpty) ...<Widget>[
                  AppSpacing.h2,
                  Text(body!,
                      style: AppTextStyles.caption11(AppColors.textSecondary)),
                ],
                if (action != null) action!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

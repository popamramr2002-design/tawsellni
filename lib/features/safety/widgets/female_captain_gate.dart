import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/data/gender_verification_repository.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';

/// The gate in front of «سائقات فقط» — his words (2026-12-25):
///
///   «لما راكب يطلب كابتن انثى ويفعل الخيار من شاشة الاعدادات وهو مش موثق انة
///    انثى تظهر لة رسالة بناة يجب توثيق النوع كاثنى وتفتح وزر رفع المستندات
///    وزر الغاء»
///
/// So: the switch does not move. A message says the gender has to be verified as
/// female, and it carries two buttons — one to the real upload, one to cancel.
/// Cancel leaves the switch off.
///
/// The papers are the ones that already exist for this requirement: the national
/// ID front and back plus a selfie, uploaded through [GenderVerificationScreen]
/// and approved by the admin in the panel. This file adds no second paper path
/// and no second table — it reads `gender_verifications` through the repository
/// the verification screen itself writes.
enum FemaleCaptainGateState {
  /// A verified female account: the switch is hers to turn on.
  allowed,

  /// Papers submitted, waiting for the admin.
  pending,

  /// The admin rejected the last request; the reason is shown and she can
  /// upload again.
  rejected,

  /// No request yet, or none that is still open.
  unverified,
}

/// What she chose in the message.
enum FemaleCaptainGateChoice { upload, cancel }

/// The gate's state for one account, from the two facts that decide it.
///
/// `users.gender_verified` is the admin's approval, so it alone is not enough: a
/// declared female who was never approved is exactly the person this gate exists
/// for.
FemaleCaptainGateState femaleCaptainGateState({
  required AppUser? user,
  GenderVerification? verification,
}) {
  if (user != null && user.isFemale && user.genderVerified) {
    return FemaleCaptainGateState.allowed;
  }
  if (verification != null && verification.isPending) {
    return FemaleCaptainGateState.pending;
  }
  if (verification != null && verification.isRejected) {
    return FemaleCaptainGateState.rejected;
  }
  return FemaleCaptainGateState.unverified;
}

/// True only for the account that may ask for a female captain.
bool isVerifiedFemale(AppUser? user) => user != null && user.isFemale && user.genderVerified;

/// Shows the message. Returns [FemaleCaptainGateChoice.cancel] when dismissed,
/// which is the same answer as tapping إلغاء: nothing changes.
Future<FemaleCaptainGateChoice> showFemaleCaptainGate(
  BuildContext context, {
  required FemaleCaptainGateState state,
  String? reason,
}) async {
  final FemaleCaptainGateChoice? choice = await showDialog<FemaleCaptainGateChoice>(
    context: context,
    builder: (BuildContext dialogContext) =>
        FemaleCaptainGateDialog(state: state, reason: reason),
  );
  return choice ?? FemaleCaptainGateChoice.cancel;
}

/// The message itself. A [Dialog] rather than an `AlertDialog` because the two
/// buttons are full-width and stacked: at 390 the Arabic labels and the body do
/// not fit two buttons side by side.
class FemaleCaptainGateDialog extends StatelessWidget {
  const FemaleCaptainGateDialog({super.key, required this.state, this.reason});

  final FemaleCaptainGateState state;

  /// `gender_verifications.reject_reason`, when the admin gave one.
  final String? reason;

  static const String dialogKey = 'female-captain-gate';
  static const String uploadKey = 'female-captain-gate-upload';
  static const String cancelKey = 'female-captain-gate-cancel';
  static const String titleKey = 'female-captain-gate-title';
  static const String bodyKey = 'female-captain-gate-body';

  @override
  Widget build(BuildContext context) {
    final String title = switch (state) {
      FemaleCaptainGateState.pending => context.l10n.t('femaleCaptainGatePendingTitle'),
      FemaleCaptainGateState.rejected => context.l10n.t('femaleCaptainGateRejectedTitle'),
      FemaleCaptainGateState.allowed ||
      FemaleCaptainGateState.unverified =>
        context.l10n.t('femaleCaptainGateTitle'),
    };
    final String body = switch (state) {
      FemaleCaptainGateState.pending => context.l10n.t('femaleCaptainGatePendingBody'),
      FemaleCaptainGateState.rejected => context.l10n.t(
          'femaleCaptainGateRejectedBody',
          <String, Object?>{'reason': reason ?? context.l10n.t('gvUnclearPhoto')},
        ),
      FemaleCaptainGateState.allowed ||
      FemaleCaptainGateState.unverified =>
        context.l10n.t('femaleCaptainGateBody'),
    };
    final Color tone = switch (state) {
      FemaleCaptainGateState.pending => AppColors.warning,
      FemaleCaptainGateState.rejected => AppColors.danger,
      FemaleCaptainGateState.allowed ||
      FemaleCaptainGateState.unverified =>
        AppColors.primary,
    };
    final IconData icon = switch (state) {
      FemaleCaptainGateState.pending => Icons.hourglass_top_rounded,
      FemaleCaptainGateState.rejected => Icons.error_outline_rounded,
      FemaleCaptainGateState.allowed ||
      FemaleCaptainGateState.unverified =>
        Icons.female_rounded,
    };

    return Dialog(
      key: const ValueKey<String>(dialogKey),
      insetPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.s20, vertical: AppSpacing.s24),
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.xlAll),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: 0.12),
                    borderRadius: AppRadius.mdAll,
                  ),
                  child: Icon(icon, size: 21, color: tone),
                ),
                AppSpacing.w12,
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.s8),
                    child: Text(
                      title,
                      key: const ValueKey<String>(titleKey),
                      style: AppTextStyles.h4(AppColors.textPrimary),
                    ),
                  ),
                ),
              ],
            ),
            AppSpacing.h12,
            Text(
              body,
              key: const ValueKey<String>(bodyKey),
              style: AppTextStyles.body13(AppColors.textSecondary),
            ),
            AppSpacing.h16,
            AppButton(
              key: const ValueKey<String>(uploadKey),
              label: context.l10n.t('femaleCaptainGateUpload'),
              icon: Icons.upload_file_rounded,
              onPressed: () => Navigator.of(context).pop(FemaleCaptainGateChoice.upload),
            ),
            AppSpacing.h8,
            TextButton(
              key: const ValueKey<String>(cancelKey),
              onPressed: () => Navigator.of(context).pop(FemaleCaptainGateChoice.cancel),
              child: Text(context.l10n.t('femaleCaptainGateCancel')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Runs the whole gate for one attempt to turn the switch on.
///
/// Returns `true` only when the account may have the switch on right now — a
/// verified female, either before the message or after an approval that landed
/// while she was uploading. Every other answer returns `false`, so the caller
/// leaves the switch off: the option must never look on while it cannot be
/// honoured.
Future<bool> ensureFemaleCaptainAllowed(BuildContext context, WidgetRef ref) async {
  if (isVerifiedFemale(ref.read(currentUserProvider))) return true;

  // Read the request's status so the message can say «تحت المراجعة» instead of
  // asking her to upload the same papers a second time. A failed read is not a
  // reason to open the switch: the message falls back to "not verified".
  GenderVerification? verification;
  try {
    verification = await ref.read(genderVerificationRepositoryProvider).mine();
  } catch (_) {
    verification = null;
  }
  if (!context.mounted) return false;

  final FemaleCaptainGateChoice choice = await showFemaleCaptainGate(
    context,
    state: femaleCaptainGateState(user: ref.read(currentUserProvider), verification: verification),
    reason: verification?.rejectReason,
  );
  if (choice != FemaleCaptainGateChoice.upload || !context.mounted) return false;

  // The real upload for this requirement: national ID front + back + selfie,
  // reviewed by the admin. The screen pops itself after it submits, which is how
  // we come back to the switch.
  await context.push(AppRoutes.verifyIdentity);
  if (!context.mounted) return false;

  try {
    await ref.read(authControllerProvider.notifier).refreshProfile();
  } catch (_) {
    // The refresh is what lets an approval that landed meanwhile open the
    // switch. A failed read leaves it closed, which is the safe side.
  }
  if (!context.mounted) return false;

  if (isVerifiedFemale(ref.read(currentUserProvider))) {
    showAppSnack(context, context.l10n.t('femaleCaptainGateVerified'));
    return true;
  }
  GenderVerification? after;
  try {
    after = await ref.read(genderVerificationRepositoryProvider).mine();
  } catch (_) {
    after = null;
  }
  if (context.mounted && (after?.isPending ?? false)) {
    showAppSnack(context, context.l10n.t('femaleCaptainGateStillPending'));
  }
  return false;
}

/// The line under the switch when the stored preference is on for an account
/// that is not a verified female (a row written before this gate existed, or by
/// the API directly). The switch stays as stored — the database really does read
/// it — but it cannot be silent about the missing verification.
class FemaleCaptainLockedNote extends StatelessWidget {
  const FemaleCaptainLockedNote({super.key, required this.onVerify});

  final VoidCallback onVerify;

  static const String noteKey = 'female-captain-locked-note';
  static const String verifyKey = 'female-captain-locked-verify';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 46, bottom: AppSpacing.s8),
      child: Row(
        children: <Widget>[
          Icon(Icons.lock_outline_rounded, size: 15, color: AppColors.warning),
          AppSpacing.w4,
          Expanded(
            child: Text(
              // The same words as the gate's own title: one sentence for one
              // fact, so the screen does not grow a second wording for it.
              context.l10n.t('femaleCaptainGateTitle'),
              key: const ValueKey<String>(noteKey),
              style: AppTextStyles.caption11(AppColors.warning),
            ),
          ),
          TextButton(
            key: const ValueKey<String>(verifyKey),
            onPressed: onVerify,
            child: Text(context.l10n.t('femaleCaptainGateVerify')),
          ),
        ],
      ),
    );
  }
}

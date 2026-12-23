import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../l10n/locale_controller.dart';
import '../router/routes.dart';
import '../theme/app_spacing.dart';
import 'state_views.dart';

/// What a screen behind an account says to somebody who has no account.
///
/// The wallet, the notifications list and «شكاويك السابقة» used to run their
/// queries anyway. Signed out, every one of them failed, and what a visitor saw
/// was «حدث خطأ غير متوقع» with a retry button that could never work — the app
/// blaming itself for a state it knew about. This says the true thing instead,
/// and offers the one action that changes it.
class SignInRequired extends StatelessWidget {
  const SignInRequired({super.key, required this.title, this.message});

  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: EmptyState(
          icon: Icons.lock_outline_rounded,
          title: title,
          message: message ?? context.l10n.t('signInRequiredBody'),
          actionLabel: context.l10n.t('authSignIn'),
          onAction: () => context.go(AppRoutes.login),
        ),
      ),
    );
  }
}

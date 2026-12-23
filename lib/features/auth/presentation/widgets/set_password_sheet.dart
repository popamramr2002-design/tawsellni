import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/app_exception.dart';
import '../../../../core/format/numbers.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../domain/login_rules.dart';
import '../providers/auth_controller.dart';
import 'digit_secret_field.dart';

/// Offers to choose the password, right after a code has been verified.
///
/// This is where the password is set: the code is also how an account is created
/// (`verify-otp` makes it on the first one), so there is no separate sign-up step
/// to hang it on, and this is the one moment we know the person holds the number.
/// The sheet is skippable on purpose — an account that never chooses a password
/// must still be able to sign in, and being forced through a form at the door is
/// how people give up.
///
/// Returns true when a password was saved.
Future<bool> showSetPasswordSheet(BuildContext context) async {
  final bool? saved = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    isDismissible: true,
    builder: (BuildContext sheetContext) => const _SetPasswordSheet(),
  );
  return saved ?? false;
}

class _SetPasswordSheet extends ConsumerStatefulWidget {
  const _SetPasswordSheet();

  @override
  ConsumerState<_SetPasswordSheet> createState() => _SetPasswordSheetState();
}

class _SetPasswordSheetState extends ConsumerState<_SetPasswordSheet> {
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {}));
    _confirm.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? get _problem {
    if (_password.text.isEmpty) return null;
    final PasswordProblem? problem = LoginRules.passwordProblem(_password.text);
    switch (problem) {
      case null:
        return null;
      case PasswordProblem.empty:
        return context.l10n.t('authPasswordDigits', <String, Object?>{
          'n': Numbers.number(LoginRules.passwordLength),
        });
      case PasswordProblem.wrongLength:
        return context.l10n.t('authPasswordWrongLength', <String, Object?>{
          'n': Numbers.number(LoginRules.passwordLength),
        });
      case PasswordProblem.repeated:
        return context.l10n.t('authPasswordRepeated');
      case PasswordProblem.sequence:
        return context.l10n.t('authPasswordSequence');
    }
  }

  bool get _canSave =>
      LoginRules.passwordProblem(_password.text) == null &&
      _confirm.text == _password.text &&
      !_saving;

  Future<void> _save() async {
    if (!_canSave) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).setPassword(_password.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = AppErrors.message(error, context.l10n));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool mismatch = _confirm.text.isNotEmpty && _confirm.text != _password.text;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.lg,
          right: AppSpacing.lg,
          top: AppSpacing.lg,
          bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              context.l10n.t('authSetPasswordTitle'),
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            AppSpacing.h8,
            Text(
              context.l10n.t('authSetPasswordBody'),
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            AppSpacing.h16,
            DigitSecretField(
              controller: _password,
              length: LoginRules.passwordLength,
              textInputKey: const ValueKey<String>('set-password'),
              enabled: !_saving,
              autofocus: true,
              errorText: _problem,
            ),
            AppSpacing.h12,
            DigitSecretField(
              controller: _confirm,
              length: LoginRules.passwordLength,
              textInputKey: const ValueKey<String>('set-password-confirm'),
              enabled: !_saving,
              label: context.l10n.t('authSetPasswordConfirm'),
              errorText: mismatch ? context.l10n.t('authPasswordMismatch') : null,
            ),
            if (_error != null) ...<Widget>[
              AppSpacing.h12,
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger),
              ),
            ],
            AppSpacing.h20,
            AppButton(
              key: const ValueKey<String>('set-password-save'),
              label: context.l10n.t('authSetPasswordSave'),
              loading: _saving,
              onPressed: _canSave ? _save : null,
              icon: Icons.check_rounded,
            ),
            AppSpacing.h8,
            TextButton(
              key: const ValueKey<String>('set-password-later'),
              onPressed: _saving ? null : () => Navigator.of(context).pop(false),
              child: Text(context.l10n.t('authSetPasswordLater')),
            ),
          ],
        ),
      ),
    );
  }
}

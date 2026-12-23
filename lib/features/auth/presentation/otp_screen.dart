import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/bidi.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/auth_repository.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';
import 'providers/auth_flow_providers.dart';
import 'widgets/lockout_notice.dart';
import 'widgets/otp_input.dart';
import 'widgets/set_password_sheet.dart';

class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key});

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final GlobalKey<OtpInputState> _inputKey = GlobalKey<OtpInputState>();
  Timer? _timer;

  /// The resend countdown. `request-otp` returns `resend_after` and the
  /// repository falls back to [AppConfig.otpResendSeconds], so the literal 45
  /// that used to sit here and in `_startTimer` was a third copy of a number the
  /// server owns.
  int _secondsLeft = AppConfig.otpResendSeconds;
  bool _loading = false;
  bool _hasError = false;
  String? _error;
  /// Wrong codes one issued code survives. The sentence on this screen says this
  /// number, so it reads the constant instead of repeating it — and the server
  /// enforces the same one (`OTP_MAX_CODE_ATTEMPTS` in `_shared/login_guard.ts`).
  static const int _maxAttempts = AppConfig.codeAttempts;

  int _attempts = 0;

  /// Seconds left on a temporary lockout, ticking down; 0 means not locked.
  int _lockSeconds = 0;
  Timer? _lockTimer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _secondsLeft = AppConfig.otpResendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (!mounted) return;
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lockTimer?.cancel();
    super.dispose();
  }

  /// The wait the server asked for, counted down on screen.
  void _startLockout(int seconds) {
    if (seconds <= 0) return;
    _lockTimer?.cancel();
    setState(() => _lockSeconds = seconds);
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_lockSeconds <= 1) {
        timer.cancel();
        setState(() => _lockSeconds = 0);
      } else {
        setState(() => _lockSeconds--);
      }
    });
  }

  Future<void> _verify(String code) async {
    final PendingOtp? pending = ref.read(pendingOtpProvider);
    if (pending == null) {
      context.go(AppRoutes.login);
      return;
    }
    if (code.length != AppConfig.otpLength || _loading || _lockSeconds > 0) return;
    setState(() {
      _loading = true;
      _hasError = false;
      _error = null;
    });
    try {
      final OtpVerifyResult result =
          await ref.read(authControllerProvider.notifier).verifyOtp(
                phone: pending.phone,
                code: code,
                channel: pending.channel,
              );
      final AppUser user = result.user;
      if (!mounted) return;
      // A first sign-in has no password yet: offer to choose one here, where the
      // person has just proved they hold the number. Skipping it changes nothing —
      // the code stays a way in, and the login screen can point at this path.
      if (!result.passwordSet) {
        final bool saved = await showSetPasswordSheet(context);
        if (!mounted) return;
        if (saved) {
          showAppSnack(context, context.l10n.t('authSetPasswordSaved'));
        }
      }
      if (!mounted) return;
      // Router redirect takes over based on role / onboarding state.
      if (user.needsRoleSelection) {
        context.go(AppRoutes.role);
      } else {
        context.go(user.isCaptain ? AppRoutes.captainHome : AppRoutes.home);
      }
    } on AppException catch (error) {
      if (!mounted) return;
      _attempts++;
      _inputKey.currentState?.clear();
      if (error.code == 'too_many_attempts') {
        // The code is dead too: waiting out the lock and retrying the same code
        // would be refused. The notice says how long, and the resend link is the
        // way forward.
        setState(() {
          _hasError = false;
          _error = null;
        });
        _startLockout(error.retryAfterSeconds ?? 900);
        return;
      }
      setState(() {
        _hasError = true;
        if (error.code == 'code_exhausted') {
          _error = context.l10n.t('authCodeExhausted', <String, Object?>{
            'n': Numbers.number(_maxAttempts),
          });
        } else if (error.attemptsLeft != null && error.attemptsLeft! > 0) {
          _error = '${AppErrors.message(error, context.l10n)} '
              '${context.l10n.t('authLoginAttemptsLeft', <String, Object?>{
                'n': Numbers.number(error.attemptsLeft!),
              })}';
        } else {
          _error = AppErrors.message(error, context.l10n);
        }
      });
      if (_attempts >= _maxAttempts) _startTimer();
    } catch (error) {
      if (!mounted) return;
      _attempts++;
      setState(() {
        _hasError = true;
        _error = AppErrors.message(error, context.l10n);
      });
      _inputKey.currentState?.clear();
      if (_attempts >= _maxAttempts) _startTimer();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Channel names live in the ARB, not on the enum: the enum is data, the
  /// wording is presentation.
  String _channelName(OtpChannel channel) =>
      context.l10n.t(channel == OtpChannel.whatsapp ? 'channelWhatsapp' : 'channelSms');

  Future<void> _resend() async {
    final PendingOtp? pending = ref.read(pendingOtpProvider);
    if (pending == null) return;
    setState(() => _loading = true);
    try {
      final OtpRequestResult result = await ref
          .read(authControllerProvider.notifier)
          .requestOtp(pending.phone, pending.channel);
      if (!mounted) return;
      ref.read(pendingOtpProvider.notifier).state = PendingOtp(
        phone: pending.phone,
        channel: pending.channel,
        debugCode: result.debugCode,
        manual: result.manual,
      );
      _inputKey.currentState?.clear();
      setState(() {
        _hasError = false;
        _error = null;
        _attempts = 0;
      });
      _startTimer();
      showAppSnack(
        context,
        context.l10n.t(
          result.manual ? 'authOtpManualResent' : 'authOtpSentNew',
          <String, Object?>{'channel': _channelName(pending.channel)},
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = AppErrors.message(error, context.l10n));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changeChannel() async {
    final PendingOtp? pending = ref.read(pendingOtpProvider);
    if (pending == null || pending.manual) return;
    final OtpChannel next =
        pending.channel == OtpChannel.whatsapp ? OtpChannel.sms : OtpChannel.whatsapp;
    setState(() => _loading = true);
    try {
      await ref.read(authControllerProvider.notifier).requestOtp(pending.phone, next);
      await ref.read(otpPreferencesProvider).save(next);
      if (!mounted) return;
      ref.read(pendingOtpProvider.notifier).state = PendingOtp(
        phone: pending.phone,
        channel: next,
      );
      _inputKey.currentState?.clear();
      _startTimer();
      showAppSnack(
        context,
        context.l10n.t('authOtpSentVia', <String, Object?>{'channel': _channelName(next)}),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = AppErrors.message(error, context.l10n));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final PendingOtp? pending = ref.watch(pendingOtpProvider);
    final bool canResend = _secondsLeft == 0 && !_loading;
    final ButtonStyle linkStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
      minimumSize: const Size(0, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: theme.textTheme.labelMedium,
    );

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.s8,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      height: 64,
                      width: 64,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        pending?.channel == OtpChannel.sms
                            ? Icons.sms_rounded
                            : Icons.chat_rounded,
                        size: 30,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  AppSpacing.h16,
                  Text(
                    context.l10n.t('authOtpTitle'),
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.h8,
                  Text(
                    (pending?.manual ?? false)
                        ? context.l10n.t('authOtpManualSubtitle', <String, Object?>{
                            'phone': ltrIsolate(PhoneUtils.pretty(pending?.phone ?? '')),
                          })
                        : context.l10n.t('authOtpSubtitle', <String, Object?>{
                            'channel': pending == null
                                ? context.l10n.t('channelWhatsapp')
                                : _channelName(pending.channel),
                            'phone': ltrIsolate(PhoneUtils.pretty(pending?.phone ?? '')),
                            'n': Numbers.number(AppConfig.otpLength),
                          }),
                    style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  if (pending?.manual ?? false) ...<Widget>[
                    AppSpacing.h16,
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s12,
                        vertical: AppSpacing.s10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: AppRadius.mdAll,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Icon(
                            Icons.chat_rounded,
                            size: 18,
                            color: AppColors.primaryDark,
                          ),
                          AppSpacing.w8,
                          Expanded(
                            child: Text(
                              context.l10n.t('authOtpManualNotice'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.primaryDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  AppSpacing.h32,
                  OtpInput(
                    key: _inputKey,
                    hasError: _hasError,
                    onCompleted: _verify,
                  ),
                  if (_error != null) ...<Widget>[
                    AppSpacing.h12,
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger),
                    ),
                  ],
                  if (_lockSeconds > 0) ...<Widget>[
                    AppSpacing.h12,
                    LockoutNotice(remainingSeconds: _lockSeconds),
                  ],
                  AppSpacing.h24,
                  if (_loading)
                    const Center(child: CircularProgressIndicator())
                  else
                    AppButton(
                      label: context.l10n.t('confirm'),
                      onPressed: _lockSeconds > 0
                          ? null
                          : () => _verify(_inputKey.currentState?.code ?? ''),
                      icon: Icons.check_rounded,
                    ),
                  AppSpacing.h16,
                  Center(
                    child: Text(
                      canResend
                          ? context.l10n.t('authOtpNoCode')
                          : context.l10n.t('authOtpResendIn', <String, Object?>{
                              'seconds': _secondsLeft,
                            }),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  AppSpacing.h8,
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.s4,
                    children: <Widget>[
                      TextButton(
                        style: linkStyle,
                        onPressed: canResend && _lockSeconds == 0 ? _resend : null,
                        child: Text(context.l10n.t('authOtpResend')),
                      ),
                      // Manual mode has one channel only: the owner sends the
                      // code over WhatsApp, so switching to SMS would do nothing.
                      if (!(pending?.manual ?? false)) ...<Widget>[
                        Text(
                          '•',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        TextButton(
                          style: linkStyle,
                          onPressed: _loading ? null : _changeChannel,
                          child: Text(context.l10n.t('authOtpChangeChannel')),
                        ),
                      ],
                    ],
                  ),
                  AppSpacing.h16,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s12,
                      vertical: AppSpacing.s10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: AppRadius.mdAll,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.shield_outlined,
                          size: 18,
                          color: AppColors.primaryDark,
                        ),
                        AppSpacing.w8,
                        Expanded(
                          child: Text(
                            context.l10n.t('authOtpSecurityNote',
                                <String, Object?>{'n': Numbers.number(_maxAttempts)}),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

}

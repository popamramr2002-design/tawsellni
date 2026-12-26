import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../rides/providers/ride_providers.dart';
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
import 'widgets/otp_input.dart';

class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key});

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final GlobalKey<OtpInputState> _inputKey = GlobalKey<OtpInputState>();

  /// The code's length, from the panel. `AppConfig.otpLength` stays as the
  /// fallback for a build whose settings have not loaded yet — it is not the
  /// source.
  int get _codeLength =>
      ref.read(appSettingsProvider).valueOrNull?.otpCodeLength ??
      AppConfig.otpLength;
  Timer? _timer;

  /// The resend countdown. `request-otp` returns `resend_after` and the
  /// repository falls back to [AppConfig.otpResendSeconds], so the literal 45
  /// that used to sit here and in `_startTimer` was a third copy of a number the
  /// server owns.
  int _secondsLeft = AppConfig.otpResendSeconds;
  bool _loading = false;
  bool _hasError = false;
  String? _error;
  /// Wrong codes before a fresh one is required. The sentence on this
  /// screen says this number, so it reads the constant instead of repeating it.
  static const int _maxAttempts = 5;

  int _attempts = 0;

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
    super.dispose();
  }

  Future<void> _verify(String code) async {
    final PendingOtp? pending = ref.read(pendingOtpProvider);
    if (pending == null) {
      context.go(AppRoutes.login);
      return;
    }
    // A press that answers with nothing is the worst answer here: the code has
    // a clock on it, so silence costs the rider the time it took to notice.
    if (code.length != _codeLength) {
      setState(() {
        _hasError = true;
        _error = code.isEmpty
            ? context.l10n.t('authOtpEmpty')
            : context.l10n.t('authOtpIncomplete', <String, Object?>{
                'n': Numbers.number(AppConfig.otpLength),
                'left': Numbers.number(_codeLength - code.length),
              });
      });
      return;
    }
    if (_loading) return;
    setState(() {
      _loading = true;
      _hasError = false;
      _error = null;
    });
    try {
      final AppUser user = await ref.read(authControllerProvider.notifier).verifyOtp(
            phone: pending.phone,
            code: code,
            channel: pending.channel,
          );
      if (!mounted) return;
      // Router redirect takes over based on role / onboarding state.
      if (user.needsRoleSelection) {
        context.go(AppRoutes.role);
      } else {
        context.go(user.isCaptain ? AppRoutes.captainHome : AppRoutes.home);
      }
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
          icon: const Icon(Icons.arrow_back_rounded),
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
                    length: ref.watch(appSettingsProvider).valueOrNull?.otpCodeLength ??
                        AppConfig.otpLength,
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
                  AppSpacing.h24,
                  if (_loading)
                    const Center(child: CircularProgressIndicator())
                  else
                    AppButton(
                      label: context.l10n.t('confirm'),
                      onPressed: () => _verify(_inputKey.currentState?.code ?? ''),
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
                        onPressed: canResend ? _resend : null,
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

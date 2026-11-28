import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/auth_repository.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';
import 'providers/auth_flow_providers.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _phone = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _phone.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  String get _digits => _phone.text.replaceAll(RegExp(r'[^0-9]'), '');

  bool get _isValid {
    if (_digits.length != AppConfig.phoneDigits) return false;
    return _digits.startsWith('01') || _digits.startsWith('1');
  }

  Future<void> _openChannelSheet() async {
    if (!_isValid) {
      setState(() => _error = context.l10n.t('authInvalidPhone'));
      return;
    }
    FocusScope.of(context).unfocus();
    final OtpChannel last = await ref.read(otpPreferencesProvider).lastChannel();
    if (!mounted) return;
    final OtpChannel? selected = await showModalBottomSheet<OtpChannel>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext context) => _ChannelSheet(lastChannel: last),
    );
    if (selected == null) return;
    await _sendOtp(selected);
  }

  Future<void> _sendOtp(OtpChannel channel) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final String phone =
          _digits.length == 11 ? _digits : '0${_digits.substring(_digits.length - 9)}';
      final OtpRequestResult result =
          await ref.read(authControllerProvider.notifier).requestOtp(phone, channel);
      await ref.read(otpPreferencesProvider).save(channel);
      if (!mounted) return;
      ref.read(pendingOtpProvider.notifier).state = PendingOtp(
        phone: phone,
        channel: channel,
        debugCode: result.debugCode,
      );
      await context.push(AppRoutes.otp);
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
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppSpacing.h24,
                Center(
                  child: Container(
                    height: 84,
                    width: 84,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: AppShadow.floating,
                    ),
                    child: const Icon(Icons.local_taxi_rounded, size: 42, color: Colors.white),
                  ),
                ),
                AppSpacing.h24,
                Text(context.l10n.t('appName'), style: theme.textTheme.displaySmall, textAlign: TextAlign.center),
                const SizedBox(width: double.infinity),
                Text(
                  context.l10n.t('authLoginTitle'),
                  style: theme.textTheme.bodyMedium,
                ),
                AppSpacing.h24,
                Text(context.l10n.t('phoneNumber'), style: theme.textTheme.titleSmall),
                AppSpacing.h8,
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(AppConfig.phoneDigits),
                  ],
                  decoration: InputDecoration(
                    hintText: '01012345678',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Text('🇪🇬', style: TextStyle(fontSize: 18)),
                          AppSpacing.w8,
                          Text('+20', style: theme.textTheme.labelLarge),
                        ],
                      ),
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                    errorText: _error,
                    errorMaxLines: 2,
                  ),
                ),
                AppSpacing.h8,
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    context.l10n.t('authDigitCounter', <String, Object?>{
                      'filled': _digits.length,
                      'total': AppConfig.phoneDigits,
                    }),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _isValid ? AppColors.accent : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                AppSpacing.h24,
                AppButton(
                  label: context.l10n.t('send'),
                  loading: _loading,
                  onPressed: _isValid && !_loading ? _openChannelSheet : null,
                  icon: Icons.arrow_back_rounded,
                ),
                AppSpacing.h16,
                Row(
                  children: <Widget>[
                    Icon(Icons.verified_user_outlined, size: 16, color: AppColors.textSecondary),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(
                        context.l10n.t('authPrivacyNote'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                AppSpacing.h24,
                Text(
                  context.l10n.t('terms'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
                AppSpacing.h16,
                Center(
                  child: TextButton.icon(
                    key: const ValueKey<String>('login-connect-project'),
                    onPressed: () => context.push(AppRoutes.connect),
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: Text(
                      context.l10n.t(
                        AppConfig.hasSupabase ? 'authChangeProject' : 'authConnectProject',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChannelSheet extends StatelessWidget {
  const _ChannelSheet({required this.lastChannel});

  final OtpChannel lastChannel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: AppSpacing.sheet,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(context.l10n.t('chooseOtpChannel'), style: theme.textTheme.titleLarge),
            AppSpacing.h8,
            Text(
              context.l10n.t('authChannelIntro'),
              style: theme.textTheme.bodySmall,
            ),
            AppSpacing.h16,
            _ChannelTile(
              channel: OtpChannel.whatsapp,
              icon: Icons.chat_rounded,
              color: AppColors.accent,
              recommended: lastChannel == OtpChannel.whatsapp,
            ),
            AppSpacing.h12,
            _ChannelTile(
              channel: OtpChannel.sms,
              icon: Icons.sms_rounded,
              color: AppColors.info,
              recommended: lastChannel == OtpChannel.sms,
            ),
            AppSpacing.h16,
          ],
        ),
      ),
    );
  }
}

class _ChannelTile extends StatelessWidget {
  const _ChannelTile({
    required this.channel,
    required this.icon,
    required this.color,
    this.recommended = false,
  });

  final OtpChannel channel;
  final IconData icon;
  final Color color;
  final bool recommended;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: () => Navigator.of(context).pop(channel),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: AppRadius.smAll),
            child: Icon(icon, color: color),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  context.l10n.t(
                    channel == OtpChannel.whatsapp ? 'channelWhatsapp' : 'channelSms',
                  ),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  context.l10n.t(
                    channel == OtpChannel.whatsapp ? 'authChannelFastest' : 'authChannelSmsNote',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (recommended)
            StatusBadge(label: context.l10n.t('authChannelLastChoice'), color: AppColors.accent),
        ],
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../../core/format/field_validators.dart';
import '../../../core/format/numbers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/guest_preference.dart';
import '../../../core/config/app_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/format/bidi.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../safety/data/safety_settings.dart' show egyptianPhoneError;
import '../data/auth_repository.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';
import 'providers/auth_controller.dart' show guestModeProvider, guestInfoProvider, GuestInfo;
import 'providers/auth_flow_providers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/phone_input.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(length: 2, vsync: this);

  // Phone OTP
  final TextEditingController _phone = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _loading = false;
  String? _error;

  // Email + Password
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _emailLoading = false;
  String? _emailError;
  bool _obscurePassword = true;

  // Forgot password
  bool _forgotPasswordLoading = false;

  // Email sign-up mode (create account instead of sign in)
  bool _signUpMode = false;
  final TextEditingController _confirmPassword = TextEditingController();
  final FocusNode _phoneFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _phone.addListener(() => setState(() {}));
    _email.addListener(() => setState(() {}));
    _password.addListener(() => setState(() {}));
    _confirmPassword.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabController.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _phoneFocus.dispose();
    super.dispose();
  }

  String get _digits => Digits.only(_phone.text);

  bool get _isValid {
    if (_digits.length != AppConfig.phoneDigits) return false;
    return _digits.startsWith('01') || _digits.startsWith('1');
  }

  bool get _emailValid => _email.text.trim().contains('@') && _email.text.trim().contains('.');
  /// The shortest password accepted, and the number the sentence quotes.
  static const int _minPasswordLength = 6;

  bool get _passwordValid =>
      _password.text.length >= _minPasswordLength;
  bool get _confirmValid => _confirmPassword.text == _password.text;

  Future<void> _openChannelSheet() async {
    if (!_isValid) {
      setState(() => _error = context.l10n.t('authInvalidPhone', <String, Object?>{
        'n': Numbers.number(FieldValidators.phoneLength),
        'prefix': FieldValidators.phonePrefix,
      }));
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
        manual: result.manual,
      );
      await context.push(AppRoutes.otp);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = AppErrors.message(error, context.l10n));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithEmail() async {
    if (!_emailValid) {
      setState(() => _emailError = context.l10n.t('authEmailInvalid'));
      return;
    }
    if (!_passwordValid) {
      setState(() => _emailError = context.l10n.t('authPasswordShort',
          <String, Object?>{'n': Numbers.number(_minPasswordLength)}));
      return;
    }
    setState(() {
      _emailLoading = true;
      _emailError = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).signInWithEmail(
            email: _email.text.trim(),
            password: _password.text,
          );
      if (!mounted) return;
      context.go(AppRoutes.home);
    } catch (error) {
      if (!mounted) return;
      setState(() => _emailError = AppErrors.message(error, context.l10n));
    } finally {
      if (mounted) setState(() => _emailLoading = false);
    }
  }

  Future<void> _signUpWithEmail() async {
    if (!_emailValid) {
      setState(() => _emailError = context.l10n.t('authEmailInvalid'));
      return;
    }
    if (!_passwordValid) {
      setState(() => _emailError = context.l10n.t('authPasswordShort',
          <String, Object?>{'n': Numbers.number(_minPasswordLength)}));
      return;
    }
    if (!_confirmValid) {
      setState(() => _emailError = context.l10n.t('authPasswordMismatch'));
      return;
    }
    setState(() {
      _emailLoading = true;
      _emailError = null;
    });
    try {
      final AppUser? user = await ref
          .read(authControllerProvider.notifier)
          .signUpWithEmail(email: _email.text.trim(), password: _password.text);
      if (!mounted) return;
      if (user == null) {
        // Email confirmation is required before the first session.
        setState(() {
          _signUpMode = false;
          _password.clear();
          _confirmPassword.clear();
        });
        showAppSnack(context, context.l10n.t('authSignUpConfirmSent'));
      } else {
        context.go(AppRoutes.role);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _emailError = AppErrors.message(error, context.l10n));
    } finally {
      if (mounted) setState(() => _emailLoading = false);
    }
  }

  /// Bottom create-account action. On the phone tab the OTP flow already signs
  /// up new numbers (verify code then pick a role); on the email tab this
  /// switches the form to account creation instead of opening the role screen
  /// with no session (which failed with a session-expired message).
  void _onCreateAccount() {
    if (_tabController.index == 1) {
      setState(() {
        _signUpMode = true;
        _emailError = null;
      });
      return;
    }
    _phoneFocus.requestFocus();
    showAppSnack(context, context.l10n.t('authPhoneSignUpHint'));
  }

  Future<void> _continueAsGuest() async {
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController phoneCtrl = TextEditingController();
    String? error;
    final bool? ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: AppSpacing.lg,
                  right: AppSpacing.lg,
                  top: AppSpacing.lg,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.lg,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('المتابعة كضيف', style: Theme.of(ctx).textTheme.titleLarge),
                    AppSpacing.h8,
                    Text('أدخل اسمك ورقمك لإنشاء طلب.', style: Theme.of(ctx).textTheme.bodySmall),
                    AppSpacing.h16,
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'الاسم'),
                    ),
                    AppSpacing.h8,
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: 'رقم الهاتف',
                        errorText: error,
                      ),
                    ),
                    AppSpacing.h16,
                    AppButton(
                      label: 'متابعة',
                      onPressed: () {
                        final String name = nameCtrl.text.trim();
                        final String phone = phoneCtrl.text.trim();
                        final String? phoneErr = egyptianPhoneError(phone);
                        if (name.length < 3) {
                          setSheetState(() => error = 'الاسم قصير');
                          return;
                        }
                        if (phoneErr != null) {
                          setSheetState(() => error = phoneErr);
                          return;
                        }
                        Navigator.of(ctx).pop(true);
                      },
                      icon: Icons.arrow_back_rounded,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (ok != true || !mounted) return;
    final String name = nameCtrl.text.trim();
    final String phone = phoneCtrl.text.trim();
    ref.read(guestModeProvider.notifier).state = true;
    ref.read(guestInfoProvider.notifier).state = GuestInfo(name: name, phone: phone);
    // Written down, not only held: a reload used to drop her at the login screen.
    await GuestPreference.save(name: name, phone: phone);
    if (!mounted) return;
    context.go(AppRoutes.home);
  }

  Future<void> _forgotPassword() async {
    final String? email = await showDialog<String>(
      context: context,
      builder: (BuildContext context) {
        final TextEditingController controller = TextEditingController(text: _email.text.trim());
        return AlertDialog(
          title: const Text('استعادة كلمة المرور'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('أدخل بريدك الإلكتروني وسنرسل لك رابطًا لإعادة تعيين كلمة المرور.'),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني',
                  hintText: 'example@email.com',
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text.trim()),
              child: const Text('إرسال'),
            ),
          ],
        );
      },
    );
    if (email == null || email.isEmpty || !email.contains('@')) return;
    setState(() => _forgotPasswordLoading = true);
    try {
      await ref.read(authControllerProvider.notifier).resetPasswordForEmail(email);
      if (!mounted) return;
      showAppSnack(context, 'تم إرسال رابط استعادة كلمة المرور إلى $email');
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error, context.l10n), error: true);
    } finally {
      if (mounted) setState(() => _forgotPasswordLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xl,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      height: 84,
                      width: 84,
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: AppShadow.md,
                      ),
                      child: const Icon(Icons.local_taxi_rounded, size: 42, color: Colors.white),
                    ),
                  ),
                  AppSpacing.h16,
                  Text(
                    context.l10n.t('appName'),
                    style: theme.textTheme.displaySmall,
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.h8,
                  Text(
                    context.l10n.t('authLoginTitle'),
                    style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.h24,
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.s4),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: AppRadius.mdAll,
                    ),
                    child: TabBar(
                      controller: _tabController,
                      onTap: (int index) => setState(() {
                        if (index == 0) _signUpMode = false;
                        _emailError = null;
                      }),
                      tabs: const <Tab>[
                        Tab(text: 'رقم الهاتف', height: 42),
                        Tab(text: 'البريد الإلكتروني', height: 42),
                      ],
                      labelColor: AppColors.primary,
                      unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                      labelStyle: theme.textTheme.labelLarge,
                      unselectedLabelStyle: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: AppRadius.smAll,
                        boxShadow: AppShadow.sm,
                      ),
                      dividerColor: Colors.transparent,
                    ),
                  ),
                  AppSpacing.h20,
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: _tabController.index == 0
                        ? KeyedSubtree(
                            key: const ValueKey<String>('login-tab-phone'),
                            child: _buildPhoneTab(theme),
                          )
                        : KeyedSubtree(
                            key: const ValueKey<String>('login-tab-email'),
                            child: _buildEmailTab(theme),
                          ),
                  ),
                  AppSpacing.h16,
                  Center(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          _signUpMode
                              ? context.l10n.t('authHaveAccount')
                              : context.l10n.t('authNoAccount'),
                          style: theme.textTheme.bodySmall,
                        ),
                        TextButton(
                          key: const ValueKey<String>('login-create-account'),
                          onPressed: _signUpMode
                              ? () => setState(() {
                                    _signUpMode = false;
                                    _emailError = null;
                                  })
                              : _onCreateAccount,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
                            minimumSize: const Size(0, 36),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            _signUpMode
                                ? context.l10n.t('authSignIn')
                                : context.l10n.t('authCreateAccount'),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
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
                          Icons.verified_user_outlined,
                          size: 18,
                          color: AppColors.primaryDark,
                        ),
                        AppSpacing.w8,
                        Expanded(
                          child: Text(
                            context.l10n.t('authPrivacyNote',
                                <String, Object?>{
                                  'n': Numbers.number(
                                      AppConfig.codeValidityMinutes),
                                }),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.h16,
                  OutlinedButton.icon(
                    key: const ValueKey<String>('login-continue-guest'),
                    onPressed: _continueAsGuest,
                    icon: const Icon(Icons.person_outline_rounded, size: 18),
                    label: const Text('المتابعة كضيف'),
                  ),
                  if (!AppConfig.hasSupabase) ...<Widget>[
                    AppSpacing.h8,
                    Center(
                      child: TextButton.icon(
                        key: const ValueKey<String>('login-connect-project'),
                        onPressed: () => context.push(AppRoutes.connect),
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: Text(context.l10n.t('authConnectProject')),
                      ),
                    ),
                  ],
                  AppSpacing.h16,
                  Text(
                    context.l10n.t('terms'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneTab(ThemeData theme) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(context.l10n.t('phoneNumber'), style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          TextFormField(
            controller: _phone,
            focusNode: _phoneFocus,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            inputFormatters: <TextInputFormatter>[
              const PhoneDigitsFormatter(),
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
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'هنبعت لك كود تحقق على واتساب أو رسالة قصيرة.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              Text(
                // The pair is isolated so the slash between the numbers does
                // not let Arabic bidi print `0 / 11` as `11 / 0`.
                context.l10n.t('authDigitCounter', <String, Object?>{
                  'counter': Bidi.ltr('${_digits.length} / ${AppConfig.phoneDigits}'),
                }),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _isValid ? AppColors.accent : theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          AppSpacing.h24,
          AppButton(
            label: context.l10n.t('send'),
            loading: _loading,
            onPressed: _isValid && !_loading ? _openChannelSheet : null,
            icon: Icons.arrow_back_rounded,
          ),
        ],
      ),
    );
  }

  Widget _buildEmailTab(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (_signUpMode) ...<Widget>[
          Text(context.l10n.t('authSignUpTitle'), style: theme.textTheme.titleMedium),
          AppSpacing.h12,
        ],
        Text(context.l10n.t('authEmailLabel'), style: theme.textTheme.titleSmall),
        AppSpacing.h8,
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            hintText: 'example@email.com',
            prefixIcon: const Icon(Icons.email_rounded),
            errorText: _emailError,
            errorMaxLines: 2,
          ),
        ),
        AppSpacing.h16,
        Text(context.l10n.t('authPasswordLabel'), style: theme.textTheme.titleSmall),
        AppSpacing.h8,
        TextField(
          controller: _password,
          obscureText: _obscurePassword,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            hintText: '••••••••',
            prefixIcon: const Icon(Icons.lock_rounded),
            suffixIcon: IconButton(
              icon: Icon(_obscurePassword ? Icons.visibility_off_rounded : Icons.visibility_rounded),
              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
            ),
          ),
        ),
        if (_signUpMode) ...<Widget>[
          AppSpacing.h16,
          Text(context.l10n.t('authConfirmPasswordLabel'), style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          TextField(
            controller: _confirmPassword,
            obscureText: _obscurePassword,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              hintText: '••••••••',
              prefixIcon: Icon(Icons.lock_reset_rounded),
            ),
          ),
        ] else ...<Widget>[
          AppSpacing.h8,
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: _forgotPasswordLoading ? null : _forgotPassword,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                _forgotPasswordLoading ? 'جارٍ الإرسال…' : 'نسيت كلمة المرور؟',
                style: theme.textTheme.labelMedium?.copyWith(color: AppColors.primary),
              ),
            ),
          ),
        ],
        AppSpacing.h16,
        AppButton(
          key: const ValueKey<String>('email-submit'),
          label: context.l10n.t(_signUpMode ? 'authCreateAccount' : 'authSignIn'),
          loading: _emailLoading,
          onPressed: _emailValid && _passwordValid && !_emailLoading
              ? (_signUpMode ? _signUpWithEmail : _signInWithEmail)
              : null,
          icon: _signUpMode ? Icons.person_add_alt_1_rounded : Icons.login_rounded,
        ),
      ],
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

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/captain_repository.dart';
import '../domain/entities/pin_verification.dart';

/// Which four digits this screen is asking for.
///
/// Both gates are the same interaction and the same answer shape, so the screen
/// and [PinVerification] are shared; only the RPC, the words and the flag that
/// guards them differ.
///
/// * [rideStart]: «ابدأ التوصيلة»: `verify_ride_pin`, the rider's ride PIN.
/// * [delivery]: «تم التسليم»: `verify_delivery_code`, the code the rider shows
///   when the captain hands over (0075). `advance_trip('delivered')` refuses
///   the trip until it has passed.
enum PinPurpose { rideStart, delivery }

/// Four-digit ride PIN the captain asks the rider for before starting.
///
/// The counters are the server's job: `verify_ride_pin` (0037) owns the three
/// attempts and the 60-second lockout. This screen only renders what came back,
/// which is why a reinstall or a second device cannot reset the count.
class PinEntryScreen extends ConsumerStatefulWidget {
  const PinEntryScreen({
    super.key,
    required this.tripId,
    this.autoStart = false,
    this.purpose = PinPurpose.rideStart,
  });

  static const String screenKey = 'pin-entry-screen';

  final String tripId;

  /// `true` when the screen was opened from the trip screen: a correct PIN pops
  /// with `true` so the caller can run its existing `_advance`, instead of
  /// navigating away and stranding the caller's state.
  final bool autoStart;

  /// Which gate this is; see [PinPurpose].
  final PinPurpose purpose;

  @override
  ConsumerState<PinEntryScreen> createState() => _PinEntryScreenState();
}

class _PinEntryScreenState extends ConsumerState<PinEntryScreen> with SingleTickerProviderStateMixin {
  static const int _digits = 4;

  final List<TextEditingController> _controllers =
      List<TextEditingController>.generate(_digits, (_) => TextEditingController());
  final List<FocusNode> _nodes = List<FocusNode>.generate(_digits, (_) => FocusNode());

  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  Timer? _countdown;
  int _lockSeconds = 0;
  int _remaining = PinVerification.maxAttempts;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _countdown?.cancel();
    _shake.dispose();
    for (final TextEditingController controller in _controllers) {
      controller.dispose();
    }
    for (final FocusNode node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  String get _code => _controllers.map((TextEditingController c) => c.text).join();

  bool get _locked => _lockSeconds > 0;

  void _onDigit(int index, String value) {
    if (value.isNotEmpty && index < _digits - 1) {
      _nodes[index + 1].requestFocus();
    }
    if (value.isEmpty && index > 0) {
      _nodes[index - 1].requestFocus();
    }
    setState(() {
      _error = null;
    });
  }

  void _startCountdown(int seconds) {
    _countdown?.cancel();
    setState(() => _lockSeconds = seconds <= 0 ? PinVerification.lockoutSeconds : seconds);
    _countdown = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _lockSeconds--);
      if (_lockSeconds <= 0) {
        timer.cancel();
        _countdown = null;
        setState(() {
          _lockSeconds = 0;
          _remaining = PinVerification.maxAttempts;
          _error = null;
        });
      }
    });
  }

  bool get _isDelivery => widget.purpose == PinPurpose.delivery;

  Future<void> _verify() async {
    if (_busy || _locked) return;
    if (_code.length != _digits) {
      setState(() => _error = 'أكمل الأربعة أرقام أولًا.');
      _shake.forward(from: 0);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final CaptainRepository repository = ref.read(captainRepositoryProvider);
      final PinVerification result = _isDelivery
          ? await repository.verifyDeliveryCode(tripId: widget.tripId, code: _code)
          : await repository.verifyRidePin(tripId: widget.tripId, pin: _code);
      if (!mounted) return;
      if (result.ok) {
        if (widget.autoStart) {
          Navigator.of(context).pop(true);
        } else {
          context.go(AppRoutes.captainTrip(widget.tripId));
        }
        return;
      }
      setState(() {
        _remaining = result.remaining;
        _error = result.message;
      });
      _shake.forward(from: 0);
      if (result.isLocked) {
        _startCountdown(result.retryAfter);
        for (final TextEditingController controller in _controllers) {
          controller.clear();
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = AppErrors.message(error));
        _shake.forward(from: 0);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      key: const ValueKey<String>(PinEntryScreen.screenKey),
      appBar: AppBar(title: Text(_isDelivery ? 'رمز التسليم' : 'رمز الرحلة')),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.lg, AppSpacing.md, 32),
          children: <Widget>[
            Center(
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadius.lgAll,
                ),
                child: Icon(Icons.password_rounded, size: 38, color: AppColors.primary),
              ),
            ),
            AppSpacing.h16,
            Text(
              _isDelivery ? 'اسأل الراكب عن رمز التسليم' : 'اسأل الراكب عن رمز الرحلة',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            AppSpacing.h8,
            Text(
              _isDelivery
                  ? 'الرمز 4 أرقام ويظهر في شاشة تتبع الراكب. بعد ${PinVerification.maxAttempts} '
                      'محاولات خاطئة يُقفل الإدخال ${PinVerification.lockoutSeconds} ثانية.'
                  : 'الرمز 4 أرقام ويظهر في تطبيق الراكب. بعد ${PinVerification.maxAttempts} محاولات '
                      'خاطئة يُقفل الإدخال ${PinVerification.lockoutSeconds} ثانية.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            AppSpacing.h24,
            AnimatedBuilder(
              animation: _shake,
              builder: (BuildContext context, Widget? child) {
                final double t = _shake.value;
                final double dx = t == 0 ? 0 : math.sin(t * math.pi * 6) * 10 * (1 - t);
                return Transform.translate(offset: Offset(dx, 0), child: child);
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                textDirection: TextDirection.ltr,
                children: <Widget>[
                  for (int i = 0; i < _digits; i++) ...<Widget>[
                    _PinBox(
                      index: i,
                      controller: _controllers[i],
                      focusNode: _nodes[i],
                      enabled: !_locked && !_busy,
                      onChanged: (String value) => _onDigit(i, value),
                      onSubmitted: (_) => _verify(),
                    ),
                    if (i != _digits - 1) AppSpacing.w12,
                  ],
                ],
              ),
            ),
            AppSpacing.h16,
            if (_locked)
              Center(
                child: Text(
                  'أعد المحاولة بعد $_lockSeconds ثانية',
                  key: const ValueKey<String>('pin-lockout'),
                  style: theme.textTheme.titleSmall?.copyWith(color: AppColors.danger),
                ),
              )
            else if (_error != null)
              Center(
                child: Text(
                  _error!,
                  key: const ValueKey<String>('pin-error'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.danger),
                ),
              )
            else
              Center(
                child: Text(
                  'باقي $_remaining محاولة',
                  key: const ValueKey<String>('pin-remaining'),
                  style: theme.textTheme.labelSmall,
                ),
              ),
            AppSpacing.h24,
            AppButton(
              key: const ValueKey<String>('pin-verify'),
              label: _locked ? 'مقفل مؤقتًا' : 'تحقق',
              icon: Icons.lock_open_rounded,
              loading: _busy,
              onPressed: _locked || _busy ? null : _verify,
            ),
            AppSpacing.h12,
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                key: const ValueKey<String>('pin-help'),
                onPressed: _busy
                    ? null
                    : () => showAppSnack(
                          context,
                          _isDelivery
                              ? 'اطلب من الراكب فتح شاشة الرحلة، رمز التسليم مكتوب فيها تحت الخريطة.'
                              : FeatureFlags.captainPinEnabled
                                  ? 'اطلب من الراكب فتح شاشة الرحلة وإظهار الرمز.'
                                  : 'رمز الرحلة غير مفعّل حاليًا.',
                        ),
                child: const Text('لم أجد الرمز'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinBox extends StatelessWidget {
  const _PinBox({
    required this.index,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onChanged,
    required this.onSubmitted,
  });

  final int index;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // No `textField: true` on this wrapper.
    //
    // The TextField below already declares itself as a text field. A second
    // text-field node on top of it becomes a real <input> in the web build, and
    // that input is what takes the keystrokes: the four boxes filled up, the
    // controllers behind them stayed empty, and the screen answered «أكمل
    // الأربعة أرقام أولًا» with the code visibly in the boxes. A captain could
    // accept a ride, start it, and then never get past this screen. The label
    // stays, so a screen reader still says which box this is.
    return Semantics(
      label: 'خانة ${index + 1} من 4',
      child: SizedBox(
        width: 62,
        child: TextField(
          key: ValueKey<String>('pin-digit-$index'),
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          autofocus: index == 0,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          obscureText: false,
          maxLength: 1,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(1),
          ],
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primaryDark,
          ),
          decoration: const InputDecoration(
            counterText: '',
            contentPadding: EdgeInsets.symmetric(vertical: 14),
          ),
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
      ),
    );
  }
}

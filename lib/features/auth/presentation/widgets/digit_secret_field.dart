import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../../core/l10n/locale_controller.dart';

/// A password made of digits, typed on the number pad.
///
/// The password is eight digits, not text: the keypad is numeric, the digits are
/// spaced out so a thumb can check them, and the eye toggles between dots and
/// digits because a mistyped digit on a phone is the commonest way to be told
/// «كلمة المرور مش صح».
///
/// The length is a parameter, never a literal: `AppConfig.passwordLength` owns the
/// number and the field refuses to hold one more digit than that.
class DigitSecretField extends StatefulWidget {
  const DigitSecretField({
    super.key,
    required this.controller,
    required this.length,
    this.label,
    this.errorText,
    this.autofocus = false,
    this.enabled = true,
    this.onChanged,
    this.textInputKey,
  });

  final TextEditingController controller;
  final int length;
  final String? label;
  final String? errorText;
  final bool autofocus;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  /// A key on the inner `TextField`, so a test can find this field among several.
  final Key? textInputKey;

  @override
  State<DigitSecretField> createState() => _DigitSecretFieldState();
}

class _DigitSecretFieldState extends State<DigitSecretField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return TextField(
      key: widget.textInputKey,
      controller: widget.controller,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      obscureText: !_visible,
      obscuringCharacter: '•',
      keyboardType: TextInputType.number,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      style: theme.textTheme.titleMedium?.copyWith(letterSpacing: 6),
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(widget.length),
      ],
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: List<String>.filled(widget.length, '•').join(),
        hintStyle: theme.textTheme.titleMedium?.copyWith(letterSpacing: 6),
        prefixIcon: const Icon(Icons.lock_rounded),
        suffixIcon: IconButton(
          key: const ValueKey<String>('digit-secret-visibility'),
          tooltip: context.l10n.t(_visible ? 'authPasswordHide' : 'authPasswordShow'),
          icon: Icon(
            _visible ? Icons.visibility_off_rounded : Icons.visibility_rounded,
          ),
          onPressed: () => setState(() => _visible = !_visible),
        ),
        errorText: widget.errorText,
        errorMaxLines: 3,
        counterText: '',
      ),
    );
  }
}

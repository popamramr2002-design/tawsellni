import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Labelled text field with inline Arabic validation, RTL-native and keyboard
/// aware. `fieldKey` gives tests a stable handle independent of the label.
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.initialValue,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.maxLines = 1,
    this.minLines,
    this.obscureText = false,
    this.readOnly = false,
    this.enabled = true,
    this.prefixIcon,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.inputFormatters,
    this.textDirection,
    this.autofocus = false,
    this.fieldKey,
    this.helperText,
    this.maxLength,
    this.focusNode,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final String? initialValue;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int maxLines;
  final int? minLines;
  final bool obscureText;
  final bool readOnly;
  final bool enabled;
  final IconData? prefixIcon;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;
  final List<TextInputFormatter>? inputFormatters;
  final TextDirection? textDirection;
  final bool autofocus;
  final Key? fieldKey;
  final String? helperText;
  final int? maxLength;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final String identity = label ?? hint ?? 'field';
    return Semantics(
      textField: true,
      label: label ?? hint,
      enabled: enabled && !readOnly,
      child: TextFormField(
        key: fieldKey ?? ValueKey<String>('app-text-field-$identity'),
        controller: controller,
        initialValue: initialValue,
        validator: validator,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        maxLines: obscureText ? 1 : maxLines,
        minLines: minLines,
        obscureText: obscureText,
        readOnly: readOnly,
        enabled: enabled,
        onChanged: onChanged,
        onFieldSubmitted: onSubmitted,
        onTap: onTap,
        inputFormatters: inputFormatters,
        textDirection: textDirection,
        autofocus: autofocus,
        maxLength: maxLength,
        focusNode: focusNode,
        style: AppTextStyles.body13(AppColors.textPrimary),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: helperText,
          counterText: '',
          prefixIcon: prefixIcon == null ? null : Icon(prefixIcon, size: 20),
          suffixIcon: suffix,
        ),
      ),
    );
  }
}

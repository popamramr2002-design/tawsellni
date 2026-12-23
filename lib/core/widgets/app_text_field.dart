import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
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
    // The label sits above the field, not on its border.
    //
    // `labelText` floats the label onto the top edge, and on every stacked form
    // in the app the border drew through the middle of the word: «اسم الطبق»
    // came out as half a line. Moving the label out is the fix by construction,
    // not a nudge to a floating position that the next theme will undo.
    return Semantics(
      textField: true,
      label: label ?? hint,
      enabled: enabled && !readOnly,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (label != null && label!.trim().isNotEmpty) ...<Widget>[
            // 13 at 600 in the title colour, not a 12 caption in secondary:
            // a label that is the same size and almost the same colour as the
            // hint inside the field does not name the field, it decorates it.
            Text(
              label!,
              style: AppTextStyles.body13(AppColors.textPrimary)
                  .copyWith(fontWeight: FontWeight.w600),
            ),
            AppSpacing.h6,
          ],
          TextFormField(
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
            style: AppTextStyles.body13(AppColors.textTitle),
            decoration: InputDecoration(
              hintText: hint,
              helperText: helperText,
              counterText: '',
              isDense: true,
              // A grey fill, not the card's own white: on a white sheet a
              // white field with a hairline border reads as empty space, which
              // is why the cook could not tell the dish fields were fields.
              filled: true,
              fillColor: AppColors.surfaceMuted,
              prefixIcon: prefixIcon == null ? null : Icon(prefixIcon, size: 20),
              suffixIcon: suffix,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s16,
              ),
              constraints: const BoxConstraints(minHeight: 52),
              enabledBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(color: AppColors.inputBorder, width: 1.2),
              ),
              border: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(color: AppColors.inputBorder, width: 1.2),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(color: AppColors.primary, width: 2),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(color: AppColors.border),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(color: AppColors.danger),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(color: AppColors.danger, width: 2),
              ),
              hintStyle: AppTextStyles.body13(AppColors.textSecondary),
              errorStyle: AppTextStyles.caption11(AppColors.danger),
            ),
          ),
        ],
      ),
    );
  }
}

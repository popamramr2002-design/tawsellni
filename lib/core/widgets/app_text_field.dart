import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../format/field_validators.dart';
import '../utils/phone_input.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// The weight of the field's outline.
///
/// It is the 1.2 the `inputBorder` token is drawn at, and every state uses it:
/// invalid and valid change the colour of the outline and nothing else. A border
/// that thickens when a field is wrong moves every pixel beside it, which is the
/// same defect as a form that jumps under the reader's hands.
const double _fieldBorderWidth = 1.2;

/// Labelled text field with inline Arabic validation, RTL-native and keyboard
/// aware. `fieldKey` gives tests a stable handle independent of the label.
class AppTextField extends StatefulWidget {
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
    this.unit,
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
    this.error,
    this.fieldValidator,
    this.showSuccessState = false,
    this.reserveMessageSpace = false,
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

  /// What the number in the box is measured in — «ج.م», «دقيقة».
  ///
  /// The unit rides the value, it does not live in the label: a bare number in a
  /// box is a number someone gets wrong once and is then held to.
  final String? unit;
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

  /// A validation code, so the field can say what is wrong rather than that
  /// something is. Screens pass this instead of writing prose.
  final FieldError? error;

  /// A rule that runs on what the reader has typed so far, so the field answers
  /// as they type instead of waiting for a submit. [error] wins when both are
  /// given: a screen that already knows the answer should not be overruled by a
  /// stale keystroke.
  final FieldError? Function(String?)? fieldValidator;

  /// Green outline once the reader has entered something that passes. Off by
  /// default: a form of green outlines on open is noise, and it makes the red
  /// invisible when it matters.
  final bool showSuccessState;

  /// Keeps the line the message sits on, so a field that grows one does not push
  /// everything below it while the reader types.
  final bool reserveMessageSpace;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  /// The reader has done something to this field: typed in it, or tapped it.
  ///
  /// Deliberately not set by a value that arrived from the server. An edit form
  /// opens with every field filled, and if arriving filled counted as touched
  /// the reader would meet a wall of green on a form they have not touched yet,
  /// which is noise, and noise is what hides the red when it matters.
  bool _touched = false;

  bool _hasText = false;

  /// What the field's own rule says about the current value.
  FieldError? _live;

  @override
  void initState() {
    super.initState();
    final String seeded = widget.controller?.text ?? widget.initialValue ?? '';
    _hasText = seeded.trim().isNotEmpty;
    // The rule runs on the value the field arrived with. A field that arrives
    // already filled and already wrong says so at once: that is a state the
    // reader can act on, unlike a green field they have not touched yet.
    _live = widget.fieldValidator?.call(seeded);
  }

  void _markTouched() {
    if (!_touched) setState(() => _touched = true);
  }

  void _onChanged(String value) {
    final bool has = value.trim().isNotEmpty;
    final FieldError? next = widget.fieldValidator?.call(value);
    if (!_touched || has != _hasText || next != _live) {
      setState(() {
        _touched = true;
        _hasText = has;
        _live = next;
      });
    }
    widget.onChanged?.call(value);
  }

  /// A phone field converts Arabic-Indic and Persian digits as they are typed.
  ///
  /// Every phone input in the app is this widget, so the rule lives here once:
  /// an Arabic keyboard offers ٠١٢٣٤٥٦٧٨٩, and a field that either drops them or
  /// takes them and then fails its own check is a field that cannot be used.
  /// A caller that brings its own formatters keeps them.
  List<TextInputFormatter>? get _formatters {
    if (widget.inputFormatters != null) return widget.inputFormatters;
    if (widget.keyboardType != TextInputType.phone) return null;
    return const <TextInputFormatter>[PhoneDigitsFormatter()];
  }

  @override
  Widget build(BuildContext context) {
    // The label sits above the field, not on its border.
    //
    // `labelText` floats the label onto the top edge, and on every stacked form
    // in the app the border drew through the middle of the word: «اسم الطبق»
    // came out as half a line. Moving the label out is the fix by construction,
    // not a nudge to a floating position that the next theme will undo.
    final String identity = widget.label ?? widget.hint ?? 'field';
    final FieldError? failure = widget.error ?? _live;
    final bool success =
        widget.showSuccessState && _touched && failure == null && _hasText;
    final Color restingBorder = failure != null
        ? AppColors.danger
        : success
            ? AppColors.accent
            : AppColors.inputBorder;
    final String? message =
        failure == null ? null : FieldValidators.message(context, failure);
    return Semantics(
      textField: true,
      label: widget.label ?? widget.hint,
      enabled: widget.enabled && !widget.readOnly,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (widget.label != null &&
              widget.label!.trim().isNotEmpty) ...<Widget>[
            Text(
              widget.label!,
              style: AppTextStyles.body13Strong(AppColors.textPrimary),
            ),
            AppSpacing.h6,
          ],
          TextFormField(
            key:
                widget.fieldKey ?? ValueKey<String>('app-text-field-$identity'),
            controller: widget.controller,
            initialValue: widget.initialValue,
            validator: widget.validator,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            maxLines: widget.obscureText ? 1 : widget.maxLines,
            minLines: widget.minLines,
            obscureText: widget.obscureText,
            readOnly: widget.readOnly,
            enabled: widget.enabled,
            onChanged: _onChanged,
            onFieldSubmitted: widget.onSubmitted,
            onTap: () {
              _markTouched();
              widget.onTap?.call();
            },
            inputFormatters: _formatters,
            textDirection: widget.textDirection,
            autofocus: widget.autofocus,
            maxLength: widget.maxLength,
            focusNode: widget.focusNode,
            style: AppTextStyles.body13(AppColors.textTitle),
            decoration: InputDecoration(
              hintText: widget.hint,
              helperText: widget.helperText ??
                  (widget.reserveMessageSpace ? ' ' : null),
              errorText: message,
              counterText: '',
              isDense: true,
              // A grey fill, not the card's own white: on a white sheet a
              // white field with a hairline border reads as empty space, which
              // is why the cook could not tell the dish fields were fields.
              filled: true,
              fillColor: AppColors.surfaceMuted,
              prefixIcon: widget.prefixIcon == null
                  ? null
                  : Icon(widget.prefixIcon, size: 20),
              suffixIcon: widget.suffix,
              suffixText: widget.unit,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s16,
              ),
              constraints: const BoxConstraints(minHeight: 52),
              // Every border slot carries the state's colour, so the field
              // cannot paint green while it is saying what is wrong. Flutter
              // picks a different slot for focused, enabled and error, and a
              // field that is focused *and* wrong used to lose its red to the
              // focus colour. One colour, one weight, whichever slot wins;
              // focus adds weight and nothing else.
              enabledBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(
                  color: restingBorder,
                  width: _fieldBorderWidth,
                ),
              ),
              border: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(
                  color: restingBorder,
                  width: _fieldBorderWidth,
                ),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(
                  color: restingBorder,
                  width: _fieldBorderWidth,
                ),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(
                  color: AppColors.inputBorder,
                  width: _fieldBorderWidth,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(color: restingBorder, width: 2),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: AppRadius.mdAll,
                borderSide: BorderSide(color: restingBorder, width: 2),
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

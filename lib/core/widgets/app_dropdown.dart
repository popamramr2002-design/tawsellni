import 'package:material_ui/material_ui.dart';

import '../format/field_validators.dart';
import 'app_text_field.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// A labelled dropdown that looks like a field, and opens the way a list should.
///
/// The app had two of these and used neither: this widget with no callers and
/// `AppComboBox` with one. They are one widget now, and the behaviour follows
/// the length of the list: a short list opens as a menu anchored to the field,
/// because that is where the reader is looking, and a long one opens a
/// searchable sheet, because a menu of thirty items is a scroll nobody can
/// search. Both show the chosen value in the field itself.
///
/// The outline, the fill and the label are [AppTextField]'s, so a form of fields
/// and dropdowns reads as one form rather than two.
class AppDropdown<T> extends StatefulWidget {
  const AppDropdown({
    super.key,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.value,
    this.label,
    this.hint = 'اختر',
    this.icon,
    this.enabled = true,
    this.fieldKey,
    this.error,
    this.fieldValidator,
    this.showSuccessState = false,
    this.reserveMessageSpace = false,
    this.menuThreshold = 6,
    this.disabledOf,
  });

  final List<T> items;
  final String Function(T value) labelOf;
  final ValueChanged<T?> onChanged;
  final T? value;
  final String? label;
  final String hint;
  final IconData? icon;
  final bool enabled;
  final Key? fieldKey;

  /// A validation code, so the field can say what is wrong rather than that
  /// something is.
  final FieldError? error;

  /// A rule that runs on the current value, so the field answers as the reader
  /// uses it. [error] wins when both are given.
  final FieldError? Function(T?)? fieldValidator;

  /// Green outline once the reader has chosen something that passes.
  final bool showSuccessState;

  /// Keeps the line the message sits on, so a field that grows one does not push
  /// everything below it.
  final bool reserveMessageSpace;

  /// At or below this many items the list opens as a menu; above it, as a
  /// searchable sheet.
  final int menuThreshold;

  /// An item the list shows but refuses. A vehicle type the app does not offer
  /// yet belongs in the list with «(قريباً)» beside it: hiding it hides a
  /// service that is coming, and letting it be chosen lets a captain register
  /// a vehicle the app cannot serve. Disabled is the third state, and the only
  /// honest one.
  final bool Function(T item)? disabledOf;

  @override
  State<AppDropdown<T>> createState() => _AppDropdownState<T>();
}

class _AppDropdownState<T> extends State<AppDropdown<T>> {
  final GlobalKey _fieldKey = GlobalKey();
  bool _touched = false;
  bool _searching = false;
  String _query = '';

  bool get _hasValue => widget.value != null;

  FieldError? get _failure => widget.error ?? widget.fieldValidator?.call(widget.value);

  bool get _success =>
      widget.showSuccessState && _touched && _failure == null && _hasValue;

  Future<void> _open() async {
    if (!widget.enabled) return;
    setState(() => _touched = true);
    if (widget.items.length <= widget.menuThreshold) {
      await _openMenu();
    } else {
      await _openSheet();
    }
  }

  Future<void> _openMenu() async {
    final RenderBox box = _fieldKey.currentContext!.findRenderObject()! as RenderBox;
    final Offset topLeft = box.localToGlobal(Offset.zero);
    final RelativeRect position = RelativeRect.fromLTRB(
      topLeft.dx,
      topLeft.dy + box.size.height,
      topLeft.dx + box.size.width,
      topLeft.dy,
    );
    final T? chosen = await showMenu<T>(
      context: context,
      position: position,
      items: widget.items.map((T item) {
        final bool off = widget.disabledOf?.call(item) ?? false;
        return PopupMenuItem<T>(
          value: item,
          enabled: !off,
          child: Text(
            widget.labelOf(item),
            style: AppTextStyles.body13(
              off ? AppColors.textSecondary : AppColors.textTitle,
            ),
          ),
        );
      }).toList(),
    );
    if (chosen != null) widget.onChanged(chosen);
  }

  Future<void> _openSheet() async {
    setState(() {
      _searching = true;
      _query = '';
    });
    final T? chosen = await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          final List<T> visible = widget.items
              .where((T item) =>
                  widget.labelOf(item).toLowerCase().contains(_query.toLowerCase()))
              .toList();
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    child: AppTextField(
                      autofocus: true,
                      hint: widget.label ?? widget.hint,
                      prefixIcon: Icons.search_rounded,
                      onChanged: (String value) => setSheetState(() => _query = value),
                    ),
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: visible.length,
                      itemBuilder: (BuildContext context, int index) {
                        final T item = visible[index];
                        final bool off = widget.disabledOf?.call(item) ?? false;
                        return ListTile(
                          enabled: !off,
                          title: Text(
                            widget.labelOf(item),
                            style: AppTextStyles.body13(
                              off ? AppColors.textSecondary : AppColors.textTitle,
                            ),
                          ),
                          trailing: item == widget.value
                              ? const Icon(Icons.check_rounded, size: 20)
                              : null,
                          onTap: off ? null : () => Navigator.of(sheetContext).pop(item),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() => _searching = false);
    if (chosen != null) widget.onChanged(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final FieldError? failure = _failure;
    final Color border = failure != null
        ? AppColors.danger
        : _success
            ? AppColors.accent
            : AppColors.inputBorder;
    final String? message =
        failure == null ? null : FieldValidators.message(context, failure);
    final String shown = _hasValue ? widget.labelOf(widget.value as T) : widget.hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.label != null && widget.label!.trim().isNotEmpty) ...<Widget>[
          Text(
            widget.label!,
            style: AppTextStyles.body13Strong(AppColors.textPrimary),
          ),
          AppSpacing.h6,
        ],
        Semantics(
          button: true,
          enabled: widget.enabled,
          label: widget.label ?? widget.hint,
          child: InkWell(
            key: widget.fieldKey,
            onTap: _open,
            borderRadius: AppRadius.mdAll,
            child: Container(
              key: _fieldKey,
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s16,
              ),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: AppRadius.mdAll,
                border: Border.all(color: border, width: 1.2),
              ),
              child: Row(
                children: <Widget>[
                  if (widget.icon != null) ...<Widget>[
                    Icon(
                      widget.icon,
                      size: 20,
                      color: widget.enabled
                          ? AppColors.textSecondary
                          : AppColors.textSecondary.withValues(alpha: 0.5),
                    ),
                    AppSpacing.w8,
                  ],
                  Expanded(
                    child: Text(
                      shown,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body13(
                        _hasValue ? AppColors.textTitle : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  // A spinner while the sheet is open says "loading", and
                  // nothing is loading: the list is right there. The chevron
                  // turns over instead, which is the same fact the sheet is
                  // showing — this field is open.
                  Icon(
                    _searching
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 22,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s4),
            child: Text(message, style: AppTextStyles.caption11(AppColors.danger)),
          )
        else if (widget.reserveMessageSpace)
          AppSpacing.h4,
      ],
    );
  }
}

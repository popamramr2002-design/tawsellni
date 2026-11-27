import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Generic labelled dropdown. `T` is the value type (an enum or a model), and
/// [labelOf] renders it, so caller code stays free of `DropdownMenuItem`.
class AppDropdown<T> extends StatelessWidget {
  const AppDropdown({
    super.key,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.value,
    this.label,
    this.hint = 'اختر',
    this.icon,
    this.validator,
    this.enabled = true,
    this.fieldKey,
  });

  final List<T> items;
  final String Function(T value) labelOf;
  final ValueChanged<T?> onChanged;
  final T? value;
  final String? label;
  final String hint;
  final IconData? icon;
  final String? Function(T?)? validator;
  final bool enabled;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final String identity = label ?? hint;
    return Semantics(
      label: label ?? hint,
      enabled: enabled,
      child: DropdownButtonFormField<T>(
        key: fieldKey ?? ValueKey<String>('app-dropdown-$identity'),
        initialValue: value,
        isExpanded: true,
        validator: validator,
        onChanged: enabled ? onChanged : null,
        icon: const Icon(Icons.expand_more_rounded, size: 22),
        style: AppTextStyles.body13(AppColors.textPrimary),
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon == null ? null : Icon(icon, size: 20),
        ),
        hint: Text(hint, style: AppTextStyles.body13(AppColors.textSecondary)),
        items: items
            .map(
              (T item) => DropdownMenuItem<T>(
                value: item,
                child: Text(
                  labelOf(item),
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

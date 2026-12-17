import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart' show AppLocalizations;
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

extension on BuildContext {
  AppLocalizations get _l10n => AppLocalizations.of(this);
}

/// Unified searchable combo box.
///
/// Opens a bottom sheet with live search, a clear action, and an "+ add new"
/// button that creates a new entry without losing the calling screen's data.
class AppComboBox<T> extends StatefulWidget {
  const AppComboBox({
    super.key,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.value,
    this.label,
    this.hint,
    this.prefixIcon,
    this.onAddNew,
    this.fieldKey,
  });

  final List<T> items;
  final String Function(T value) labelOf;
  final ValueChanged<T?> onChanged;
  final T? value;
  final String? label;
  final String? hint;
  final IconData? prefixIcon;
  final Future<T?> Function(BuildContext context, String query)? onAddNew;
  final Key? fieldKey;

  @override
  State<AppComboBox<T>> createState() => _AppComboBoxState<T>();
}

class _AppComboBoxState<T> extends State<AppComboBox<T>> {
  final List<String> _recent = <String>[];

  @override
  void initState() {
    super.initState();
    if (widget.value != null) {
      _recent.add(widget.labelOf(widget.value as T));
    }
  }

  @override
  void didUpdateWidget(covariant AppComboBox<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != null && widget.value != oldWidget.value) {
      final String label = widget.labelOf(widget.value as T);
      _recent.remove(label);
      _recent.insert(0, label);
    }
  }

  Future<void> _open() async {
    final T? selected = await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _ComboBoxSheet<T>(
        items: widget.items,
        labelOf: widget.labelOf,
        recent: _recent,
        value: widget.value,
        onAddNew: widget.onAddNew,
      ),
    );
    if (selected == null || !mounted) return;
    widget.onChanged(selected);
    final String label = widget.labelOf(selected);
    _recent.remove(label);
    _recent.insert(0, label);
  }

  void _clear() => widget.onChanged(null);

  @override
  Widget build(BuildContext context) {
    final String display = widget.value == null
        ? (widget.hint ?? context._l10n.t('comboSearchHint'))
        : widget.labelOf(widget.value as T);
    final bool hasValue = widget.value != null;

    return Semantics(
      button: true,
      label: widget.label ?? display,
      child: InkWell(
        key: widget.fieldKey ??
            ValueKey<String>('app-combo-${widget.label ?? widget.hint ?? 'field'}'),
        onTap: _open,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: widget.prefixIcon == null
                ? null
                : Icon(widget.prefixIcon, size: 20),
            suffixIcon: hasValue
                ? IconButton(
                    tooltip: context._l10n.t('comboClear'),
                    icon: const Icon(Icons.clear_rounded, size: 20),
                    onPressed: _clear,
                  )
                : const Icon(Icons.expand_more_rounded, size: 22),
          ),
          child: Text(
            display,
            style: AppTextStyles.body13(
              hasValue ? AppColors.textPrimary : AppColors.textSecondary,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

class _ComboBoxSheet<T> extends StatefulWidget {
  const _ComboBoxSheet({
    required this.items,
    required this.labelOf,
    required this.recent,
    required this.value,
    required this.onAddNew,
  });

  final List<T> items;
  final String Function(T value) labelOf;
  final List<String> recent;
  final T? value;
  final Future<T?> Function(BuildContext context, String query)? onAddNew;

  @override
  State<_ComboBoxSheet<T>> createState() => _ComboBoxSheetState<T>();
}

class _ComboBoxSheetState<T> extends State<_ComboBoxSheet<T>> {
  final TextEditingController _filter = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  List<T> get _visible {
    final String q = _query.trim().toLowerCase();
    final List<T> ordered = <T>[];
    final Set<String> seen = <String>{};
    for (final String label in widget.recent) {
      for (final T item in widget.items) {
        if (widget.labelOf(item) == label && !seen.contains(label)) {
          ordered.add(item);
          seen.add(label);
        }
      }
    }
    for (final T item in widget.items) {
      final String label = widget.labelOf(item);
      if (!seen.contains(label)) {
        ordered.add(item);
        seen.add(label);
      }
    }
    if (q.isEmpty) return ordered;
    return ordered
        .where((T item) => widget.labelOf(item).toLowerCase().contains(q))
        .toList(growable: false);
  }

  Future<void> _handleAdd() async {
    final cb = widget.onAddNew;
    if (cb == null) return;
    final T? created = await cb(context, _query.trim());
    if (created == null || !mounted) return;
    final String newLabel = widget.labelOf(created);
    T? existing;
    for (final T item in widget.items) {
      if (widget.labelOf(item) == newLabel) {
        existing = item;
        break;
      }
    }
    if (existing != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context._l10n.t('comboDuplicate'))),
        );
      }
      if (mounted) Navigator.of(context).pop(existing);
      return;
    }
    try {
      widget.items.add(created);
    } catch (_) {}
    if (mounted) Navigator.of(context).pop(created);
  }

  @override
  Widget build(BuildContext context) {
    final List<T> visible = _visible;

    return Container(
      key: const ValueKey<String>('app-combo-sheet'),
      height: MediaQuery.sizeOf(context).height * 0.75,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(AppSpacing.s24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              AppSpacing.h12,
              TextField(
                key: const ValueKey<String>('app-combo-search'),
                controller: _filter,
                autofocus: true,
                onChanged: (String value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: context._l10n.t('comboSearchHint'),
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _filter.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: AppColors.surfaceMuted,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              AppSpacing.h8,
              Expanded(
                child: visible.isEmpty
                    ? Center(
                        child: Text(
                          context._l10n.t('comboNoResults'),
                          style: AppTextStyles.body13(AppColors.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        itemCount: visible.length,
                        separatorBuilder: (BuildContext context, int index) =>
                            const Divider(height: 1),
                        itemBuilder: (BuildContext context, int index) {
                          final T item = visible[index];
                          final bool selected = widget.value != null &&
                              widget.labelOf(widget.value as T) ==
                                  widget.labelOf(item);
                          return ListTile(
                            key: ValueKey<String>(
                                'app-combo-item-${widget.labelOf(item)}'),
                            title: Text(
                              widget.labelOf(item),
                              style: AppTextStyles.body13(AppColors.textPrimary),
                            ),
                            trailing: selected
                                ? Icon(Icons.check_rounded,
                                    color: AppColors.primary)
                                : null,
                            onTap: () => Navigator.of(context).pop(item),
                          );
                        },
                      ),
              ),
              if (widget.onAddNew != null) ...<Widget>[
                const Divider(height: 1),
                AppSpacing.h8,
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('app-combo-add-new'),
                    onPressed: _handleAdd,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(context._l10n.t('comboAddNew')),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

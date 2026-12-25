import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/format/numbers.dart';
import '../../domain/entities/kitchen_filter.dart';
import '../../domain/entities/kitchen_models.dart';
import '../../providers/kitchen_providers.dart';

/// The customer's filter: category, unit, price ceiling and kitchen, in one
/// sheet, combinable rather than one at a time.
///
/// «محشي تحت ١٠٠ جنيه من مطبخ قريب» is four answers and one tap on «اعرض
/// النتائج». Everything here is a chip because everything here is a word from a
/// list the admin owns — no text field, so no second spelling of «محاشي».
class KitchenFilterSheet extends ConsumerStatefulWidget {
  const KitchenFilterSheet({super.key, required this.initial, required this.kitchens});

  final KitchenBrowseFilter initial;

  /// The kitchens to choose from, by id and name.
  final List<Kitchen> kitchens;

  /// Returns the filter the customer settled on, or null if she dismissed it.
  static Future<KitchenBrowseFilter?> show(
    BuildContext context, {
    required KitchenBrowseFilter initial,
    required List<Kitchen> kitchens,
  }) {
    return showModalBottomSheet<KitchenBrowseFilter>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      builder: (BuildContext context) =>
          KitchenFilterSheet(initial: initial, kitchens: kitchens),
    );
  }

  @override
  ConsumerState<KitchenFilterSheet> createState() => _KitchenFilterSheetState();
}

class _KitchenFilterSheetState extends ConsumerState<KitchenFilterSheet> {
  late KitchenBrowseFilter _draft = widget.initial;

  static const List<double> _priceCeilings = <double>[50, 100, 200, 500];

  void _toggleCategory(String name) {
    final Set<String> next = <String>{..._draft.categories};
    next.contains(name) ? next.remove(name) : next.add(name);
    setState(() => _draft = _draft.copyWith(categories: next));
  }

  void _toggleUnit(String name) {
    final Set<String> next = <String>{..._draft.units};
    next.contains(name) ? next.remove(name) : next.add(name);
    setState(() => _draft = _draft.copyWith(units: next));
  }

  void _setCeiling(double? value) {
    setState(() => _draft = value == null
        ? _draft.copyWith(clearMaxPrice: true)
        : _draft.copyWith(maxPrice: value));
  }

  void _setKitchen(String? id) {
    setState(() => _draft = id == null
        ? _draft.copyWith(clearKitchen: true)
        : _draft.copyWith(kitchenId: id));
  }

  @override
  Widget build(BuildContext context) {
    final List<String> categories = ref.watch(dishSectionsProvider).valueOrNull ?? const <String>[];
    final List<String> units = ref.watch(dishUnitsProvider).valueOrNull ?? const <String>[];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      minChildSize: 0.4,
      builder: (BuildContext context, ScrollController controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(AppSpacing.s16, AppSpacing.s12, AppSpacing.s16, AppSpacing.s24),
        children: <Widget>[
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: AppRadius.pillAll,
              ),
            ),
          ),
          AppSpacing.h12,
          Text(
            context.l10n.t('kitchenFilterTitle'),
            style: AppTextStyles.h4(),
          ),
          AppSpacing.h16,
          // «أصناف النهارده» is its own question, not a category: a cook can cook
          // محشي today and not tomorrow without it leaving the menu.
          Wrap(
            spacing: AppSpacing.s8,
            children: <Widget>[
              _chip(
                context.l10n.t('kitchenFilterToday'),
                _draft.onlyToday,
                () => setState(() => _draft = _draft.copyWith(onlyToday: !_draft.onlyToday)),
              ),
            ],
          ),
          AppSpacing.h16,
          _section(context.l10n.t('kitchenFilterCategory'), <Widget>[
            _chip(context.l10n.t('kitchenFilterAll'), _draft.categories.isEmpty,
                () => setState(() => _draft = _draft.copyWith(categories: <String>{}))),
            for (final String name in categories)
              _chip(name, _draft.categories.contains(name), () => _toggleCategory(name)),
          ]),
          AppSpacing.h16,
          _section(context.l10n.t('kitchenFilterUnit'), <Widget>[
            _chip(context.l10n.t('kitchenFilterAll'), _draft.units.isEmpty,
                () => setState(() => _draft = _draft.copyWith(units: <String>{}))),
            for (final String name in units)
              _chip(name, _draft.units.contains(name), () => _toggleUnit(name)),
          ]),
          AppSpacing.h16,
          _section(context.l10n.t('kitchenFilterPrice'), <Widget>[
            _chip(context.l10n.t('kitchenFilterAll'), _draft.maxPrice == null,
                () => _setCeiling(null)),
            for (final double ceiling in _priceCeilings)
              _chip(
                context.l10n.t('kitchenFilterUnder', <String, Object?>{
                  'amount': Numbers.number(ceiling),
                }),
                _draft.maxPrice == ceiling,
                () => _setCeiling(ceiling),
              ),
          ]),
          AppSpacing.h16,
          _section(context.l10n.t('kitchenFilterKitchen'), <Widget>[
            _chip(context.l10n.t('kitchenFilterAll'), _draft.kitchenId == null,
                () => _setKitchen(null)),
            for (final Kitchen kitchen in widget.kitchens)
              _chip(kitchen.name, _draft.kitchenId == kitchen.id, () => _setKitchen(kitchen.id)),
          ]),
          AppSpacing.h24,
          Row(
            children: <Widget>[
              // Clearing is the secondary action and reads as one: an outlined
              // button here wrapped «مسح الكل» onto two lines and competed with
              // the primary one for attention.
              Expanded(
                child: TextButton(
                  onPressed: () => setState(() => _draft = const KitchenBrowseFilter()),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  child: Text(context.l10n.t('kitchenFilterClear')),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(_draft),
                  child: Text(context.l10n.t('kitchenFilterApply')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> chips) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: AppTextStyles.body13Strong()),
          AppSpacing.h8,
          Wrap(spacing: AppSpacing.s8, runSpacing: AppSpacing.s8, children: chips),
        ],
      );

  Widget _chip(String label, bool selected, VoidCallback onTap) => GestureDetector(
        key: ValueKey<String>('kitchen-filter-chip-$label'),
        onTap: onTap,
        // One selected state, used by every chip in the sheet: filled, white on
        // the primary colour. The first version tinted the fill and coloured the
        // border, which at a glance read as "outlined" on one row and "filled" on
        // the next, and a person cannot tell outline from selected from disabled.
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : AppColors.surface,
            borderRadius: AppRadius.pillAll,
            border: Border.all(color: selected ? AppColors.primary : AppColors.border),
          ),
          child: Text(
            label,
            style: AppTextStyles.caption11Strong(
              selected ? AppColors.onPrimary : AppColors.textSecondary,
            ),
          ),
        ),
      );
}

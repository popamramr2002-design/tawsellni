import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../domain/entities/kitchen_models.dart';

/// The orders list that does not move under a finger.
///
/// The list is newest-first and the orders are polled, so a new order arriving
/// between the moment she reads a card and the moment she taps it used to put a
/// **different order** under her finger: the sheet then opened for the order she
/// had not been looking at, and the two order numbers disagreed. The numbers
/// were never wrong; the row had moved.
///
/// So a background refresh no longer re-orders what is already on screen. Rows
/// she can see keep their place, the ones whose contents changed are updated in
/// place, and a new order waits behind a «طلب جديد» bar she taps when she is
/// ready. Pull-to-refresh still merges everything at once, because that is her
/// own deliberate gesture and nothing is moving under her hand.
class StableOrderList extends StatefulWidget {
  const StableOrderList({
    super.key,
    required this.kitchenId,
    required this.orders,
    required this.itemBuilder,
  });

  final String kitchenId;
  final List<KitchenOrder> orders;
  final Widget Function(BuildContext context, KitchenOrder order) itemBuilder;

  @override
  State<StableOrderList> createState() => _StableOrderListState();
}

class _StableOrderListState extends State<StableOrderList> {
  /// The ids on screen, in the order they are drawn. Contents come from
  /// [StableOrderList.orders] every build; only the sequence is held here.
  final List<String> _drawn = <String>[];

  @override
  void initState() {
    super.initState();
    _drawn.addAll(widget.orders.map((KitchenOrder o) => o.id));
  }

  @override
  void didUpdateWidget(StableOrderList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kitchenId != widget.kitchenId) {
      // A different kitchen is a different list: start from what it has.
      _drawn
        ..clear()
        ..addAll(widget.orders.map((KitchenOrder o) => o.id));
    }
  }

  /// Orders the poll has that the screen is not showing yet.
  int get _waiting =>
      widget.orders.where((KitchenOrder o) => !_drawn.contains(o.id)).length;

  void _showNewOnes() {
    setState(() {
      _drawn
        ..clear()
        ..addAll(widget.orders.map((KitchenOrder o) => o.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, KitchenOrder> byId = <String, KitchenOrder>{
      for (final KitchenOrder order in widget.orders) order.id: order,
    };
    final List<KitchenOrder> rows = <KitchenOrder>[
      for (final String id in _drawn)
        if (byId[id] != null) byId[id]!,
    ];
    final int waiting = _waiting;
    return Column(
      children: <Widget>[
        if (waiting > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.s16,
              AppSpacing.s8,
              AppSpacing.s16,
              0,
            ),
            child: Material(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey<String>('cook-orders-new-bar'),
                onTap: _showNewOnes,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s12,
                    vertical: AppSpacing.s8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.arrow_upward_rounded, size: 16, color: AppColors.primaryDark),
                      AppSpacing.w8,
                      Text(
                        '$waiting',
                        key: const ValueKey<String>('cook-orders-new-count'),
                        style: AppTextStyles.caption11(AppColors.primaryDark)
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                      AppSpacing.w4,
                      // The word comes from the existing «جديد» key: a new ARB
                      // entry («{count} طلب جديد») belongs to whoever owns the
                      // strings, and this bar should not wait for it.
                      Text(
                        context.l10n.t('homeNew'),
                        style: AppTextStyles.caption11(AppColors.primaryDark)
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: ListView.separated(
            key: const ValueKey<String>('cook-orders-list'),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.s16,
              AppSpacing.s12,
              AppSpacing.s16,
              AppSpacing.s24,
            ),
            itemCount: rows.length,
            separatorBuilder: (_, __) => AppSpacing.h12,
            itemBuilder: (BuildContext context, int index) =>
                widget.itemBuilder(context, rows[index]),
          ),
        ),
      ],
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';

/// The page rhythm every service home shares with `/home`.
///
/// One pull-to-refresh over one list, the same gutter, and the same overscroll
/// on a short page: without [AlwaysScrollableScrollPhysics] a page with three
/// rows cannot be pulled at all, so the refresh silently did nothing on the
/// screens that had fewer items than the viewport.
///
/// A screen hands this widget its children and does not re-derive the padding,
/// so the four service homes cannot drift apart again. Anything that has to
/// stay pinned while the list scrolls (a search field, a chip row) stays outside
/// it, in the screen's own column.
class ServicePageBody extends StatelessWidget {
  const ServicePageBody({
    super.key,
    required this.onRefresh,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpacing.s16,
      AppSpacing.s12,
      AppSpacing.s16,
      AppSpacing.s24,
    ),
  });

  /// Runs while the indicator spins. The caller awaits the read it invalidated,
  /// or the indicator snaps back before the data arrives.
  final Future<void> Function() onRefresh;

  final List<Widget> children;

  /// Overridden only when the screen has something floating over the list, such
  /// as طازة's cart bar, and the last row has to clear it.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: children,
      ),
    );
  }
}

/// The small line a service home opens with, above its main control.
///
/// It is `/home`'s greeting line: same size, same secondary colour, same 8 pt
/// gap below. Kept as a widget so the opening line is one thing to restyle.
class ServicePageNote extends StatelessWidget {
  const ServicePageNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
      ),
    );
  }
}

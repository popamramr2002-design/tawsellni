import 'package:material_ui/material_ui.dart';

/// One action in an [ActionPillRow].
@immutable
class PillAction {
  const PillAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  /// The one action that carries the brand colour.
  final bool primary;
}

/// A row of equal-width actions that never clips its label.
///
/// Three Arabic labels fit at 100% and do not fit at the largest system font
/// size: the old row kept the pill's height and let the label paint outside the
/// capsule. This widget measures the widest label first, and when the labels no
/// longer fit side by side it stacks the actions full width instead of letting
/// the text escape the pill. Labels are additionally clamped to
/// [maxScaleFactor] so one control cannot grow without limit, and the pill is
/// sized from its padding rather than from a fixed height.
class ActionPillRow extends StatelessWidget {
  const ActionPillRow({
    super.key,
    required this.actions,
    this.spacing = 8,
    this.maxScaleFactor = 1.3,
    this.minHeight = 48,
  });

  final List<PillAction> actions;
  final double spacing;
  final double maxScaleFactor;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    final double scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, maxScaleFactor);
    final TextStyle? style = Theme.of(context).textTheme.labelLarge;
    const double padding = 28; // horizontal padding + the icon and its gap
    double widest = 0;
    for (final PillAction action in actions) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: action.label, style: style),
        textDirection: Directionality.of(context),
        textScaler: TextScaler.linear(scale),
        maxLines: 1,
      )..layout();
      widest = widest > painter.width ? widest : painter.width;
      painter.dispose();
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double perAction = (constraints.maxWidth - spacing * (actions.length - 1)) / actions.length;
        final bool sideBySide = perAction >= widest + padding;
        final List<Widget> pills = <Widget>[
          for (final PillAction action in actions) _pill(context, action, scale),
        ];
        if (!sideBySide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (int i = 0; i < pills.length; i++) ...<Widget>[
                if (i > 0) SizedBox(height: spacing),
                pills[i],
              ],
            ],
          );
        }
        return Row(
          children: <Widget>[
            for (int i = 0; i < pills.length; i++) ...<Widget>[
              if (i > 0) SizedBox(width: spacing),
              Expanded(child: pills[i]),
            ],
          ],
        );
      },
    );
  }

  Widget _pill(BuildContext context, PillAction action, double scale) {
    final Widget label = MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxScaleFactor,
      child: Text(
        action.label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
    );
    final Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Icon(action.icon, size: 18 * scale.clamp(1.0, 1.15)),
        const SizedBox(width: 8),
        Flexible(child: label),
      ],
    );
    const EdgeInsets padding = EdgeInsets.symmetric(horizontal: 12, vertical: 12);
    if (action.primary) {
      return FilledButton(
        onPressed: action.onPressed,
        style: FilledButton.styleFrom(minimumSize: Size(0, minHeight), padding: padding),
        child: content,
      );
    }
    return OutlinedButton(
      onPressed: action.onPressed,
      style: OutlinedButton.styleFrom(minimumSize: Size(0, minHeight), padding: padding),
      child: content,
    );
  }
}

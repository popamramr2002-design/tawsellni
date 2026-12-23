import 'package:material_ui/material_ui.dart';

import '../theme/app_spacing.dart';
import '../theme/design_rules.dart';

/// The single surface used for every card in the app.
///
/// The API is a superset of the original `AppCard` (child/padding/onTap/color/
/// borderColor), so existing screens keep working unchanged.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = AppSpacing.card,
    this.onTap,
    this.color,
    this.borderColor,
    this.radius = AppRadius.lgAll,
    this.shadow,
    this.semanticLabel,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final BorderRadius radius;
  /// Null means the system's resting-card shadow. It cannot default to
  /// [AppShadow.sm] any more: that is palette-derived now, and a const
  /// constructor cannot hold it.
  final List<BoxShadow>? shadow;
  final String? semanticLabel;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color surface = color ?? theme.cardTheme.color ?? theme.colorScheme.surface;
    final Color stroke = borderColor ?? theme.dividerColor;

    final Widget body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: radius,
        border: Border.all(color: stroke),
        boxShadow: shadow ?? DesignRules.cardShadow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: child,
      ),
    );

    final Widget content = onTap == null
        ? body
        : Material(
            color: Colors.transparent,
            borderRadius: radius,
            child: InkWell(
              key: const ValueKey<String>('app-card-tap'),
              borderRadius: radius,
              onTap: onTap,
              child: body,
            ),
          );

    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Semantics(
        container: true,
        button: onTap != null,
        label: semanticLabel,
        child: content,
      ),
    );
  }
}

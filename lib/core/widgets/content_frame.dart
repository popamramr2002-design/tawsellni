import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/design_rules.dart';

/// Keeps the app's content at a readable width on a wide window.
///
/// A PWA gets opened on a laptop, and at 1,600 pixels the home screen drew cards
/// 1,480 wide with their content hugging one edge - which reads as broken rather
/// than as a wide layout. Past [DesignRules.maxContentWidth] the content is
/// centred and the page colour is painted around it, so a laptop sees the same
/// app a phone does with room around it.
///
/// Applied once, in `main.dart`'s builder, so it holds for every screen - the
/// ones on [ServiceScaffold] and the ones that build their own Scaffold alike.
class ContentFrame extends StatelessWidget {
  const ContentFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.background,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: DesignRules.maxContentWidth),
          child: child,
        ),
      ),
    );
  }
}

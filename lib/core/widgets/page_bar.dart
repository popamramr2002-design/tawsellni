import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../router/app_router.dart';
import '../l10n/locale_controller.dart';
import '../theme/app_colors.dart';

/// Standard header for pushed screens: a back arrow plus a direct way home.
///
/// Pushed screens can be opened from a deep link where there is nothing to pop,
/// so the back arrow always falls back to the rider home instead of doing
/// nothing.
class AppPageBar extends StatelessWidget implements PreferredSizeWidget {
  const AppPageBar({
    super.key,
    required this.title,
    this.actions = const <Widget>[],
    this.showHome = true,
    this.fallbackLocation = AppRoutes.home,
  });

  final String title;
  final List<Widget> actions;
  final bool showHome;
  final String fallbackLocation;

  Future<void> _back(BuildContext context) async {
    // Same reason as ServiceScaffold: a test can pump this bar with no router
    // above it, and the go_router extensions assert one exists.
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
      } else {
        router.go(fallbackLocation);
      }
      return;
    }
    final NavigatorState navigator = Navigator.of(context);
    if (!await navigator.maybePop()) {
      navigator.pop();
    }
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: Text(title),
      // The same treatment ServiceScaffold draws, so a pushed screen and a
      // drawer screen share one header instead of two.
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1, thickness: 1, color: AppColors.border),
      ),
      leading: IconButton(
        tooltip: context.l10n.t('back'),
        onPressed: () => _back(context),
        // `arrow_back`, not `arrow_forward`: Material mirrors a directional
        // icon in an RTL layout, so `arrow_forward` draws a LEFT arrow and
        // every other back button in the app (login, ride booking, the cart)
        // draws a right one. The header is the first thing on the screen and
        // two screens disagreed about which way back is.
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      actions: <Widget>[
        ...actions,
        if (showHome)
          IconButton(
            tooltip: 'الرئيسية',
            onPressed: () => context.go(fallbackLocation),
            icon: const Icon(Icons.home_rounded),
          ),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// Small circular home shortcut used inside custom headers.
class HomeIconButton extends StatelessWidget {
  const HomeIconButton({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'الرئيسية',
      onPressed: () => context.go(AppRoutes.home),
      icon: Icon(Icons.home_rounded, color: color ?? AppColors.primaryDark),
    );
  }
}

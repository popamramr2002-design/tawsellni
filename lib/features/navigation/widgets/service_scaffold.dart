import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import 'captain_drawer.dart';
import 'service_drawer.dart';

/// The one scaffold every service, account and placeholder screen builds on.
///
/// It owns three things that must look identical everywhere: the drawer button
/// (`drawer-btn-<serviceId>`), the shared [ServiceDrawer] and the title bar.
/// A screen that keeps its own [Scaffold] would either lose the drawer or draw
/// a second app bar, which is why the screens below all return this widget.
class ServiceScaffold extends StatelessWidget {
  const ServiceScaffold({
    super.key,
    required this.serviceId,
    required this.title,
    required this.body,
    this.actions,
    this.screenKey,
    this.backgroundColor,
    this.showAppBar = true,
    this.bottomBar,
    this.bottomSheet,
    this.floatingActionButton,
    this.isCaptain = false,
  });

  /// `ride_intra`, `grocery`, `market`, `wallet` … — used for the drawer button
  /// key and the drawer's active row.
  final String serviceId;
  final String title;
  final Widget body;
  final List<Widget>? actions;

  /// The `ValueKey` the screen's widget tests already look for.
  final Key? screenKey;
  final Color? backgroundColor;
  final bool showAppBar;
  final Widget? bottomBar;
  final Widget? bottomSheet;
  final Widget? floatingActionButton;

  /// Captain screens get [CaptainDrawer] (dashboard, requests, earnings …)
  /// instead of the rider [ServiceDrawer], and their own drawer-button key so a
  /// test never confuses the two.
  final bool isCaptain;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: screenKey,
      backgroundColor: backgroundColor ?? AppColors.background,
      appBar: showAppBar
          ? AppBar(
              title: Text(title),
              // One header treatment for the whole app: the bar is the raised
              // surface, the page is the ground, and a hairline separates them.
              // Screens used to pass their own colours here, which is how the
              // same app grew a white bar, a cream bar and a dark green one.
              backgroundColor: AppColors.surface,
              foregroundColor: AppColors.textPrimary,
              elevation: 0,
              scrolledUnderElevation: 0,
              surfaceTintColor: Colors.transparent,
              bottom: PreferredSize(
                preferredSize: Size.fromHeight(1),
                child: Divider(height: 1, thickness: 1, color: AppColors.border),
              ),
              actions: actions,
              // A pushed screen gets a way back; a screen the drawer opened is
              // a root and keeps the drawer button. `Scaffold.of` needs a
              // context below the Scaffold, so the leading is built through a
              // Builder instead of using `context` directly.
              leading: Builder(
                builder: (BuildContext inner) {
                  // `maybeOf`, not `of`: a widget test that pumps a screen on its
                  // own has no router above it, and the extension asserts one
                  // exists. Inside the app this returns the router and nothing
                  // changes; without one it degrades to the Navigator instead of
                  // throwing while the bar builds.
                  final GoRouter? router = GoRouter.maybeOf(inner);
                  final bool canPop = router?.canPop() ?? Navigator.of(inner).canPop();
                  if (canPop) {
                    return IconButton(
                      key: ValueKey<String>('back-$serviceId'),
                      tooltip: context.l10n.t('back'),
                      icon: const Icon(Icons.arrow_forward_rounded),
                      onPressed: () {
                        if (router != null) {
                          router.pop();
                        } else {
                          Navigator.of(inner).maybePop();
                        }
                      },
                    );
                  }
                  return IconButton(
                    key: ValueKey<String>(
                      isCaptain ? 'captain-drawer-btn-$serviceId' : 'drawer-btn-$serviceId',
                    ),
                    tooltip: title,
                    icon: const Icon(Icons.menu_rounded),
                    onPressed: () => Scaffold.of(inner).openDrawer(),
                  );
                },
              ),
            )
          : null,
      drawer: isCaptain
          ? CaptainDrawer(currentScreen: serviceId)
          : ServiceDrawer(currentService: serviceId),
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomBar,
      bottomSheet: bottomSheet,
      body: SafeArea(top: !showAppBar, bottom: false, child: body),
    );
  }
}

/// The empty body of a screen that ships before its backend does. One place, so
/// two such screens cannot drift apart. الصنايعي has real screens now and دورات
/// is closed, so nothing uses it today; it stays for the next service that has
/// to say «قريباً» honestly instead of showing an empty page.
class ComingSoonBody extends StatelessWidget {
  const ComingSoonBody({
    super.key,
    required this.title,
    required this.message,
    required this.icon,
    required this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final IconData icon;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppSpacing.s20),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 44, color: AppColors.primaryDark),
            ),
            AppSpacing.h20,
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            AppSpacing.h8,
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            AppSpacing.h24,
            FilledButton.icon(
              key: const ValueKey<String>('coming-soon-notify'),
              onPressed: onAction,
              icon: const Icon(Icons.notifications_active_outlined, size: 18),
              label: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}

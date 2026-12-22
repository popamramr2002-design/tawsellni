import 'package:material_ui/material_ui.dart';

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
    this.appBarColor,
    this.appBarForeground,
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
  final Color? appBarColor;
  final Color? appBarForeground;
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
              backgroundColor: appBarColor ?? AppColors.surface,
              foregroundColor: appBarForeground ?? AppColors.textPrimary,
              elevation: 0,
              actions: actions,
              // `Scaffold.of` needs a context below the Scaffold, so the button
              // is built through a Builder instead of using `context` directly.
              leading: Builder(
                builder: (BuildContext inner) => IconButton(
                  key: ValueKey<String>(
                    isCaptain ? 'captain-drawer-btn-$serviceId' : 'drawer-btn-$serviceId',
                  ),
                  tooltip: title,
                  icon: const Icon(Icons.menu_rounded),
                  onPressed: () => Scaffold.of(inner).openDrawer(),
                ),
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../role_navigation.dart';
import 'captain_drawer.dart';
import 'delivery_agent_drawer.dart';
import 'service_drawer.dart';

/// The one scaffold every service, account and placeholder screen builds on.
///
/// It owns three things that must look identical everywhere: the drawer button
/// (`drawer-btn-<serviceId>`), the side menu and the title bar. A screen that
/// keeps its own [Scaffold] would either lose the drawer or draw a second app
/// bar, which is why the screens below all return this widget.
///
/// Which menu it is comes from the role in force, through [drawerOwnerFor], not
/// from the screen: a screen that named its own menu is how the courier's board
/// opened the customer's drawer.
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

  /// The menu this screen belongs to, used only while the account read has not
  /// answered yet (signed out, or the first frame after a restart). Once there
  /// is an account, its role decides — see [drawerOwnerFor] — and this flag is
  /// not consulted, so a courier's screen cannot fall back to the customer's
  /// menu the way `/delivery-agent/work` used to.
  ///
  /// It still names the drawer-button key of a captain screen, because the key
  /// is what a test taps before the drawer is built.
  final bool isCaptain;

  /// The menu to fall back to while there is no account to ask.
  DrawerOwner get _fallbackOwner =>
      isCaptain ? DrawerOwner.captain : DrawerOwner.customer;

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
                  // Home is always a root, whatever the stack looks like. After
                  // sign-up the stack can still pop, and treating that as
                  // "pushed" replaced the menu button with a back arrow — so a
                  // new customer's first screen had no way into the menu, and
                  // the role switcher lives there.
                  if (canPop && serviceId != 'home') {
                    return IconButton(
                      key: ValueKey<String>('back-$serviceId'),
                      tooltip: context.l10n.t('back'),
                      // Mirrored in RTL: `arrow_forward` draws a left arrow,
                      // which is the direction the rest of the app does not
                      // use for back. See `AppPageBar`.
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () {
                        if (router != null) {
                          router.pop();
                        } else {
                          Navigator.of(inner).maybePop();
                        }
                      },
                    );
                  }
                  return _DrawerButton(
                    serviceId: serviceId,
                    title: title,
                    fallbackOwner: _fallbackOwner,
                  );
                },
              ),
            )
          : null,
      drawer: _RoleDrawer(serviceId: serviceId, fallbackOwner: _fallbackOwner),
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomBar,
      bottomSheet: bottomSheet,
      body: SafeArea(top: !showAppBar, bottom: false, child: body),
    );
  }
}

/// The side menu a screen shows, chosen from the role in force.
///
/// It is a widget of its own, and a [ConsumerWidget], because that is what makes
/// the menu follow the role without anyone telling it to: the switch writes
/// `users.role` into `authControllerProvider`, this watches it, and the drawer
/// is rebuilt from the new role in the same frame. There is no second path and
/// nothing to invalidate by hand.
class _RoleDrawer extends ConsumerWidget {
  const _RoleDrawer({required this.serviceId, required this.fallbackOwner});

  final String serviceId;
  final DrawerOwner fallbackOwner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DrawerOwner owner = _ownerInForce(ref, fallbackOwner);
    return switch (owner) {
      DrawerOwner.captain => CaptainDrawer(currentScreen: serviceId),
      DrawerOwner.deliveryAgent => DeliveryAgentDrawer(currentScreen: serviceId),
      DrawerOwner.customer => ServiceDrawer(currentService: serviceId),
    };
  }
}

/// The app bar's drawer button, named after the menu it opens.
///
/// The key follows the owner so a test addresses the menu it is about: a
/// courier's screen is `delivery-agent-drawer-btn-<serviceId>`, and a test can
/// no longer tap "the drawer button" and find the wrong menu behind it.
class _DrawerButton extends ConsumerWidget {
  const _DrawerButton({
    required this.serviceId,
    required this.title,
    required this.fallbackOwner,
  });

  final String serviceId;
  final String title;
  final DrawerOwner fallbackOwner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DrawerOwner owner = _ownerInForce(ref, fallbackOwner);
    return IconButton(
      key: ValueKey<String>(drawerButtonKey(owner, serviceId)),
      tooltip: title,
      icon: const Icon(Icons.menu_rounded),
      onPressed: () => Scaffold.of(context).openDrawer(),
    );
  }
}

/// Whose menu this screen shows: the account's role once there is one, and the
/// screen's own declaration only while the account read is still unanswered.
DrawerOwner _ownerInForce(WidgetRef ref, DrawerOwner fallback) {
  final AppUser? user = ref.watch(currentUserProvider);
  return user == null ? fallback : drawerOwnerFor(user.role);
}

/// The drawer button's key for a menu: one name per owner, so the same screen
/// cannot be addressed as two different menus.
String drawerButtonKey(DrawerOwner owner, String serviceId) => switch (owner) {
      DrawerOwner.captain => 'captain-drawer-btn-$serviceId',
      DrawerOwner.deliveryAgent => 'delivery-agent-drawer-btn-$serviceId',
      DrawerOwner.customer => 'drawer-btn-$serviceId',
    };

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

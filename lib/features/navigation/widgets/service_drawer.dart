import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/tokens.dart' show AppControl;
import '../../../core/widgets/approved_ratings.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../rider_orders/data/platform_services.dart';
import '../../support/domain/entities/support_models.dart';
import '../../support/presentation/notifications_screen.dart';
import '../role_navigation.dart';
import 'kitchen_drawer.dart';
import 'role_switch_sheet.dart';
import '../../../core/format/numbers.dart';
import '../../../core/utils/formatters.dart';

/// One row of the drawer. Every row carries `drawer-item-<id>` so tests and the
/// admin preview address it without depending on a language.
class DrawerNavItem extends StatelessWidget {
  const DrawerNavItem({
    super.key,
    required this.id,
    required this.icon,
    required this.label,
    this.subtitle,
    this.badge = 0,
    this.active = false,
    this.keyPrefix = 'drawer-item',
    this.onTap,
  });

  final String id;
  final IconData icon;
  final String label;
  final String? subtitle;
  final int badge;
  final bool active;

  /// `drawer-item-<id>` for the rider drawer, `captain-drawer-item-<id>` for the
  /// captain one, so the two rows with the same id never share a key.
  final String keyPrefix;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color tint = active ? AppColors.primaryDark : AppColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: 1),
      child: Material(
        color: active ? AppColors.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: ValueKey<String>('$keyPrefix-$id'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: <Widget>[
                Icon(icon, size: 21, color: tint),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        // The scale, not Material's labelLarge: a row's name
                        // needs the 14 step's room for Arabic descenders, and
                        // a `fontWeight:` at the call site is what the
                        // typography gate exists to stop.
                        style: active
                            ? AppTextStyles.label14Strong(AppColors.primaryDark)
                            : AppTextStyles.label14(AppColors.textPrimary),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption11Row(),
                        ),
                    ],
                  ),
                ),
                if (badge > 0)
                  Badge(
                    backgroundColor: AppColors.danger,
                    label: Text(
                      badge > 99 ? '+99' : '$badge',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `الخدمات` / `الحساب` — a quiet heading between groups.
class DrawerSectionLabel extends StatelessWidget {
  const DrawerSectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.s20, AppSpacing.s12, AppSpacing.s20, 6),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
      ),
    );
  }
}

/// The drawer's one role row: «تبديل الدور», naming the role in force.
///
/// It replaces the block of role rows both drawers used to carry — the work of
/// every role the account held, and an invitation for every role it did not.
/// One row, one sheet; the sheet is `role_switch_sheet.dart`.
///
/// It is pinned above the footer by both drawers, which is why it lives here
/// with the other row widgets rather than inside either drawer.
class RoleSwitchRow extends StatelessWidget {
  const RoleSwitchRow({
    super.key,
    required this.keyPrefix,
    required this.inForce,
    required this.onOpened,
  });

  /// `drawer-item` or `captain-drawer-item`, so the two drawers keep their own
  /// keys for the same row.
  final String keyPrefix;

  /// The role the account is acting as, or null before the account is read.
  final RoleSwitchEntry? inForce;
  final VoidCallback onOpened;

  @override
  Widget build(BuildContext context) {
    final RoleSwitchEntry? entry = inForce;
    return DrawerNavItem(
      id: 'switch-role',
      keyPrefix: keyPrefix,
      icon: Icons.swap_horiz_rounded,
      label: context.l10n.t('drawerSwitchRole'),
      // The subtitle is the answer to "which role am I in?" without opening
      // anything: the row is the state as well as the door.
      subtitle: entry == null ? null : context.l10n.t(entry.labelKey),
      onTap: onOpened,
    );
  }
}

/// Avatar, name and rating; tapping it opens the account screen.
class UserDrawerHeader extends StatelessWidget {
  const UserDrawerHeader({
    super.key,
    required this.name,
    required this.phone,
    required this.rating,
    required this.onTap,
  });

  final String name;
  final String phone;
  /// Null until somebody rates the account. There is no default: a new
  /// account has no rating, and printing 5.0 for it invents one.
  final double? rating;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const ValueKey<String>('drawer-header'),
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s20,
          AppSpacing.s20,
          AppSpacing.s20,
          AppSpacing.s16,
        ),
        decoration: BoxDecoration(gradient: AppColors.headerGradient),
        child: Row(
          children: <Widget>[
            // Every value here used to be typed in: 16/700 for the name,
            // 12/400 for the phone, 20/700 for the initial, `Colors.white70`
            // for the two muted lines. The drawer is the first thing a rider
            // opens, and `navigation/widgets` sits outside the design guard's
            // net (see `test/design_guard_test.dart`), so it had drifted into
            // its own private scale. Same pixels, from the tokens.
            CircleAvatar(
              radius: AppControl.avatar,
              backgroundColor: AppColors.onPrimary.withValues(alpha: 0.25),
              // A fresh account has no name yet; an empty `characters.first`
              // would throw inside the drawer.
              child: name.isEmpty
                  ? Icon(Icons.person_rounded,
                      color: AppColors.onPrimary, size: AppControl.avatar)
                  : Text(
                      name.characters.first,
                      style: AppTextStyles.monogram(
                          AppTextStyles.sizeH2, AppColors.onPrimary),
                    ),
            ),
            AppSpacing.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    name.isEmpty ? context.l10n.t('drawer_user_fallback') : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.h3(AppColors.onPrimary),
                  ),
                  if (phone.isNotEmpty)
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        phone,
                        maxLines: 1,
                        style: AppTextStyles.caption11(AppColors.onPrimary),
                      ),
                    ),
                  if (rating != null) ...<Widget>[
                    AppSpacing.h4,
                    Row(
                      children: <Widget>[
                        Icon(Icons.star_rounded,
                            size: AppControl.chipIcon,
                            color: AppColors.onPrimary),
                        AppSpacing.w4,
                        Text(
                          rating!.fmt(1),
                          style: AppTextStyles.caption11(AppColors.onPrimary),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_left_rounded, color: AppColors.onPrimary),
          ],
        ),
      ),
    );
  }
}

/// A drawer destination. [serviceId] is also the active-state key: only the
/// screens that own a service id can be highlighted.
@immutable
class DrawerEntry {
  const DrawerEntry(this.id, this.icon, this.labelKey, this.location,
      {this.serviceCode});

  final String id;
  final IconData icon;
  final String labelKey;
  final String location;

  /// The `services.code` this row opens, when the row is a service. The drawer
  /// then reads the name the admin panel owns instead of a constant, so a name
  /// he changes in the panel reaches the tile and the drawer together; the
  /// [labelKey] string is only the fallback for a catalogue with no such row.
  final String? serviceCode;
}

/// The panel's name for a service, or null when the catalogue has no row for it
/// (or has not loaded yet), which leaves the drawer's own label in place.
String? catalogueServiceName(String code) {
  for (final PlatformService service in PlatformServicesCatalog.active) {
    if (service.code == code) {
      final String name = service.name.trim();
      if (name.isNotEmpty) return name;
    }
  }
  return null;
}

/// One row's label: the catalogue's name when it has one, the drawer's own
/// string otherwise.
String drawerEntryLabel(AppLocalizations l10n, DrawerEntry entry) {
  final String? code = entry.serviceCode;
  if (code != null) {
    final String? name = catalogueServiceName(code);
    if (name != null) return name;
  }
  return l10n.t(entry.labelKey);
}

/// Set to `true` to bring the other rider services (ship, market, handyman)
/// back into the sidebar. They stay hidden by default for the
/// passenger-only launch; flipping this one constant is all it takes to show
/// them again.
const bool kShowAllRiderServices = false;

/// The app's only cross-service navigation.
///
/// Two groups: the transport services (داخل المدينة، خارج المدينة، الشحن، طازة
/// ماركت، صنايعي) and the account shortcuts. دورات is not one of them: it was
/// closed rather than hidden, so nothing here points at it. The ride and shipping rows
/// belong here: a rider who is on `/market` or `/wallet` should reach a booking
/// without walking back to Home first.
class ServiceDrawer extends ConsumerWidget {
  const ServiceDrawer({super.key, required this.currentService});

  /// The open screen's id (`home`, `market`, `handyman`, `wallet`, `orders`,
  /// `notifications`, `settings`), used for the active highlight.
  final String currentService;

  static const List<DrawerEntry> _allRiderServices = <DrawerEntry>[
    // «توصيل» is the inside-city product everywhere: the same route the home
    // ride row opens. Between-city travel has its own entry on Home.
    DrawerEntry('delivery', Icons.local_taxi_rounded, 'ride_delivery', AppRoutes.rideIntra,
        serviceCode: 'ride'),
    // «أكل بيتي» had no row in this drawer at all. It is a launched product with
    // a storefront, a cart and a checkout, and the only way in was a card on
    // Home, so a customer who was anywhere else could not reach the kitchens
    // from the menu they open everywhere. It is deliberately *not* behind
    // [kShowAllRiderServices]: that flag hides the services that were never
    // launched, and this one is live.
    DrawerEntry('kitchens', Icons.restaurant_menu_rounded, 'kitchenListTitle',
        AppRoutes.kitchens, serviceCode: 'kitchens'),
    DrawerEntry('ship', Icons.local_shipping_rounded, 'drawer_ship', AppRoutes.ship,
        serviceCode: 'ship'),
    // «البقالة» is the market door. The owner retired «طازة ماركت» and kept the
    // grocery flow, so the drawer row that pointed at the old screen points at
    // this one — one entry, not two. `drawer_grocery` was an orphan string
    // until now: a label for a door nobody had cut.
    DrawerEntry('grocery', Icons.shopping_basket_rounded, 'drawer_grocery',
        AppRoutes.grocery, serviceCode: 'grocery'),
    DrawerEntry('handyman', Icons.handyman_rounded, 'drawer_handyman', AppRoutes.handyman,
        serviceCode: 'artisan'),
  ];

  /// Only the passenger (ride) service is shown in the sidebar for the launch;
  /// the rest stay registered in [_allRiderServices] so they can be brought back
  /// by flipping [kShowAllRiderServices].
  static List<DrawerEntry> get services => kShowAllRiderServices
      ? _allRiderServices
      : <DrawerEntry>[
          _allRiderServices.first,
          _allRiderServices.firstWhere((DrawerEntry entry) => entry.id == 'kitchens'),
          // «البقالة» is here for the same reason «أكل بيتي» is: it is a live
          // product, and a door behind [kShowAllRiderServices] is not a door —
          // the owner retired «طازة ماركت» so this could be the way in, and a
          // row that only appears when a constant flips would have left him
          // with no market at all. Ship and handyman stay behind the flag.
          _allRiderServices.firstWhere((DrawerEntry entry) => entry.id == 'grocery'),
        ];

  /// The kitchen's own work, for the cook role only.
  ///
  /// A cook's drawer used to be the customer's menu with one extra row in it,
  /// and the way she reached her menu and her shop's details was a three-tab bar
  /// under her orders. So the menu was in two places, signing out was in three,
  /// and the word «الإعدادات» opened the app's settings from the drawer and her
  /// kitchen's settings from the bar. Her work has one group in the one drawer
  /// now, and the bar is gone.
  static const List<DrawerEntry> cookWork = <DrawerEntry>[
    DrawerEntry('cook-orders', Icons.receipt_long_rounded, 'cookOrdersTitle',
        AppRoutes.cook),
    DrawerEntry('cook-menu', Icons.restaurant_menu_rounded, 'cookMenuTitle',
        AppRoutes.cookMenu),
    DrawerEntry('cook-hours', Icons.schedule_rounded, 'cookHoursTitle',
        AppRoutes.cookHours),
    // «بيانات المطبخ», not «الإعدادات»: the app's own settings keep that word in
    // this drawer, and two screens answering to one name is the defect being
    // fixed here, not a label choice.
    DrawerEntry('cook-shop', Icons.storefront_rounded, 'cookShopDetails',
        AppRoutes.cookSettings),
  ];

  static const List<DrawerEntry> account = <DrawerEntry>[
    DrawerEntry('wallet', Icons.account_balance_wallet_rounded, 'drawer_wallet', AppRoutes.wallet),
    DrawerEntry('orders', Icons.receipt_long_rounded, 'drawer_orders', AppRoutes.orders),
    // The door I promised him for the parcels screen: under orders, opening the
    // same screen on its «شحناتى» tab.
    DrawerEntry(
      'shipments',
      Icons.local_shipping_outlined,
      'drawer_shipments',
      '${AppRoutes.orders}?tab=shipments',
    ),
    DrawerEntry(
      'notifications',
      Icons.notifications_none_rounded,
      'drawer_notifications',
      AppRoutes.notifications,
    ),
    // The two rows the home screen used to carry at its lowest weight. They
    // are real features, so they keep a door; they are not services, so the
    // door is here and not beside the six tiles.
    DrawerEntry('guest', Icons.person_add_alt_1_rounded, 'guestSectionTitle', AppRoutes.rideGuest),
    DrawerEntry('safety', Icons.shield_outlined, 'safetyAndPrivacy', AppRoutes.safetySettings),
    DrawerEntry('settings', Icons.settings_rounded, 'drawer_settings', AppRoutes.settings),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppUser? user = ref.watch(currentUserProvider);
    // The role rule, from the one place that states it. The rider role is not
    // in this list: this drawer *is* the customer's work, so a rider row here
    // would be the drawer naming itself.
    final RoleFacts facts = RoleFacts.watch(ref, user: user);
    // One role row instead of a row per role. The sheet it opens holds the
    // roles the account holds, its applications in flight and «أضف دور».
    final RoleSwitcher switcher = roleSwitcher(
      user: user,
      facts: facts,
      current: UserRole.rider,
    );
    final RoleSwitchEntry? inForce = switcher.held
        .where((RoleSwitchEntry entry) => entry.current)
        .firstOrNull;
    final int unread = ref
            .watch(notificationsProvider)
            .valueOrNull
            ?.where((AppNotification n) => n.readAt == null)
            .length ??
        0;
    final double? balance = ref.watch(walletSummaryForProvider(false)).valueOrNull?.balance;

    // The role in force, not the screen: the drawer is one widget shown on every
    // screen she opens, and what changes with her role is the work group at the
    // top of it. Read here so no screen has to declare its own menu.
    final bool kitchenRole = user?.role == UserRole.cook;

    // Her drawer is the one the owner chose: a header block, foldable groups,
    // one icon family. The customer's drawer below is unchanged for this pass.
    if (kitchenRole) {
      return KitchenDrawer(
        currentService: currentService,
        user: user,
        balance: balance,
        unread: unread,
        inForceLabel: inForce == null ? null : l10n.t(inForce.labelKey),
        onSwitchRole: () => _switchRole(context, inForce),
      );
    }

    return Drawer(
      key: const ValueKey<String>('service-drawer'),
      backgroundColor: AppColors.surface,
      child: SafeArea(
        child: Column(
          children: <Widget>[
            UserDrawerHeader(
              name: Numbers.western(user?.name ?? ''),
              phone: PhoneUtils.local(user?.phone ?? ''),
              rating: (user?.ratingsCount ?? 0) > 0 ? user?.rating : null,
              onTap: () => _go(context, AppRoutes.account, currentService),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: <Widget>[
                  if (kitchenRole) ...<Widget>[
                    DrawerSectionLabel(l10n.t('drawer_my_work')),
                    for (final DrawerEntry entry in cookWork)
                      DrawerNavItem(
                        id: entry.id,
                        icon: entry.icon,
                        label: drawerEntryLabel(l10n, entry),
                        active: currentService == entry.id,
                        onTap: () => _go(context, entry.location, currentService),
                      ),
                    const Divider(height: 18),
                  ],
                  DrawerSectionLabel(l10n.t('drawer_services')),
                  for (final DrawerEntry entry in services)
                    DrawerNavItem(
                      id: entry.id,
                      icon: entry.icon,
                      label: drawerEntryLabel(l10n, entry),
                      active: currentService == entry.id,
                      onTap: () => _go(context, entry.location, currentService),
                    ),
                  // A cook orders from other kitchens, so her own panel is work
                  // of the role she holds and belongs in the menu she opens on
                  // every screen: «أكل بيتي» above is the customer's door, this
                  // is hers. It is not an invitation and never was — a woman
                  // with a kitchen is not offered one.
                  // Inside her own «شغلي» group when she is acting as the cook:
                  // the row there is the same door, and a second row to her
                  // orders is the duplication this drawer is being cleaned of.
                  if (!kitchenRole &&
                      switcher.held.any((RoleSwitchEntry entry) => entry.role == UserRole.cook))
                    DrawerNavItem(
                      id: 'cook-panel',
                      icon: Icons.soup_kitchen_rounded,
                      label: l10n.t('cookPanelEntry'),
                      active: currentService == 'cook-panel',
                      onTap: () => _go(context, AppRoutes.cook, currentService),
                    ),
                  const Divider(height: 18),
                  DrawerSectionLabel(l10n.t('drawer_account')),
                  // The customer's own ratings, first in the section: he went
                  // looking for it and it was not here at all. A sheet, not a
                  // route — the same list the captain's profile opens, and the
                  // only place either side reads a rating written about them:
                  // approved only, anonymous, with the approval date.
                  //
                  // The drawer closes first and the sheet opens under the
                  // Navigator's own context, because this row's context dies
                  // with the drawer.
                  DrawerNavItem(
                    id: 'my-ratings',
                    icon: Icons.star_rounded,
                    label: l10n.t('drawer_my_ratings'),
                    active: false,
                    onTap: () {
                      final NavigatorState navigator = Navigator.of(context);
                      navigator.pop();
                      showApprovedRatingsSheet(navigator.context);
                    },
                  ),
                  for (final DrawerEntry entry in account)
                    DrawerNavItem(
                      id: entry.id,
                      icon: entry.icon,
                      label: drawerEntryLabel(l10n, entry),
                      active: currentService == entry.id,
                      subtitle: entry.id == 'wallet' && balance != null
                          ? l10n.money(balance)
                          : null,
                      badge: entry.id == 'notifications' ? unread : 0,
                      onTap: () => _go(context, entry.location, currentService),
                    ),
                ],
              ),
            ),
            // The one role row is pinned above the footer instead of scrolling
            // with the list: a row at the bottom of a scrollable list is cut in
            // half at rest, and «تبديل الدور» is the row that changes what the
            // whole menu is — it should be whole the moment the drawer opens.
            //
            // The old «مندوب توصيل» row and «التبديل إلى كابتن» are both inside
            // the sheet now: the work of a role he holds under «أدوارك», the
            // invitation to one he does not under «أضف دور».
            const Divider(height: 1),
            RoleSwitchRow(
              keyPrefix: 'drawer-item',
              inForce: inForce,
              onOpened: () => _switchRole(context, inForce),
            ),
            const Divider(height: 1),
            const LanguageDrawerItem(),
            // Signing out has one home for the kitchen role: the account screen,
            // where the name at the top of this drawer already opens. It used to
            // be here, on her panel's bar and on the account screen at once. The
            // other roles keep the row until their own pass.
            if (!kitchenRole) const LogoutDrawerItem(),
            AppSpacing.h8,
          ],
        ),
      ),
    );
  }

  /// Opens the role sheet, then closes this drawer and follows what it chose.
  Future<void> _switchRole(BuildContext context, RoleSwitchEntry? inForce) async {
    final NavigatorState navigator = Navigator.of(context);
    final RoleSheetOutcome? outcome = await showRoleSwitchSheet(
      context,
      current: inForce?.role ?? UserRole.rider,
    );
    if (outcome == null) return;
    navigator.pop();
    if (!context.mounted) return;
    applyRoleSheetOutcome(context, outcome);
  }
}

/// `English` while the app is Arabic and `العربية` while it is English: the row
/// always names the language you get, not the one you are in.
class LanguageDrawerItem extends ConsumerWidget {
  const LanguageDrawerItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DrawerNavItem(
      id: 'language',
      icon: Icons.translate_rounded,
      label: context.l10n.t('drawer_switch_language'),
      onTap: () async {
        final Locale next =
            context.l10n.isArabic ? AppLocalizations.english : AppLocalizations.arabic;
        // In memory first so the frame after `pop` already reads the new ARB.
        ref.read(localeProvider.notifier).state = next;
        Navigator.of(context).pop();
        await LocalePreference.save(next);
      },
    );
  }
}

/// Logout always asks: a drawer row under Settings is easy to hit by mistake.
class LogoutDrawerItem extends ConsumerWidget {
  const LogoutDrawerItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DrawerNavItem(
      id: 'logout',
      icon: Icons.logout_rounded,
      label: context.l10n.t('drawer_logout'),
      onTap: () async {
        final AppLocalizations l10n = context.l10n;
        final bool? confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext dialog) => AlertDialog(
            title: Text(l10n.t('drawer_logout')),
            content: Text(l10n.t('drawer_logout_confirm')),
            actions: <Widget>[
              TextButton(
                key: const ValueKey<String>('drawer-logout-cancel'),
                onPressed: () => Navigator.of(dialog).pop(false),
                child: Text(l10n.t('cancel')),
              ),
              FilledButton(
                key: const ValueKey<String>('drawer-logout-confirm'),
                onPressed: () => Navigator.of(dialog).pop(true),
                child: Text(l10n.t('drawer_logout')),
              ),
            ],
          ),
        );
        if (confirmed != true || !context.mounted) return;
        Navigator.of(context).pop();
        await ref.read(authControllerProvider.notifier).signOut();
      },
    );
  }
}

/// Closes the drawer, then moves — unless the destination is already open,
/// where `go` would rebuild the screen and lose its scroll position.
/// Opens a drawer destination from anywhere that draws a drawer row.
void openFromDrawer(BuildContext context, String location, String currentService) =>
    _go(context, location, currentService);

void _go(BuildContext context, String location, String currentService) {
  final GoRouter router = GoRouter.of(context);
  final String id = switch (location) {
    AppRoutes.ride => 'delivery',
    AppRoutes.rideIntra => 'delivery',
    AppRoutes.rideInter => 'delivery',
    AppRoutes.ship => 'ship',
    AppRoutes.market => 'market',
    AppRoutes.grocery => 'grocery',
    AppRoutes.handyman => 'handyman',
    AppRoutes.wallet => 'wallet',
    AppRoutes.orders => 'orders',
    AppRoutes.notifications => 'notifications',
    AppRoutes.settings => 'settings',
    _ => '',
  };
  Navigator.of(context).pop();
  if (id.isNotEmpty && id == currentService) return;
  // `push`, not `go`: Back must return to the screen the rider came from
  // instead of closing the app.
  unawaited(router.push<void>(location));
}

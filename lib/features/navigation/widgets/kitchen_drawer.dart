import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/settings/drawer_fold.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/tokens.dart' show AppControl;
import '../../../core/utils/formatters.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../kitchens/domain/entities/kitchen_models.dart';
import '../../kitchens/providers/kitchen_providers.dart';
import 'service_drawer.dart' show DrawerEntry, ServiceDrawer, openFromDrawer;

/// How a portrait URL becomes an image.
///
/// A seam, not a test hook: the app resolves a URL with [NetworkImage], and the
/// golden suite — which has no network and must not have one — overrides it with
/// the bytes of a fixture. Nothing else about the header changes between the two.
final Provider<ImageProvider Function(String)> portraitImageProvider =
    Provider<ImageProvider Function(String)>((Ref ref) => (String url) => NetworkImage(url));

/// The kitchen's drawer.
///
/// One drawer, her work first, and every group foldable. The shape the owner
/// chose: the header is a block rather than a row (her name, her kitchen's own
/// name, the rating, and one action that says where it goes), the groups open
/// and shut at the app's tempo, the open set is remembered, and the row she is
/// on is the only white surface in the panel — a filled icon chip names a row,
/// but a lifted surface separates it, and separation is what survives a raised
/// font size.
///
/// One icon family, outlined, at 20 px: the filled rounded glyphs this drawer
/// used to mix read as twelve separate decisions at that size.
class KitchenDrawer extends ConsumerStatefulWidget {
  const KitchenDrawer({
    super.key,
    required this.currentService,
    required this.user,
    required this.balance,
    required this.unread,
    required this.inForceLabel,
    required this.onSwitchRole,
  });

  final String currentService;
  final AppUser? user;
  final double? balance;
  final int unread;

  /// The role the account is acting as, named, or null before the read answers.
  final String? inForceLabel;
  final VoidCallback onSwitchRole;

  @override
  ConsumerState<KitchenDrawer> createState() => _KitchenDrawerState();
}

/// One row of the drawer: where it goes and what it says.
class _KEntry {
  const _KEntry(this.id, this.icon, this.labelKey, this.location, {this.trailing});
  final String id;
  final IconData icon;
  final String labelKey;
  final String location;
  final String? trailing;
}

/// The kitchen's own work. Ids match the rows the rest of the app already
/// addresses (`cook-orders` is her panel's service id), so a test that taps a
/// row does not need to know which drawer drew it.
const List<_KEntry> _work = <_KEntry>[
  _KEntry('cook-panel', Icons.receipt_long_outlined, 'cookOrdersTitle', AppRoutes.cook),
  _KEntry('cook-menu', Icons.restaurant_menu_outlined, 'cookMenuTitle', AppRoutes.cookMenu),
  _KEntry('cook-hours', Icons.schedule_outlined, 'cookHoursTitle', AppRoutes.cookHours),
  _KEntry('cook-shop', Icons.storefront_outlined, 'cookShopDetails', AppRoutes.cookSettings),
];

/// One family, chosen for how the twelve read together at 20 px. The ids are the
/// drawer's own; only the glyph is decided here.
IconData _outlinedFor(String id) => switch (id) {
      'delivery' => Icons.local_taxi_outlined,
      'kitchens' => Icons.restaurant_outlined,
      'grocery' => Icons.local_grocery_store_outlined,
      'ship' => Icons.local_shipping_outlined,
      'handyman' => Icons.handyman_outlined,
      'wallet' => Icons.account_balance_wallet_outlined,
      'orders' => Icons.receipt_long_outlined,
      'shipments' => Icons.local_shipping_outlined,
      'notifications' => Icons.notifications_none_outlined,
      'guest' => Icons.person_add_alt_1_outlined,
      'safety' => Icons.shield_outlined,
      'settings' => Icons.settings_outlined,
      'my-ratings' => Icons.star_outline,
      _ => Icons.circle_outlined,
    };

class _KitchenDrawerState extends ConsumerState<KitchenDrawer> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final CookKitchen? kitchen = ref.watch(myKitchensProvider).valueOrNull?.firstOrNull;
    final Set<String> open = ref.watch(openDrawerGroupsProvider);

    void toggle(String id) {
      final Set<String> next = <String>{...open};
      if (!next.remove(id)) next.add(id);
      ref.read(openDrawerGroupsProvider.notifier).state = next;
      DrawerFold.save(next);
    }

    final List<_KEntry> services = <_KEntry>[
      for (final DrawerEntry entry in ServiceDrawer.services)
        _KEntry(entry.id, _outlinedFor(entry.id), entry.labelKey, entry.location),
    ];
    // A cook is a customer too: the storefront is a door from her drawer even
    // when the shared list leaves it out for her role. Without it she has no way
    // back to «أكل بيتي» from the drawer she stands in.
    if (!services.any((_KEntry e) => e.id == 'kitchens')) {
      services.insert(
        0,
        _KEntry('kitchens', _outlinedFor('kitchens'), 'kitchenListTitle', AppRoutes.kitchens),
      );
    }
    final List<_KEntry> account = <_KEntry>[
      for (final DrawerEntry entry in ServiceDrawer.account)
        _KEntry(
          entry.id,
          _outlinedFor(entry.id),
          entry.labelKey,
          entry.location,
          trailing: entry.id == 'wallet' && widget.balance != null
              ? l10n.money(widget.balance!)
              : null,
        ),
    ];

    return Drawer(
      key: const ValueKey<String>('kitchen-drawer'),
      backgroundColor: AppColors.background,
      child: SafeArea(
        child: Column(
          children: <Widget>[
            _header(context, l10n, kitchen),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.only(top: AppSpacing.s8, bottom: AppSpacing.s16),
                children: <Widget>[
                  for (final List<Object> group in <List<Object>>[
                    <Object>['work', l10n.t('drawer_my_work'), _work],
                    <Object>['services', l10n.t('drawer_services'), services],
                    <Object>['account', l10n.t('drawer_account'), account],
                  ])
                    _FoldSection(
                      id: group[0] as String,
                      title: group[1] as String,
                      entries: group[2] as List<_KEntry>,
                      open: open.contains(group[0]),
                      onToggle: toggle,
                      controller: _scroll,
                      currentService: widget.currentService,
                      unread: widget.unread,
                      onOpen: (String location) =>
                          openFromDrawer(context, location, widget.currentService),
                    ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 1, color: AppColors.border),
            _footerRow(
              id: 'switch-role',
              icon: Icons.swap_horiz,
              label: l10n.t('drawerSwitchRole'),
              subtitle: widget.inForceLabel,
              onTap: widget.onSwitchRole,
            ),
            _footerRow(
              id: 'language',
              icon: Icons.translate,
              label: l10n.t('drawer_switch_language'),
              subtitle: null,
              onTap: () async {
                final Locale next = l10n.isArabic ? AppLocalizations.english : AppLocalizations.arabic;
                ref.read(localeProvider.notifier).state = next;
                Navigator.of(context).pop();
                await LocalePreference.save(next);
              },
            ),
            AppSpacing.h8,
          ],
        ),
      ),
    );
  }

  /// Her photo, or her initial when there is none.
  ///
  /// The circle is a fixed 76 px whatever the type scale is: the header's name
  /// has one line and an ellipsis, so a raised font can never push the name onto
  /// a second line under an avatar that grew with it. The crop is anchored at the
  /// top rather than the centre, because a portrait's subject is a face in the
  /// upper half and a centre crop of a phone photo cuts the forehead off.
  Widget _portraitAvatar(String? url, String name) {
    const double size = AppControl.avatar * 2;
    final Widget fallback = Container(
      color: AppColors.surface,
      alignment: Alignment.center,
      child: name.isEmpty
          ? Icon(Icons.person_outline, size: AppControl.avatar, color: AppColors.primaryDark)
          : Text(name.characters.first, style: AppTextStyles.h3(AppColors.primaryDark)),
    );
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url == null || url.isEmpty
            ? fallback
            : Image(
                image: ref.watch(portraitImageProvider)(url),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                // A URL that will not load is not a reason to show a broken box:
                // she gets her initial, the same as a cook with no photo.
                errorBuilder: (BuildContext _, Object __, StackTrace? ___) => fallback,
              ),
      ),
    );
  }

  /// Her name, her kitchen's own name, and one action that says where it goes.
  /// A letter in a circle over a chevron was a placeholder; this is identity.
  Widget _header(BuildContext context, AppLocalizations l10n, CookKitchen? kitchen) {
    final AppUser? user = widget.user;
    final String name = Numbers.western(user?.name ?? '');
    final double? rating = (user?.ratingsCount ?? 0) > 0 ? user?.rating : null;
    final String phone = PhoneUtils.local(user?.phone ?? '');
    final String? kitchenLine = kitchen == null
        ? null
        : <String>[kitchen.name, kitchen.area].where((String s) => s.trim().isNotEmpty).join(' · ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(AppSpacing.s20, AppSpacing.s20, AppSpacing.s20, AppSpacing.s16),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _portraitAvatar(kitchen?.cookPortraitUrl, name),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name.isEmpty ? l10n.t('drawer_user_fallback') : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h3(AppColors.primaryDark),
                    ),
                    if (kitchenLine != null)
                      Text(
                        kitchenLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption11(AppColors.primary),
                      ),
                    Row(
                      children: <Widget>[
                        if (rating != null) ...<Widget>[
                          Icon(Icons.star, size: 14, color: AppColors.primaryDark),
                          AppSpacing.w4,
                          Text(rating.fmt(1), style: AppTextStyles.caption11(AppColors.primaryDark)),
                          AppSpacing.w8,
                        ],
                        if (phone.isNotEmpty)
                          Flexible(
                            child: Text(
                              phone,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.ltr,
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          AppSpacing.h16,
          InkWell(
            key: const ValueKey<String>('kitchen-drawer-account'),
            onTap: () => openFromDrawer(context, AppRoutes.account, widget.currentService),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.person_outline, size: 20, color: AppColors.primaryDark),
                  AppSpacing.w12,
                  Expanded(
                    child: Text(l10n.t('drawerAccountAndSettings'),
                        style: AppTextStyles.label14Strong(AppColors.primaryDark)),
                  ),
                  Icon(Icons.chevron_left, size: 20, color: AppColors.primaryDark),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _footerRow({
    required String id,
    required IconData icon,
    required String label,
    required String? subtitle,
    required VoidCallback onTap,
  }) =>
      InkWell(
        key: ValueKey<String>('drawer-item-$id'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16, vertical: 8),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 24,
                  child: Icon(icon, size: 20, color: AppColors.textSecondary),
                ),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.label14(AppColors.textPrimary)),
                      if (subtitle != null)
                        Text(subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption11(AppColors.textSecondary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// One group: a band that names it, and its rows when it is open.
///
/// The open rows are not enclosed. A card around a group is the first thing that
/// breaks at a raised font size — it clips, or it grows past the screen — so the
/// rhythm here is the band, the spacing and the one lifted row she is on.
class _FoldSection extends StatefulWidget {
  const _FoldSection({
    required this.id,
    required this.title,
    required this.entries,
    required this.open,
    required this.onToggle,
    required this.controller,
    required this.currentService,
    required this.unread,
    required this.onOpen,
  });

  final String id;
  final String title;
  final List<_KEntry> entries;
  final bool open;
  final ValueChanged<String> onToggle;
  final ScrollController controller;
  final String currentService;
  final int unread;
  final ValueChanged<String> onOpen;

  @override
  State<_FoldSection> createState() => _FoldSectionState();
}

class _FoldSectionState extends State<_FoldSection> {
  final GlobalKey _band = GlobalKey();

  /// Opens or shuts the group and puts the band back where the finger left it.
  /// Without this the list jumps by the height of the group that changed and the
  /// control reads as broken.
  void _toggle() {
    final RenderObject? before = _band.currentContext?.findRenderObject();
    final double y0 = before is RenderBox ? before.localToGlobal(Offset.zero).dy : 0;
    widget.onToggle(widget.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final RenderObject? after = _band.currentContext?.findRenderObject();
      if (after is! RenderBox || !widget.controller.hasClients) return;
      final double delta = after.localToGlobal(Offset.zero).dy - y0;
      if (delta.abs() < 0.5) return;
      final double target = (widget.controller.offset + delta)
          .clamp(0.0, widget.controller.position.maxScrollExtent);
      widget.controller.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        KeyedSubtree(
          key: ValueKey<String>('drawer-group-${widget.id}'),
          child: GestureDetector(
            key: _band,
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            child: Container(
              color: AppColors.primarySoft.withValues(alpha: 0.45),
              padding: const EdgeInsets.fromLTRB(AppSpacing.s20, AppSpacing.s8, AppSpacing.s16, AppSpacing.s8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(widget.title, style: AppTextStyles.caption11(AppColors.primaryDark)),
                  ),
                  // A folded group says how much it holds: a group with no count
                  // is a guess, and she should not have to open it to find out.
                  if (!widget.open)
                    Text('${widget.entries.length}', style: AppTextStyles.caption11(AppColors.textSecondary)),
                  AppSpacing.w4,
                  AnimatedRotation(
                    turns: widget.open ? 0 : -0.25,
                    duration: _foldDuration,
                    curve: Curves.easeOutCubic,
                    child: Icon(Icons.expand_more, size: 20, color: AppColors.primaryDark),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: _foldDuration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: widget.open
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    AppSpacing.h4,
                    for (final _KEntry entry in widget.entries)
                      _row(context, entry),
                    AppSpacing.h8,
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, _KEntry entry) {
    final bool active = widget.currentService == entry.id;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: 2),
      child: InkWell(
        key: ValueKey<String>('drawer-item-${entry.id}'),
        onTap: () => widget.onOpen(entry.location),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: 10),
          decoration: active
              ? BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border(right: BorderSide(color: AppColors.primary, width: 3)),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                )
              : null,
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 24,
                child: Icon(
                  entry.icon,
                  size: 20,
                  color: active ? AppColors.primaryDark : AppColors.textSecondary,
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: Text(
                  context.l10n.t(entry.labelKey),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: active
                      ? AppTextStyles.label14Strong(AppColors.primaryDark)
                      : AppTextStyles.label14(AppColors.textPrimary),
                ),
              ),
              if (entry.id == 'notifications' && widget.unread > 0)
                Badge(
                  backgroundColor: AppColors.danger,
                  label: Text(widget.unread > 99 ? '+99' : '${widget.unread}',
                      style: AppTextStyles.caption11(AppColors.surface)),
                )
              else if (entry.trailing != null)
                Text(entry.trailing!, style: AppTextStyles.caption11(AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The app's tempo. It owns no motion token; its one animated surface runs at
/// 250 ms, so the fold uses the same number rather than inventing a second one.
const Duration _foldDuration = Duration(milliseconds: 250);

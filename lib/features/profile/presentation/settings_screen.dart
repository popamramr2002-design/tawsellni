import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/theme_providers.dart';
import '../../../core/theme/theme_settings.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../captain/domain/entities/captain_models.dart';
import '../../captain/presentation/providers/captain_providers.dart';
import '../../shipping/data/delivery_agent_repository.dart';
import 'package:go_router/go_router.dart';
import '../../../core/config/app_config.dart';
import '../../../core/di/app_providers.dart';

/// `/settings` — language, numerals, appearance (mode + colours), safety,
/// notifications, support and logout.
///
/// Kept to switches and links the app already honours: nothing here promises a
/// preference that no screen reads. The appearance choices are device-local and
/// persisted, so a dark choice survives a restart.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const String screenKey = 'settings-screen';

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        title: Text(l10n.t('drawer_logout')),
        content: Text(l10n.t('drawer_logout_confirm')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.t('cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('settings-logout-confirm'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.t('drawer_logout')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    // Signing out has to take the screen with it. This used to await the call
    // and return: a failure threw into nothing and the screen stayed as if the
    // button had not been pressed, which is what the walk reported.
    try {
      await ref.read(authControllerProvider.notifier).signOut();
      if (context.mounted) context.go(AppRoutes.login);
    } catch (error) {
      if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final bool arabicNumerals = ref.watch(arabicNumeralsProvider);
    final ThemeMode mode = ref.watch(themeModeProvider);
    final String themeId = ref.watch(themeIdProvider);

    // The kitchen role reaches both of these from one place already: language in
    // the drawer, signing out on the account screen. A second row here is the
    // same fact in two places, which is what this pass is removing.
    final bool kitchenRole = ref.watch(currentUserProvider)?.role == UserRole.cook;

    // The same call the three other appearance controls make, so this screen
    // cannot drift from them: it sets the provider, repaints the palette and
    // saves the choice in one step. `system` follows the device, which is why
    // the resolved brightness is passed in rather than derived from `next`.
    void setMode(ThemeMode next) => applyAppearanceMode(
          ref,
          next,
          platformBrightness: MediaQuery.platformBrightnessOf(context),
        );

    Future<void> setTheme(String id) async {
      // Paint first: the tap must land instantly whatever the network does.
      ref.read(themeIdProvider.notifier).state = id;
      ThemeRegistry.select(id);
      AppColors.applyTheme(ThemeRegistry.tokensFor(Theme.of(context).brightness));
      // Then write it to this person's own row, so the choice comes back on any
      // phone he signs in on. This used to write into the admin's published row
      // (`app_settings`), which row level security refuses for everyone but an
      // admin — the save failed on every tap, and the toast below was true.
      final AppearanceSave outcome =
          await ThemeSettings.saveToAccount(id, ref.read(themeModeProvider));
      await AppearancePreference.saveThemeId(id);
      // A choice that could not be published stays this device's choice, so a
      // published theme does not quietly revert it on the next launch.
      await AppearancePreference.markLocalOnly(outcome != AppearanceSave.saved);
      if (!context.mounted || outcome == AppearanceSave.saved) return;
      // One sentence per cause, because the cause is what he has to act on:
      // sign in, try again, or check the signal. The single sentence this used
      // to show said «تحقق من الاتصال» for all of them, which sent him looking
      // at his network while the database was refusing the row.
      final String message = switch (outcome) {
        AppearanceSave.notSignedIn => l10n.t('settingsThemeNotSignedIn'),
        AppearanceSave.refused => l10n.t('settingsThemeRefused'),
        AppearanceSave.saved => '',
        AppearanceSave.unreachable => l10n.t(
            AppConfig.hasSupabase
                ? 'settingsThemeSavedLocally'
                : 'settingsThemeNoBackend',
          ),
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }

    return ServiceScaffold(
      serviceId: 'settings',
      title: l10n.t('drawer_settings'),
      screenKey: const ValueKey<String>(SettingsScreen.screenKey),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: <Widget>[
          SectionHeader(title: l10n.t('settingsLanguageSection')),
          if (!kitchenRole)
          ListTile(
            key: const ValueKey<String>('settings-language'),
            leading: const Icon(Icons.translate_rounded),
            title: Text(l10n.t('language')),
            subtitle: Text(l10n.isArabic ? l10n.t('languageArabic') : l10n.t('languageEnglish')),
            trailing: Text(l10n.t('drawer_switch_language')),
            onTap: () {
              final Locale next = l10n.isArabic ? AppLocalizations.english : AppLocalizations.arabic;
              ref.read(localeProvider.notifier).state = next;
              LocalePreference.save(next);
            },
          ),
          SwitchListTile(
            key: const ValueKey<String>('settings-arabic-numerals'),
            secondary: const Icon(Icons.numbers_rounded),
            title: Text(l10n.t('settingsArabicNumerals')),
            value: arabicNumerals,
            onChanged: (bool value) {
              ref.read(arabicNumeralsProvider.notifier).state = value;
              LocalePreference.saveArabicNumerals(value);
            },
          ),
          // «الخدمات»: what the user works in. One switch per service, and the
          // user turns on what he wants — his words: «الافضل فى الاعدادات نضع
          // الخدمات وتفعيلها يكون من المستخدم». A switch is only shown to
          // somebody who holds the role it belongs to: a working switch that
          // promises work the account cannot get is worse than no switch.
          if ((ref.watch(currentUserProvider)?.hasRole(UserRole.deliveryAgent) ?? false) ||
              (ref.watch(currentUserProvider)?.hasRole(UserRole.captain) ?? false)) ...<Widget>[
            const Divider(),
            SectionHeader(title: l10n.t('servicesSection')),
            SwitchListTile(
              key: const ValueKey<String>('settings-delivery-service'),
              secondary: const Icon(Icons.delivery_dining_rounded),
              title: Text(l10n.t('deliveryAgentServiceSwitchTitle')),
              subtitle: Text(l10n.t('deliveryAgentServiceSwitchSubtitle')),
              value: ref.watch(deliveryServiceOnProvider).valueOrNull ?? true,
              onChanged: (bool value) async {
                try {
                  await ref.read(deliveryAgentRepositoryProvider).setServiceOn(value);
                  ref.invalidate(deliveryServiceOnProvider);
                  if (context.mounted) {
                    showAppSnack(context, value
                        ? l10n.t('deliveryAgentSwitchOn')
                        : l10n.t('deliveryAgentSwitchOff'));
                  }
                } catch (error) {
                  if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
                }
              },
            ),
            // The captain's own services, in the panel's order, one switch
            // each. The list used to be two switches typed here — delivery and
            // school — so a captain could not turn off freight, kitchen
            // delivery or the market, and a service added next month would have
            // had no switch at all. `my_captain_services` returns the panel's
            // rows (`captain_switchable_services`, 20270390) with his state on
            // each, and the screen draws what it is given.
            if (ref.watch(currentUserProvider)?.hasRole(UserRole.captain) ?? false)
              ..._captainServiceSwitches(context, ref, l10n),
            ListTile(
              key: const ValueKey<String>('settings-vehicles'),
              leading: const Icon(Icons.two_wheeler_rounded),
              title: Text(l10n.t('settingsVehiclesTitle')),
              subtitle: Text(l10n.t('settingsVehiclesSubtitle')),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () => context.push(AppRoutes.captainVehicle),
            ),
          ],
          const Divider(),
          SectionHeader(title: l10n.t('settingsAppearanceSection')),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text('الشكل', style: Theme.of(context).textTheme.titleSmall),
          ),
          _ThemeRow(selected: themeId, onPick: setTheme),
          if (ThemeSettings.lastOutcome == ThemeReadOutcome.error ||
              ThemeSettings.lastOutcome == ThemeReadOutcome.unknownId)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                ThemeSettings.lastOutcome == ThemeReadOutcome.unknownId
                    ? l10n.t('settingsThemeUnknown')
                    : l10n.t('settingsThemeReadFailed'),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppColors.warning),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(l10n.t('settingsDarkMode'), style: Theme.of(context).textTheme.titleSmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final (mode: ThemeMode value, :String label, :IconData icon)
                    in AppearanceChoices.modes)
                  ChoiceChip(
                    key: ValueKey<String>('settings-theme-mode-${value.name}'),
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    selected: mode == value,
                    onSelected: (_) => setMode(value),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              context.l10n.t('settingsThemeSystemHint'),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppColors.textSecondary),
            ),
          ),
          const Divider(),
          const SectionHeader(title: 'الأمان والخصوصية'),
          ListTile(
            key: const ValueKey<String>('settings-safety'),
            leading: const Icon(Icons.shield_rounded),
            title: const Text('إعدادات الأمان'),
            subtitle: const Text('للكابتن والراكب: مشاركة الرحلة، التسجيل، رمز PIN…'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => context.push(AppRoutes.safetySettings),
          ),
          ListTile(
            key: const ValueKey<String>('settings-emergency-contacts'),
            leading: const Icon(Icons.emergency_share_rounded),
            title: const Text('جهات الطوارئ'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => context.push(AppRoutes.emergencySettings),
          ),
          const Divider(),
          ListTile(
            key: const ValueKey<String>('settings-notifications'),
            leading: const Icon(Icons.notifications_none_rounded),
            title: Text(l10n.t('drawer_notifications')),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => context.push(AppRoutes.notifications),
          ),
          ListTile(
            key: const ValueKey<String>('settings-support'),
            leading: const Icon(Icons.support_agent_rounded),
            title: Text(l10n.t('drawer_help')),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => context.push(AppRoutes.support),
          ),
          const Divider(),
          if (!kitchenRole)
  /// The captain's services, drawn from the panel's list.
  ///
  /// Nothing here knows a service code. What exists, what it is called and
  /// whether a captain may turn it off come from `captain_switchable_services`
  /// through `my_captain_services`; the screen draws the rows it is given, so a
  /// service the panel adds appears without a release.
  List<Widget> _captainServiceSwitches(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    final AsyncValue<List<CaptainServiceToggle>> async =
        ref.watch(captainServiceTogglesProvider);
    return async.when(
      loading: () => <Widget>[
        ListTile(
          key: const ValueKey<String>('settings-services-loading'),
          leading: const Icon(Icons.hourglass_empty_rounded),
          title: Text(l10n.t('servicesSection')),
        ),
      ],
      // A list that cannot be read is said out loud, with the way to try again:
      // an empty section would read as "you have no services".
      error: (Object error, _) => <Widget>[
        ListTile(
          key: const ValueKey<String>('settings-services-error'),
          leading: const Icon(Icons.cloud_off_rounded),
          title: Text(AppErrors.message(error)),
          subtitle: Text(l10n.t('settingsServicesRetry')),
          onTap: () => ref.invalidate(captainServiceTogglesProvider),
        ),
      ],
      data: (List<CaptainServiceToggle> toggles) {
        if (toggles.isEmpty) {
          return <Widget>[
            ListTile(
              key: const ValueKey<String>('settings-services-none'),
              leading: const Icon(Icons.work_outline_rounded),
              title: Text(l10n.t('settingsServicesNone')),
            ),
          ];
        }
        return <Widget>[
          for (final CaptainServiceToggle toggle in toggles)
            SwitchListTile(
              key: ValueKey<String>('settings-service-${toggle.code}'),
              title: Text(toggle.label),
              subtitle: Text(
                toggle.enabled
                    ? l10n.t('settingsServiceOnSubtitle')
                    : l10n.t('settingsServiceOffSubtitle'),
              ),
              value: toggle.enabled,
              onChanged: (bool value) async {
                try {
                  await ref
                      .read(captainRepositoryProvider)
                      .setServiceEnabled(toggle.code, value);
                  ref.invalidate(captainServiceTogglesProvider);
                  if (context.mounted) {
                    showAppSnack(
                      context,
                      value
                          ? l10n.t('settingsServiceOn',
                              <String, Object?>{'service': toggle.label})
                          : l10n.t('settingsServiceOff',
                              <String, Object?>{'service': toggle.label}),
                    );
                  }
                } catch (error) {
                  if (context.mounted) {
                    showAppSnack(context, AppErrors.message(error), error: true);
                  }
                }
              },
            ),
        ];
      },
    );
  }

          ListTile(
            key: const ValueKey<String>('settings-logout'),
            leading: Icon(Icons.logout_rounded, color: AppColors.danger),
            title: Text(l10n.t('drawer_logout'), style: TextStyle(color: AppColors.danger)),
            onTap: () => _confirmLogout(context, ref),
          ),
        ],
      ),
    );
  }
}

/// The four themes, as tappable cards: two dots (the theme's light and dark
/// brand colour) and its Arabic name. The check ring is the app's own primary,
/// so the selected card is obvious in every theme.
class _ThemeRow extends StatelessWidget {
  const _ThemeRow({required this.selected, required this.onPick});

  final String selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: <Widget>[
          for (final ThemeSpec spec in ThemeRegistry.all)
            Semantics(
              button: true,
              selected: selected == spec.id,
              label: spec.nameAr,
              child: InkWell(
                key: ValueKey<String>('settings-theme-${spec.id}'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => onPick(spec.id),
                child: Container(
                  width: 84,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: selected == spec.id ? AppColors.primary : AppColors.border,
                      width: selected == spec.id ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          _dot(spec.light.primary),
                          const SizedBox(width: 4),
                          _dot(spec.dark.primary),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        spec.nameAr,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dot(Color color) => Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.border),
        ),
      );
}

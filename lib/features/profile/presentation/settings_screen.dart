import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/theme_providers.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import 'package:go_router/go_router.dart';

/// `/settings` — language, numerals, theme, notifications, support and logout.
///
/// Kept to switches and links the app already honours: nothing here promises a
/// preference that no screen reads.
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
    await ref.read(authControllerProvider.notifier).signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final bool arabicNumerals = ref.watch(arabicNumeralsProvider);
    final ThemeMode mode = ref.watch(themeModeProvider);
    final bool dark = mode == ThemeMode.dark;

    return ServiceScaffold(
      serviceId: 'settings',
      title: l10n.t('drawer_settings'),
      screenKey: const ValueKey<String>(SettingsScreen.screenKey),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: <Widget>[
          SectionHeader(title: l10n.t('settingsLanguageSection')),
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
          const Divider(),
          SectionHeader(title: l10n.t('settingsAppearanceSection')),
          SwitchListTile(
            key: const ValueKey<String>('settings-dark-mode'),
            secondary: const Icon(Icons.dark_mode_outlined),
            title: Text(l10n.t('settingsDarkMode')),
            value: dark,
            onChanged: (bool value) {
              AppColors.setDark(value);
              ref.read(themeModeProvider.notifier).state = value ? ThemeMode.dark : ThemeMode.light;
            },
          ),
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

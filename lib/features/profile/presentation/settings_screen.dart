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
    await ref.read(authControllerProvider.notifier).signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final bool arabicNumerals = ref.watch(arabicNumeralsProvider);
    final ThemeMode mode = ref.watch(themeModeProvider);
    final Color? accent = ref.watch(accentColorProvider);
    final Color? background = ref.watch(backgroundColorProvider);

    void setMode(ThemeMode next) {
      ref.read(themeModeProvider.notifier).state = next;
      AppColors.setDark(next == ThemeMode.dark);
      AppearancePreference.saveMode(next);
    }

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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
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
                    key: ValueKey<String>('settings-theme-${value.name}'),
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    selected: mode == value,
                    onSelected: (_) => setMode(value),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('لون الواجهة', style: Theme.of(context).textTheme.titleSmall),
          ),
          _SwatchRow(
            keyPrefix: 'settings-accent',
            swatches: AppearanceChoices.accents,
            selected: accent,
            resolved: AppColors.palette.primary,
            onPick: (Color? color) {
              ref.read(accentColorProvider.notifier).state = color;
              AppearancePreference.saveAccent(color);
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text('لون الخلفية', style: Theme.of(context).textTheme.titleSmall),
          ),
          _SwatchRow(
            keyPrefix: 'settings-background',
            swatches: AppearanceChoices.backgrounds,
            selected: background,
            resolved: AppColors.palette.background,
            onPick: (Color? color) {
              ref.read(backgroundColorProvider.notifier).state = color;
              AppearancePreference.saveBackground(color);
            },
            withBorder: true,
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

/// One row of colour swatches; the first (default) entry means "the brand".
class _SwatchRow extends StatelessWidget {
  const _SwatchRow({
    required this.keyPrefix,
    required this.swatches,
    required this.selected,
    required this.resolved,
    required this.onPick,
    this.withBorder = false,
  });

  final String keyPrefix;
  final List<AppearanceSwatch> swatches;
  final Color? selected;
  final Color resolved;
  final ValueChanged<Color?> onPick;
  final bool withBorder;

  @override
  Widget build(BuildContext context) {
    final Color active = selected ?? resolved;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        children: <Widget>[
          for (int i = 0; i < swatches.length; i++)
            Semantics(
              button: true,
              selected: active.toARGB32() == swatches[i].color.toARGB32(),
              label: swatches[i].name,
              child: InkWell(
                key: ValueKey<String>('$keyPrefix-$i'),
                borderRadius: BorderRadius.circular(18),
                onTap: () => onPick(i == 0 ? null : swatches[i].color),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: swatches[i].color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: active.toARGB32() == swatches[i].color.toARGB32()
                          ? AppColors.primary
                          : (withBorder ? AppColors.border : Colors.transparent),
                      width: 2.5,
                    ),
                  ),
                  child: active.toARGB32() == swatches[i].color.toARGB32()
                      ? Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: swatches[i].color.computeLuminance() > 0.6
                              ? AppColors.textPrimary
                              : Colors.white,
                        )
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/theme_providers.dart';
import '../../../core/theme/theme_settings.dart';
import '../../../core/theme/theme_tokens.dart';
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
    final String themeId = ref.watch(themeIdProvider);

    void setMode(ThemeMode next) {
      ref.read(themeModeProvider.notifier).state = next;
      AppearancePreference.saveMode(next);
      // `system` follows the device; the palette has to follow the *resolved*
      // brightness, which is why it is re-applied here instead of from `next`.
      final Brightness resolved = switch (next) {
        ThemeMode.dark => Brightness.dark,
        ThemeMode.light => Brightness.light,
        ThemeMode.system => MediaQuery.platformBrightnessOf(context),
      };
      AppColors.applyTheme(ThemeRegistry.tokensFor(resolved));
    }

    Future<void> setTheme(String id) async {
      // Paint first: the tap must land instantly whatever the network does.
      ref.read(themeIdProvider.notifier).state = id;
      ThemeRegistry.select(id);
      AppColors.applyTheme(ThemeRegistry.tokensFor(Theme.of(context).brightness));
      // Then publish to the same row the admin panel writes, so the panel and
      // the app keep one source of truth instead of two preferences.
      final bool saved = await ThemeSettings.publish(id);
      await AppearancePreference.saveThemeId(id);
      // A choice that could not be published stays this device's choice, so a
      // published theme does not quietly revert it on the next launch.
      await AppearancePreference.markLocalOnly(!saved);
      if (!context.mounted || saved) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم تغيير السمة على هذا الجهاز، لكن لم نحفظها للحساب. تحقق من الاتصال.'),
        ),
      );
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
                    ? 'السمة المنشورة من الإدارة غير معروفة لهذا الإصدار — نعرض السمة المحفوظة على الجهاز.'
                    : 'تعذّر قراءة السمة المنشورة من الخادم — نعرض السمة المحفوظة على هذا الجهاز.',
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
              '«حسب النظام» بيتبع وضع الجهاز تلقائيًا. اختيارك هنا محفوظ على الجهاز ده لوحده.',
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

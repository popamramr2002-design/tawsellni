import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_providers.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../captain/presentation/providers/captain_providers.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_ar_strings.dart';

String _copy(String key) => kArabicStrings[key] ?? key;

/// "المزيد" tab: everything that does not fit in the four primary tabs.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key, this.captain = false});

  final bool captain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AppUser? user = ref.watch(currentUserProvider);
    final ThemeMode mode = ref.watch(themeModeProvider);
    final String displayName = (user?.name ?? '').trim();
    final DocumentSummary? docs =
        captain ? ref.watch(documentsSummaryProvider).valueOrNull : null;
    final bool hasCaptainRole = user?.roles.contains(UserRole.captain) ?? false;

    return Scaffold(
      appBar: const AppPageBar(title: 'المزيد'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 32),
        children: <Widget>[
          AppCard(
            onTap: () => context.push(AppRoutes.editProfile),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 27,
                  backgroundColor: AppColors.primarySoft,
                  child: Text(
                    displayName.isEmpty ? 'ض' : displayName.characters.first,
                    style: theme.textTheme.titleLarge?.copyWith(color: AppColors.primaryDark),
                  ),
                ),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(Numbers.western(user?.name ?? 'مستخدم عمهم'),
                          style: theme.textTheme.titleMedium),
                      Text(
                        PhoneUtils.pretty(user?.phone ?? ''),
                        style: theme.textTheme.bodySmall,
                        textDirection: TextDirection.ltr,
                      ),
                      if ((user?.ratingsCount ?? 0) > 0)
                        Row(
                          children: <Widget>[
                            Icon(Icons.star_rounded, size: 14, color: AppColors.warning),
                            const SizedBox(width: 3),
                            Text(
                              '${(user?.rating ?? 0).fmt(1)} • ${user?.ratingsCount ?? 0} تقييم',
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        )
                      else
                        Text(
                          context.l10n.t('noRatingsYet'),
                          style: theme.textTheme.labelSmall,
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left_rounded),
              ],
            ),
          ),
          if (AppConfig.demoMode) ...<Widget>[
            AppSpacing.h12,
            AppCard(
              color: AppColors.warning.withValues(alpha: 0.08),
              borderColor: AppColors.warning.withValues(alpha: 0.3),
              child: Row(
                children: <Widget>[
                  Icon(Icons.science_outlined, color: AppColors.warning),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      'وضع تجريبي: بيانات محلية بدون Supabase. كود الدخول 1234.',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          AppSpacing.h16,
          const SectionHeader(title: 'الحساب'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                _tile(
                  theme,
                  Icons.account_balance_wallet_rounded,
                  'المحفظة',
                  'الرصيد والحركات المالية',
                  () => context.push(captain ? AppRoutes.captainWallet : AppRoutes.wallet),
                ),
                const Divider(height: 1),
                _tile(
                  theme,
                  Icons.location_on_rounded,
                  'العناوين المحفوظة',
                  'بيت، عمل، وأماكن متكررة',
                  () => context.push(AppRoutes.addresses),
                ),
                const Divider(height: 1),
                _tile(
                  theme,
                  Icons.phone_rounded,
                  _copy('myNumbersTitle'),
                  _copy('myNumbersSubtitle'),
                  () => context.push(AppRoutes.myNumbers),
                ),
                const Divider(height: 1),
                _tile(
                  theme,
                  Icons.credit_card_rounded,
                  'طرق الدفع',
                  'كاش، محفظة، أو بطاقة',
                  () => context.push(AppRoutes.paymentMethods),
                ),
                const Divider(height: 1),
                _tile(
                  theme,
                  Icons.school_rounded,
                  'توصيل المدارس',
                  captain ? 'خطوط المدارس والدخل الشهري' : 'اشتراك شهري لطلاب المدارس',
                  () => context.push(captain ? AppRoutes.captainSchool : AppRoutes.school),
                ),
                const Divider(height: 1),
                _tile(
                  theme,
                  Icons.support_agent_rounded,
                  'الشكاوي والدعم',
                  'نحن هنا للمساعدة',
                  () => context.push(AppRoutes.support),
                ),
              ],
            ),
          ),
          AppSpacing.h16,
          SectionHeader(title: captain ? 'ملف الكابتن' : 'كابتن عمهم'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                if (!captain && (user?.hasRole(UserRole.deliveryAgent) ?? false))
                  _tile(
                    theme,
                    Icons.directions_bike_rounded,
                    'مركبات التوصيل',
                    'أضف مركبة واختر المركبة النشطة للعمل',
                    () => context.push(AppRoutes.captainVehicle),
                  ),
                if (captain) ...<Widget>[
                  _tile(
                    theme,
                    Icons.description_rounded,
                    'الوثائق',
                    docs == null ? 'حالة كل وثيقة' : '${docs.completionPercent}% مكتملة',
                    () => context.push(AppRoutes.onboarding),
                    badge: docs == null ? 0 : docs.pendingOrMissing,
                  ),
                  const Divider(height: 1),
                  _tile(
                    theme,
                    Icons.workspace_premium_rounded,
                    'المستويات والعمولة',
                    'خصومات المستوى الشهرية',
                    () => context.push(AppRoutes.captainLevels),
                  ),
                  const Divider(height: 1),
                  _tile(
                    theme,
                    Icons.directions_car_rounded,
                    'المركبات المسجلة',
                    'بيانات المركبة والوثائق',
                    () => context.push(AppRoutes.captainProfile),
                  ),
                  const Divider(height: 1),
                ] else if (!captain && hasCaptainRole)
                  _tile(
                    theme,
                    Icons.swap_horiz_rounded,
                    'التبديل إلى كابتن',
                    'اضغط للتبديل أو متابعة حالة مراجعة المستندات',
                    () => context.push(AppRoutes.onboarding),
                  )
                else if (!captain)
                  _tile(
                    theme,
                    Icons.local_taxi_rounded,
                    'انضم ككابتن',
                    'سجّل وثائقك وابدأ استقبال الطلبات',
                    () => context.go(AppRoutes.captainMode),
                  ),
                if (!captain) const Divider(height: 1),
                _tile(
                  theme,
                  Icons.explore_rounded,
                  'دليل الخدمات والأسعار',
                  'كل الخدمات والقواعد',
                  () => context.push(captain ? AppRoutes.captainGuide : AppRoutes.guide),
                ),
              ],
            ),
          ),
          if (user?.isAdmin == true) ...<Widget>[
            AppSpacing.h16,
            const SectionHeader(title: 'الإدارة'),
            AppCard(
              padding: EdgeInsets.zero,
              child: _tile(
                theme,
                Icons.admin_panel_settings_rounded,
                'لوحة التحكم',
                'إدارة الخدمات والمركبات والإعدادات',
                () => context.push(AppRoutes.adminOverview),
              ),
            ),
          ],
          AppSpacing.h16,
          const SectionHeader(title: 'التفضيلات'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  value: mode == ThemeMode.dark,
                  onChanged: (bool value) {
                    AppColors.setDark(value);
                    ref.read(themeModeProvider.notifier).state =
                        value ? ThemeMode.dark : ThemeMode.light;
                  },
                  secondary: const Icon(Icons.dark_mode_outlined),
                  title: Text(context.l10n.t('darkMode')),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.text_fields_rounded),
                  title: Text(context.l10n.t('fontSize')),
                  subtitle: Text('${(ref.watch(textScaleProvider) * 100).round()}%'),
                  trailing: SizedBox(
                    width: 130,
                    child: Slider(
                      value: ref.watch(textScaleProvider),
                      min: 1,
                      max: 1.4,
                      divisions: 4,
                      onChanged: (double value) =>
                          ref.read(textScaleProvider.notifier).state = value,
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  key: const ValueKey<String>('language-switcher'),
                  leading: const Icon(Icons.language_rounded),
                  title: Text(context.l10n.t('language')),
                  trailing: SegmentedButton<String>(
                    segments: const <ButtonSegment<String>>[
                      ButtonSegment<String>(value: 'ar', label: Text('ع')),
                      ButtonSegment<String>(value: 'en', label: Text('EN')),
                    ],
                    selected: <String>{ref.watch(localeProvider).languageCode},
                    onSelectionChanged: (Set<String> selection) async {
                      final Locale locale = selection.first == 'en'
                          ? AppLocalizations.english
                          : AppLocalizations.arabic;
                      ref.read(localeProvider.notifier).state = locale;
                      await LocalePreference.save(locale);
                    },
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey<String>('numerals-switcher'),
                  value: ref.watch(arabicNumeralsProvider),
                  onChanged: (bool value) async {
                    ref.read(arabicNumeralsProvider.notifier).state = value;
                    await LocalePreference.saveArabicNumerals(value);
                  },
                  secondary: const Icon(Icons.numbers_rounded),
                  title: Text(context.l10n.t('arabicNumerals')),
                  subtitle: Text(context.l10n.t('arabicNumeralsHint')),
                ),
              ],
            ),
          ),
          if (captain) ...<Widget>[
            AppSpacing.h12,
            OutlinedButton.icon(
              onPressed: () async {
                await ref.read(authControllerProvider.notifier).switchActiveRole(UserRole.rider);
                if (context.mounted) context.go(AppRoutes.home);
              },
              icon: const Icon(Icons.swap_horiz_rounded),
              label: Text(context.l10n.t('switchToRider')),
            ),
          ],
          AppSpacing.h16,
          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(authControllerProvider.notifier).signOut();
              if (context.mounted) context.go(AppRoutes.login);
            },
            icon: Icon(Icons.logout_rounded, color: AppColors.danger),
            label: Text(context.l10n.t('signOut'), style: TextStyle(color: AppColors.danger)),
          ),
          AppSpacing.h24,
          Center(child: Text('عمهم • 1.0.0', style: theme.textTheme.labelSmall)),
        ],
      ),
    );
  }

  Widget _tile(
    ThemeData theme,
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap, {
    int badge = 0,
  }) {
    return ListTile(
      leading: Icon(icon, color: AppColors.primary),
      title: Text(title, style: theme.textTheme.bodyMedium),
      subtitle: Text(subtitle, style: theme.textTheme.labelSmall),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (badge > 0)
            Badge(
              backgroundColor: AppColors.danger,
              label: Text('$badge', style: const TextStyle(fontSize: 12)),
            ),
          const Icon(Icons.chevron_left_rounded),
        ],
      ),
      onTap: onTap,
    );
  }
}

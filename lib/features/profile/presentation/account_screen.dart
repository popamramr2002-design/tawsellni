import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_providers.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_ar_strings.dart';

String _copy(String key) => kArabicStrings[key] ?? key;

/// Rider account: profile, addresses, wallet, payment methods, support, preferences.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AppUser? user = ref.watch(currentUserProvider);
    final ThemeMode mode = ref.watch(themeModeProvider);
    final String displayName = (user?.name ?? '').trim();
    final String phone = (user?.phone ?? '').trim();
    final String phoneDisplay = phone.isNotEmpty ? PhoneUtils.pretty(phone) : '';
    final String contact = phoneDisplay.isNotEmpty ? phoneDisplay : (user?.email ?? '').trim();

    return Scaffold(
      appBar: const AppPageBar(title: 'حسابي'),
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
                      if (contact.isNotEmpty)
                        Text(
                          contact,
                          style: theme.textTheme.bodySmall,
                          // A phone number or an email: both read left to right,
                          // and the ambient direction here is Arabic.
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
                      'وضع تجريبي: لم يتم ضبط بيانات Supabase، والبيانات محلية فقط. كود الدخول 1234.',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          AppSpacing.h16,
          // «خدمات الحساب», not «الإعدادات»: the settings screen has one entry,
          // the drawer row, and this group was never it — these are the account
          // shortcuts that also live in the menu.
          SectionHeader(title: context.l10n.t('accountServices')),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                _Tile(
                  icon: Icons.badge_outlined,
                  title: 'توثيق الجنس',
                  subtitle: user?.genderVerified == true
                      ? 'موثّق'
                      : (user?.gender == null
                          ? 'اختر النوع وارفع صورة بطاقة الرقم القومي'
                          : 'قيد المراجعة أو يحتاج إعادة رفع'),
                  onTap: () => context.push(AppRoutes.verifyIdentity),
                ),
                const Divider(height: 1),
                _Tile(
                  icon: Icons.account_balance_wallet_rounded,
                  title: 'المحفظة',
                  subtitle: 'الرصيد والحركات المالية',
                  onTap: () => context.push(AppRoutes.wallet),
                ),
                const Divider(height: 1),
                _Tile(
                  icon: Icons.location_on_rounded,
                  title: 'العناوين المحفوظة',
                  subtitle: 'بيت، عمل، وأماكن متكررة',
                  onTap: () => context.push(AppRoutes.addresses),
                ),
                const Divider(height: 1),
                _Tile(
                  icon: Icons.phone_rounded,
                  title: _copy('myNumbersTitle'),
                  subtitle: _copy('myNumbersSubtitle'),
                  onTap: () => context.push(AppRoutes.myNumbers),
                ),
                const Divider(height: 1),
                _Tile(
                  icon: Icons.credit_card_rounded,
                  title: 'طرق الدفع',
                  subtitle: 'كاش، محفظة، أو بطاقة',
                  onTap: () => context.push(AppRoutes.paymentMethods),
                ),
                const Divider(height: 1),
                _Tile(
                  icon: Icons.support_agent_rounded,
                  title: 'الشكاوي والدعم',
                  subtitle: 'نحن هنا للمساعدة',
                  onTap: () => context.push(AppRoutes.support),
                ),
                const Divider(height: 1),
                _Tile(
                  icon: Icons.notifications_rounded,
                  title: 'الإشعارات',
                  subtitle: 'آخر التحديثات',
                  onTap: () => context.push(AppRoutes.notifications),
                ),
              ],
            ),
          ),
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
                  title: Text(context.l10n.t('settingsDarkMode')),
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
              ],
            ),
          ),
          AppSpacing.h16,
          const SectionHeader(title: 'الخصوصية'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                _Tile(
                  icon: Icons.lock_reset_rounded,
                  title: 'تغيير كلمة المرور',
                  subtitle: 'تحديث كلمة مرور حسابك',
                  onTap: () => _changePassword(context, ref),
                ),
                const Divider(height: 1),
                _Tile(
                  icon: Icons.email_rounded,
                  title: 'تغيير البريد الإلكتروني',
                  subtitle: 'تحديث بريدك الإلكتروني المسجّل',
                  onTap: () => _changeEmail(context, ref),
                ),
                const Divider(height: 1),
                _Tile(
                  icon: Icons.delete_forever_rounded,
                  title: 'حذف الحساب',
                  subtitle: 'تعطيل فوري ثم حذف نهائي بعد 30 يومًا',
                  onTap: () => _confirmDeleteAccount(context, ref),
                ),
              ],
            ),
          ),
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
}

/// Change the signed-in user's password via a simple dialog.
Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
  final TextEditingController controller = TextEditingController();
  final String? newPassword = await showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('تغيير كلمة المرور'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text('أدخل كلمة المرور الجديدة (6 أحرف على الأقل).'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'كلمة المرور الجديدة',
              prefixIcon: Icon(Icons.lock_rounded),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: const Text('تغيير'),
        ),
      ],
    ),
  );
  if (newPassword == null || newPassword.trim().length < 6) return;
  try {
    await ref.read(authControllerProvider.notifier).changePassword(newPassword.trim());
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تغيير كلمة المرور بنجاح.')),
      );
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppErrors.message(error))),
      );
    }
  }
}

/// Change the signed-in user's email via a simple dialog.
Future<void> _changeEmail(BuildContext context, WidgetRef ref) async {
  final TextEditingController controller = TextEditingController();
  final String? newEmail = await showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('تغيير البريد الإلكتروني'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text('أدخل البريد الإلكتروني الجديد.'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني',
              prefixIcon: Icon(Icons.email_rounded),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: const Text('تغيير'),
        ),
      ],
    ),
  );
  if (newEmail == null || !newEmail.contains('@')) return;
  try {
    await ref.read(authControllerProvider.notifier).changeEmail(newEmail.trim());
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إرسال رابط تأكيد إلى البريد الجديد.')),
      );
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppErrors.message(error))),
      );
    }
  }
}

/// Deliberately two-step: the account is disabled at once and erased for good
/// after the 30-day grace window (0048).
Future<void> _confirmDeleteAccount(BuildContext context, WidgetRef ref) async {
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('حذف الحساب نهائيًا؟'),
      content: const Text(
        'سيتم تعطيل الحساب فورًا وإنهاء الجلسات على كل الأجهزة، '
        'ثم حذف البيانات نهائيًا بعد 30 يومًا. لا يمكن التراجع بعدها.',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('إلغاء'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text('حذف الحساب', style: TextStyle(color: AppColors.danger)),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  try {
    await ref.read(authControllerProvider.notifier).deleteAccount(reason: 'طلب المستخدم');
    if (context.mounted) context.go(AppRoutes.login);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(AppErrors.message(error))));
    }
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon, color: AppColors.primary),
      title: Text(title, style: theme.textTheme.bodyMedium),
      subtitle: Text(subtitle, style: theme.textTheme.labelSmall),
      trailing: const Icon(Icons.chevron_left_rounded),
      onTap: onTap,
    );
  }
}

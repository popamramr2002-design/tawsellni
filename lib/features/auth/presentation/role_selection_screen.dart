import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';

/// New users pick how they will use the app. The choice is stored server-side and
/// decides the whole navigation tree.
class RoleSelectionScreen extends ConsumerStatefulWidget {
  const RoleSelectionScreen({super.key});

  @override
  ConsumerState<RoleSelectionScreen> createState() => _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends ConsumerState<RoleSelectionScreen> {
  UserRole? _selected;
  String _serviceType = 'rider';
  bool _saving = false;

  Future<void> _submit() async {
    final UserRole? role = _selected;
    if (role == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(authControllerProvider.notifier).selectRole(role);
      if (!mounted) return;
      if (role == UserRole.captain) {
        context.go(AppRoutes.onboarding);
      } else {
        context.go(AppRoutes.home);
      }
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.t('authRoleStep'))),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSpacing.h8,
              Text(context.l10n.t('authRoleTitle'), style: theme.textTheme.headlineSmall),
              AppSpacing.h8,
              Text(
                context.l10n.t('authRoleSubtitle'),
                style: theme.textTheme.bodyMedium,
              ),
              AppSpacing.h24,
              _RoleCard(
                title: context.l10n.t('authRoleRider'),
                subtitle: context.l10n.t('authRoleRiderDesc'),
                icon: Icons.person_rounded,
                bullets: <String>[
                  context.l10n.t('authRoleRiderBullet1'),
                  context.l10n.t('authRoleRiderBullet2'),
                  context.l10n.t('authRoleRiderBullet3'),
                ],
                selected: _selected == UserRole.rider && _serviceType == 'rider',
                onTap: () => setState(() {
                  _selected = UserRole.rider;
                  _serviceType = 'rider';
                }),
              ),
              AppSpacing.h16,
              _RoleCard(
                title: context.l10n.t('authRoleCaptain'),
                subtitle: context.l10n.t('authRoleCaptainDesc'),
                icon: Icons.local_taxi_rounded,
                bullets: <String>[
                  context.l10n.t('authRoleCaptainBullet1'),
                  context.l10n.t('authRoleCaptainBullet2'),
                  context.l10n.t('authRoleCaptainBullet3'),
                ],
                selected: _selected == UserRole.captain,
                onTap: () => setState(() {
                  _selected = UserRole.captain;
                  _serviceType = 'captain';
                }),
              ),
              AppSpacing.h16,
              _RoleCard(
                title: 'صنايعي',
                subtitle: 'تقديم خدمات صيانة منزلية (تكييف، سباكة، كهرباء)',
                icon: Icons.handyman_rounded,
                bullets: <String>[
                  'عرض خدماتك للمستخدمين',
                  'استقبال طلبات الصيانة',
                  'تقييمات ومراجعات',
                ],
                selected: _selected == UserRole.rider && _serviceType == 'handyman',
                onTap: () => setState(() {
                  _selected = UserRole.rider;
                  _serviceType = 'handyman';
                }),
              ),
              AppSpacing.h16,
              _RoleCard(
                title: 'مدرسة / نقل طلاب',
                subtitle: 'إدارة نقل الطلاب وجدولة الرحلات المدرسية',
                icon: Icons.school_rounded,
                bullets: <String>[
                  'تسجيل الطلاب',
                  'جدولة الرحلات',
                  'متابعة الحضور',
                ],
                selected: _selected == UserRole.rider && _serviceType == 'school',
                onTap: () => setState(() {
                  _selected = UserRole.rider;
                  _serviceType = 'school';
                }),
              ),
              const Spacer(),
              AppButton(
                label: context.l10n.t('continueLabel'),
                loading: _saving,
                onPressed: _selected == null ? null : _submit,
                icon: Icons.arrow_back_rounded,
              ),
              AppSpacing.h16,
              Text(
                context.l10n.t('authRoleTerms'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
              ),
              AppSpacing.h24,
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.bullets,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<String> bullets;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: selected ? AppColors.primarySoft : theme.colorScheme.surface,
        borderRadius: AppRadius.lgAll,
        border: Border.all(
          color: selected ? AppColors.primary : theme.dividerColor,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: AppRadius.lgAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: selected ? AppColors.primary : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: AppRadius.smAll,
                    ),
                    child: Icon(icon, color: selected ? Colors.white : AppColors.primary),
                  ),
                  AppSpacing.w12,
                  Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
                  Icon(
                    selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    color: selected ? AppColors.primary : theme.colorScheme.outline,
                  ),
                ],
              ),
              AppSpacing.h12,
              Text(subtitle, style: theme.textTheme.bodySmall),
              AppSpacing.h12,
              ...bullets.map(
                (String bullet) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.check_rounded, size: 15, color: AppColors.accent),
                      AppSpacing.w8,
                      Expanded(child: Text(bullet, style: theme.textTheme.bodySmall)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

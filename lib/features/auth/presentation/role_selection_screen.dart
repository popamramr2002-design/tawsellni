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
///
/// Phase 1 only offers the two accounts that have a live service: rider (ride
/// booking) and captain (motorbike rides). Other services stay hidden until the
/// admin activates them.
class RoleSelectionScreen extends ConsumerStatefulWidget {
  const RoleSelectionScreen({super.key});

  @override
  ConsumerState<RoleSelectionScreen> createState() => _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends ConsumerState<RoleSelectionScreen> {
  final Set<UserRole> _selected = <UserRole>{};
  bool _saving = false;

  Future<void> _submit() async {
    if (_selected.isEmpty) return;
    setState(() => _saving = true);
    try {
      await ref.read(authControllerProvider.notifier).selectRoles(_selected.toList());
      if (!mounted) return;
      // Navigate to role activation screen for document upload
      context.go(AppRoutes.roleActivation);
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
      appBar: AppBar(
        title: Text(context.l10n.t('authRoleStep')),
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.s8,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(context.l10n.t('authRoleTitle'), style: theme.textTheme.headlineSmall),
                    AppSpacing.h8,
                    Text(
                      'اختر نوع حسابك عشان نجهّز لك التجربة المناسبة. تقدر تغيّره لاحقًا من القائمة الجانبية.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
                    ),
                    AppSpacing.h24,
                    _RoleCard(
                      title: UserRole.rider.label,
                      subtitle: 'اطلب مشوارك داخل المدينة، وتابع الكابتن والسعر لحظة بلحظة.',
                      icon: Icons.person_rounded,
                      bullets: const <String>[
                        'حجز فوري أو مجدول',
                        'تتبع مباشر للرحلة',
                      ],
                      selected: _selected.contains(UserRole.rider),
                      onTap: () => setState(() {
                        if (_selected.contains(UserRole.rider)) {
                          _selected.remove(UserRole.rider);
                        } else {
                          _selected.add(UserRole.rider);
                        }
                      }),
                    ),
                    AppSpacing.h16,
                    _RoleCard(
                      title: UserRole.captain.label,
                      subtitle: 'استقبل طلبات توصيل الركاب واعمل بمركبتك، وأرباحك في مكان واحد.',
                      icon: Icons.two_wheeler_rounded,
                      bullets: const <String>[
                        'طلبات ركاب داخل المدينة',
                        'اعتماد الوثائق والمركبة من الإدارة',
                        'محفظة وأرباح ومستوى',
                      ],
                      selected: _selected.contains(UserRole.captain),
                      onTap: () => setState(() {
                        if (_selected.contains(UserRole.captain)) {
                          _selected.remove(UserRole.captain);
                        } else {
                          _selected.add(UserRole.captain);
                        }
                      }),
                    ),
                    AppSpacing.h16,
                    _RoleCard(
                      title: UserRole.artisan.label,
                      subtitle: 'قدم خدماتك (سباكة، كهرباء، نجارة...) واحصل على طلبات من العملاء.',
                      icon: Icons.handyman_rounded,
                      bullets: const <String>[
                        'خدمات منزلية متخصصة',
                        'اعتماد الوثائق من الإدارة',
                        'محفظة وأرباح',
                      ],
                      selected: _selected.contains(UserRole.artisan),
                      onTap: () => setState(() {
                        if (_selected.contains(UserRole.artisan)) {
                          _selected.remove(UserRole.artisan);
                        } else {
                          _selected.add(UserRole.artisan);
                        }
                      }),
                    ),
                    AppSpacing.h16,
                    _RoleCard(
                      title: UserRole.guardian.label,
                      subtitle: 'تابع أبناءك في نقل المدرسة، واستقبل إشعارات الوصول والانطلاق.',
                      icon: Icons.family_restroom_rounded,
                      bullets: const <String>[
                        'تتبع حافلة المدرسة',
                        'إشعارات الوصول والانطلاق',
                        'تقرير غياب وتأخر',
                      ],
                      selected: _selected.contains(UserRole.guardian),
                      onTap: () => setState(() {
                        if (_selected.contains(UserRole.guardian)) {
                          _selected.remove(UserRole.guardian);
                        } else {
                          _selected.add(UserRole.guardian);
                        }
                      }),
                    ),
                    AppSpacing.h16,
                    _RoleCard(
                      title: UserRole.deliveryAgent.label,
                      subtitle: 'توصيل الطلبات والطرود، وأرباحك في مكان واحد.',
                      icon: Icons.delivery_dining_rounded,
                      bullets: const <String>[
                        'توصيل طلبات السوق',
                        'توصيل طرود',
                        'محفظة وأرباح',
                      ],
                      selected: _selected.contains(UserRole.deliveryAgent),
                      onTap: () => setState(() {
                        if (_selected.contains(UserRole.deliveryAgent)) {
                          _selected.remove(UserRole.deliveryAgent);
                        } else {
                          _selected.add(UserRole.deliveryAgent);
                        }
                      }),
                    ),
                    AppSpacing.h16,
                    _RoleCard(
                      // The door asks what she has, not what she is called.
                      // «بائع» is a role noun and it genders, and «بائعة» on a
                      // signup screen is worse. One entry serves a mother's
                      // kitchen, a shop and a supermarket; the operator sets the
                      // kind when the application is approved, so she never
                      // meets the word «vendor».
                      title: context.l10n.t('roleDoorCook'),
                      subtitle: context.l10n.t('roleDoorCookSub'),
                      icon: Icons.storefront_rounded,
                      bullets: <String>[
                        context.l10n.t('roleDoorCookBullet1'),
                        context.l10n.t('roleDoorCookBullet2'),
                        context.l10n.t('roleDoorCookBullet3'),
                      ],
                      selected: _selected.contains(UserRole.cook),
                      onTap: () => setState(() {
                        if (_selected.contains(UserRole.cook)) {
                          _selected.remove(UserRole.cook);
                        } else {
                          _selected.add(UserRole.cook);
                        }
                      }),
                    ),
                    AppSpacing.h20,
                    Text(
                      context.l10n.t('authRoleTerms'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(top: BorderSide(color: theme.dividerColor)),
              ),
              child: AppButton(
                key: const ValueKey<String>('role-continue'),
                label: context.l10n.t('continueLabel'),
                loading: _saving,
                onPressed: _selected.isEmpty ? null : _submit,
                icon: Icons.arrow_back_rounded,
              ),
            ),
          ],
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
    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : theme.colorScheme.surface,
          borderRadius: AppRadius.lgAll,
          border: Border.all(
            color: selected ? AppColors.primary : theme.dividerColor,
            width: selected ? 1.8 : 1,
          ),
          boxShadow: selected ? AppShadow.sm : const <BoxShadow>[],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: AppRadius.lgAll,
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
                          color: selected
                              ? AppColors.primary
                              : theme.colorScheme.surfaceContainerHighest,
                          borderRadius: AppRadius.smAll,
                        ),
                        child: Icon(
                          icon,
                          color: selected ? Colors.white : AppColors.primary,
                        ),
                      ),
                      AppSpacing.w12,
                      Expanded(
                        child: Text(title, style: theme.textTheme.titleMedium),
                      ),
                      Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: selected ? AppColors.primary : theme.colorScheme.outline,
                      ),
                    ],
                  ),
                  AppSpacing.h12,
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
                  ),
                  AppSpacing.h12,
                  ...bullets.map(
                    (String bullet) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.check_rounded, size: 15, color: AppColors.accent),
                          AppSpacing.w8,
                          Expanded(
                            child: Text(
                              bullet,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

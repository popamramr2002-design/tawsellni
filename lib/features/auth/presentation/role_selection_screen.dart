import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/roles_offered.dart';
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
                    // Which roles are offered comes from the operator, not from
                    // this file: «عايز اى قيمة متغيرة يتحكم بها الادمن». The
                    // tiles below are the descriptions of each role; the list is
                    // `app_settings.roles_offered`, and `RolesOffered.all` is the
                    // fallback a failed read lands on.
                    for (final UserRole role in RolesOffered.enabled) ...<Widget>[
                      _RoleCard(
                        title: role.label,
                        subtitle: _cardFor(context, role).subtitle,
                        icon: _cardFor(context, role).icon,
                        bullets: _cardFor(context, role).bullets,
                        selected: _selected.contains(role),
                        onTap: () => setState(() {
                          if (_selected.contains(role)) {
                            _selected.remove(role);
                          } else {
                            _selected.add(role);
                          }
                        }),
                      ),
                      AppSpacing.h16,
                    ],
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

/// What each role's tile says. The list of tiles is the operator's; these are
/// the words for the roles this build can describe.
class _RoleCardCopy {
  const _RoleCardCopy(this.subtitle, this.icon, this.bullets);
  final String subtitle;
  final IconData icon;
  final List<String> bullets;
}

_RoleCardCopy _cardFor(BuildContext context, UserRole role) => switch (role) {
      UserRole.rider => const _RoleCardCopy(
          'اطلب مشوارك داخل المدينة، وتابع الكابتن والسعر لحظة بلحظة.',
          Icons.person_rounded,
          <String>['حجز فوري أو مجدول', 'تتبع مباشر للرحلة'],
        ),
      UserRole.captain => const _RoleCardCopy(
          'استقبل طلبات توصيل الركاب واعمل بمركبتك، وأرباحك في مكان واحد.',
          Icons.two_wheeler_rounded,
          <String>[
            'طلبات ركاب داخل المدينة',
            'اعتماد الوثائق والمركبة من الإدارة',
            'محفظة وأرباح ومستوى',
          ],
        ),
      UserRole.artisan => const _RoleCardCopy(
          'قدم خدماتك (سباكة، كهرباء، نجارة...) واحصل على طلبات من العملاء.',
          Icons.handyman_rounded,
          <String>['خدمات منزلية متخصصة', 'اعتماد الوثائق من الإدارة', 'محفظة وأرباح'],
        ),
      UserRole.guardian => const _RoleCardCopy(
          'تابع أبناءك في نقل المدرسة، واستقبل إشعارات الوصول والانطلاق.',
          Icons.family_restroom_rounded,
          <String>['تتبع حافلة المدرسة', 'إشعارات الوصول والانطلاق', 'تقرير غياب وتأخر'],
        ),
      UserRole.deliveryAgent => const _RoleCardCopy(
          'توصيل الطلبات والطرود، وأرباحك في مكان واحد.',
          Icons.delivery_dining_rounded,
          <String>['توصيل طلبات السوق', 'توصيل طرود', 'محفظة وأرباح'],
        ),
      UserRole.cook => _RoleCardCopy(
          context.l10n.t('authRoleCookDesc'),
          Icons.soup_kitchen_rounded,
          <String>[
            context.l10n.t('authRoleCookBullet1'),
            context.l10n.t('authRoleCookBullet2'),
            context.l10n.t('authRoleCookBullet3'),
          ],
        ),
      UserRole.merchant => _RoleCardCopy(
          context.l10n.t('authRoleMerchantDesc'),
          Icons.storefront_rounded,
          <String>[
            context.l10n.t('authRoleMerchantBullet1'),
            context.l10n.t('authRoleMerchantBullet2'),
            context.l10n.t('authRoleMerchantBullet3'),
          ],
        ),
      UserRole.admin => const _RoleCardCopy('', Icons.shield_rounded, <String>[]),
    };

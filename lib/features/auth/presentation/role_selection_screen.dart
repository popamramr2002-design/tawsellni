import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/roles_offered.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../navigation/role_navigation.dart';
import '../../docs/data/documents_repository.dart';
import '../../docs/domain/role_document_specs.dart';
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
      // Next step is what he types, not what he uploads: the papers come after.
      context.go(AppRoutes.roleDetails);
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
                    // One card can grant more than one role. «كابتن / مندوب» is
                    // one door because the papers are the same and the person
                    // turns on the services he works from settings — rides,
                    // parcels, food delivery — rather than choosing a job title
                    // at signup.
                    for (final _Choice choice in _choices()) ...<Widget>[
                      _RoleCard(
                        title: choice.label(context),
                        subtitle: choice.subtitle(context),
                        icon: choice.icon,
                        selected: choice.roles.every(_selected.contains),
                        onTap: () => setState(() {
                          final bool all = choice.roles.every(_selected.contains);
                          for (final UserRole role in choice.roles) {
                            if (all) {
                              _selected.remove(role);
                            } else {
                              _selected.add(role);
                            }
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
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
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
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s12, vertical: AppSpacing.s8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.s8),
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
                  AppSpacing.h4,
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
                  ),
                  AppSpacing.h4,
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
          'مشاوير داخل المدينة',
          Icons.person_rounded,
          <String>['حجز فوري أو مجدول', 'تتبع مباشر للرحلة'],
        ),
      UserRole.captain => const _RoleCardCopy(
          'ركاب وطلبات وطرود',
          Icons.two_wheeler_rounded,
          <String>[
            'طلبات ركاب داخل المدينة',
            'اعتماد الوثائق والمركبة من الإدارة',
            'محفظة وأرباح ومستوى',
          ],
        ),
      UserRole.artisan => const _RoleCardCopy(
          'خدمات منزلية',
          Icons.handyman_rounded,
          <String>['خدمات منزلية متخصصة', 'اعتماد الوثائق من الإدارة', 'محفظة وأرباح'],
        ),
      UserRole.guardian => const _RoleCardCopy(
          'متابعة نقل المدرسة',
          Icons.family_restroom_rounded,
          <String>['تتبع حافلة المدرسة', 'إشعارات الوصول والانطلاق', 'تقرير غياب وتأخر'],
        ),
      UserRole.deliveryAgent => const _RoleCardCopy(
          'توصيل الطلبات والطرود',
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

/// One card in the picker, and the role rows it grants.
///
/// The captain and the courier share one card: the papers are the same, and what
/// a person actually does is switched on from settings afterwards. Picking it
/// still writes both role rows — one card, two grants — because the app's gates
/// and surfaces are per role.
class _Choice {
  const _Choice(this.roles, this._label);

  final List<UserRole> roles;
  final String? _label;

  bool get isPair => roles.length > 1;

  String label(BuildContext context) =>
      isPair ? context.l10n.t('roleLabelCaptainCourier') : roles.first.label;

  String subtitle(BuildContext context) => isPair
      ? context.l10n.t('authRoleCaptainCourierDesc')
      : _cardFor(context, roles.first).subtitle;

  IconData get icon => isPair
      ? Icons.two_wheeler_rounded
      : _cardForIcon(roles.first);

  /// What he fills in himself. The work details differ by role; the name, the
  /// phone and the address are the same three for everyone.
  List<String> typed(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<String> base = <String>[
      l10n.t('authRoleTypedName'),
      l10n.t('authRoleTypedPhone'),
      l10n.t('authRoleTypedAddress'),
    ];
    if (isPair) return base;
    return switch (roles.first) {
      UserRole.cook => <String>[...base, l10n.t('authRoleTypedKitchen')],
      UserRole.merchant => <String>[...base, l10n.t('authRoleTypedShop')],
      UserRole.rider => base,
      _ => <String>[...base, l10n.t('authRoleTypedWork')],
    };
  }

  /// What he uploads, as the admin set it for this role — read from
  /// `role_required_documents`, never written here. Two roles on one card means
  /// the union of their papers, once each.
  List<String> uploads(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final Map<UserRole, List<RoleDocumentSpec>>? papers =
        ref.watch(_requiredPapersProvider).valueOrNull;
    if (papers == null) return const <String>[];
    final List<String> out = <String>[];
    for (final UserRole role in roles) {
      for (final RoleDocumentSpec spec in papers[role] ?? const <RoleDocumentSpec>[]) {
        final String title = spec.titleOf(l10n);
        if (!out.contains(title)) out.add(title);
      }
    }
    return out;
  }

  List<String> bullets(BuildContext context) => isPair
      ? <String>[
          for (final UserRole role in roles) ..._cardFor(context, role).bullets,
        ]
      : _cardFor(context, roles.first).bullets;
}

IconData _cardForIcon(UserRole role) => roleIcon(role);


/// The picker's cards, in the order the operator's list puts them, with the two
/// driving roles merged when both are offered.
List<_Choice> _choices() {
  final List<UserRole> enabled = RolesOffered.enabled;
  final bool merged =
      enabled.contains(UserRole.captain) && enabled.contains(UserRole.deliveryAgent);
  final List<_Choice> out = <_Choice>[];
  bool addedPair = false;
  for (final UserRole role in enabled) {
    if (merged && (role == UserRole.captain || role == UserRole.deliveryAgent)) {
      if (!addedPair) {
        out.add(const _Choice(<UserRole>[UserRole.captain, UserRole.deliveryAgent], null));
        addedPair = true;
      }
      continue;
    }
    out.add(_Choice(<UserRole>[role], null));
  }
  return out;
}

/// One of the card's two lists: what he types, or what he uploads.
class _CardList extends StatelessWidget {
  const _CardList({
    super.key,
    required this.title,
    required this.icon,
    required this.items,
  });

  final String title;
  final IconData icon;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(icon, size: 14, color: AppColors.textSecondary),
            AppSpacing.w4,
            Text(
              title,
              style: theme.textTheme.labelSmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
        AppSpacing.h4,
        Wrap(
          spacing: AppSpacing.s8,
          runSpacing: AppSpacing.s4,
          children: <Widget>[
            for (final String item in items)
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s8, vertical: AppSpacing.s2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
                ),
                child: Text(item, style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ],
    );
  }
}

/// The papers per role, read once for the whole picker.
final FutureProvider<Map<UserRole, List<RoleDocumentSpec>>> _requiredPapersProvider =
    FutureProvider<Map<UserRole, List<RoleDocumentSpec>>>(
  (Ref ref) => ref.read(documentsRepositoryProvider).requiredPapers(),
);

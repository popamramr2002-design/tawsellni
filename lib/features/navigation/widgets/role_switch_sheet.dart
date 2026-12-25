import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../docs/domain/role_document_specs.dart';
import '../role_navigation.dart';

/// What the sheet was used for, so the drawer that opened it knows whether the
/// next step is a role change or an ordinary push.
///
/// The sheet does the switching itself — it is the only place that owns the
/// spinner for the `switch_active_role` call — and hands the destination back.
/// A role change is a `go` (the screens of the role left behind must not sit
/// under Back); an invitation or an application is a `push`, like every other
/// drawer row.
@immutable
class RoleSheetOutcome {
  const RoleSheetOutcome.role(UserRole this.role) : location = null;
  const RoleSheetOutcome.location(String this.location) : role = null;

  final UserRole? role;
  final String? location;

  bool get isRoleChange => role != null;
}

/// The one role row the drawer shows: «تبديل الدور».
///
/// His words: «القائمة فيها صفوف أدوار كتير وأنا عايز صف واحد بس، لما أدوس عليه
/// يفتحلي شاشة فيها الأدوار اللي عندي وتسجيل أدوار جديدة». The drawer keeps one
/// row; everything a role owns is here.
///
/// Three groups, in the order the question is asked:
///
///   1. the role being acted as now, marked, so the sheet opens on an answer;
///   2. the other roles the account holds — tapping one makes it active and
///      lands on that role's screen;
///   3. «أضف دور» — the roles the account does not hold, each opening the flow
///      that actually registers it (the same destinations the drawer's old
///      invitation rows opened).
///
/// A role the account has applied for and does not hold yet (a kitchen waiting
/// for review, or rejected) is its own group between 2 and 3: it is neither a
/// role he can switch to — the database refuses an unapproved role — nor an
/// invitation to apply again.
Future<RoleSheetOutcome?> showRoleSwitchSheet(
  BuildContext context, {
  required UserRole current,
}) {
  return showModalBottomSheet<RoleSheetOutcome>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext sheet) => RoleSwitchSheet(current: current),
  );
}

/// The sheet body. Public so a test can pump it without a router.
class RoleSwitchSheet extends ConsumerStatefulWidget {
  const RoleSwitchSheet({super.key, required this.current});

  /// The role whose drawer opened the sheet. Used when the account's active
  /// role is not one it holds (a cook browsing the customer drawer), so the
  /// sheet still marks a row as the one in force here.
  final UserRole current;

  @override
  ConsumerState<RoleSwitchSheet> createState() => _RoleSwitchSheetState();
}

class _RoleSwitchSheetState extends ConsumerState<RoleSwitchSheet> {
  bool _busy = false;

  Future<void> _switch(UserRole role) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).switchActiveRole(role);
    } catch (error) {
      if (mounted) {
        showAppSnack(context, AppErrors.message(error), error: true);
        setState(() => _busy = false);
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(RoleSheetOutcome.role(role));
  }

  void _open(String location) {
    Navigator.of(context).pop(RoleSheetOutcome.location(location));
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppUser? user = ref.watch(currentUserProvider);
    final RoleFacts facts = RoleFacts.watch(ref, user: user);
    final RoleSwitcher switcher = roleSwitcher(
      user: user,
      facts: facts,
      current: widget.current,
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      child: Column(
        key: const ValueKey<String>('role-sheet'),
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.s20, AppSpacing.s12, AppSpacing.s8, 0),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.t('drawerSwitchRole'),
                    style: AppTextStyles.h3(),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('role-sheet-close'),
                  tooltip: l10n.t('close'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              padding: const EdgeInsets.only(bottom: AppSpacing.s16),
              shrinkWrap: true,
              children: <Widget>[
                _Label(l10n.t('drawerCurrentRole')),
                for (final RoleSwitchEntry entry in switcher.held.where((RoleSwitchEntry e) => e.current))
                  _Row(
                    id: 'role-sheet-current',
                    icon: entry.icon,
                    label: l10n.t(entry.labelKey),
                    selected: true,
                    trailing: Icon(Icons.check_circle_rounded, color: AppColors.primaryDark, size: 22),
                  ),
                if (switcher.held.any((RoleSwitchEntry e) => !e.current)) ...<Widget>[
                  _Label(l10n.t('drawerYourRoles')),
                  for (final RoleSwitchEntry entry in switcher.held.where((RoleSwitchEntry e) => !e.current))
                    _Row(
                      id: 'role-sheet-switch-${entry.role.name}',
                      icon: entry.icon,
                      label: l10n.t(entry.labelKey),
                      trailing: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_left_rounded, size: 20),
                      onTap: _busy ? null : () => _switch(entry.role),
                    ),
                ],
                if (switcher.applications.isNotEmpty) ...<Widget>[
                  _Label(l10n.t('drawerYourRequests')),
                  for (final RoleRow row in switcher.applications)
                    _Row(
                      id: 'role-sheet-application-${row.id}',
                      icon: row.icon,
                      label: l10n.t(row.labelKey),
                      onTap: () => _open(row.location),
                    ),
                ],
                if (switcher.invitations.isNotEmpty) ...<Widget>[
                  _Label(l10n.t('drawerAddRole')),
                  for (final RoleRow row in switcher.invitations)
                    _Row(
                      id: 'role-sheet-add-${row.id}',
                      icon: row.icon,
                      label: l10n.t(row.labelKey),
                      onTap: () => _open(_addRoleLocation(switcher, row)),
                    ),
                ],
                const Padding(
                  padding: EdgeInsets.fromLTRB(AppSpacing.s20, AppSpacing.s12, AppSpacing.s20, 0),
                  child: Divider(height: 1),
                ),
                // Where the drawer's «تفعيل الأدوار» row went: the documents of
                // every role, with their state. One tap from the same place the
                // role rows used to be.
                _Row(
                  id: 'role-sheet-activation',
                  icon: Icons.verified_user_rounded,
                  label: l10n.t('myDocuments'),
                  subtitle: l10n.t('roleDocumentsSubtitle'),
                  onTap: () => _open(AppRoutes.roleActivation),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A quiet heading inside the sheet.
class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.s20, AppSpacing.s16, AppSpacing.s20, 4),
      child: Text(
        text,
        // 12 / 600 from the scale. It used to be `labelSmall` (11) plus a
        // literal weight: below the app's own 12 floor, and a weight the scale
        // was not asked for.
        style: AppTextStyles.caption11RowStrong(AppColors.textSecondary),
      ),
    );
  }
}

/// One 56pt row: an icon, a name and an optional chevron or state.
///
/// 56 and not the Material 48: the drawer rows are 44 tall and the sheet is
/// where a thumb lands after the drawer slides away, so it gets the larger
/// target of the two.
class _Row extends StatelessWidget {
  const _Row({
    required this.id,
    required this.icon,
    required this.label,
    this.subtitle,
    this.trailing,
    this.selected = false,
    this.onTap,
  });

  final String id;
  final IconData icon;
  final String label;
  final String? subtitle;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color tint = selected ? AppColors.primaryDark : AppColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: 2),
      child: Material(
        color: selected ? AppColors.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey<String>(id),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: <Widget>[
                Icon(icon, size: 22, color: tint),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: selected
                            ? AppTextStyles.label14Strong(AppColors.primaryDark)
                            : AppTextStyles.label14(AppColors.textPrimary),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption11Row(AppColors.textSecondary),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a role's screen after the sheet closed the drawer.
///
/// Kept here so both drawers do the same thing with a [RoleSheetOutcome]: a
/// role change is a `go` to the role's landing screen (Back must not walk into
/// the role left behind), anything else is the `push` every drawer row does.
void applyRoleSheetOutcome(BuildContext context, RoleSheetOutcome outcome) {
  final GoRouter router = GoRouter.of(context);
  if (outcome.isRoleChange) {
    router.go(roleLanding(outcome.role!));
  } else {
    unawaited(router.push<void>(outcome.location!));
  }
}

/// Where «أضف دور» goes for one invitation.
///
/// Two cases, and the difference is whether the role has anything to declare:
///
///   * the role declares documents — it goes to the documents screen with that
///     role as its subject, so «فعّل دور جديد» shows only what the role still
///     needs. The invitation's own destination travels with it as `next`, so
///     «كمّل تسجيل الدور» continues into exactly the flow the row used to open;
///     nothing is rerouted, one screen is put in front of it.
///   * the role declares no documents (a kitchen: the application asks for
///     none) — the row opens its own flow directly. Putting an empty documents
///     screen in front of «كن طبّاخ» would be a step that asks nothing and
///     delays the one thing she came to do.
///   * the invitation is for a service the account's role already covers (the
///     school line, for a captain) — its own screen, because there is no new
///     role to activate.
String _addRoleLocation(RoleSwitcher switcher, RoleRow row) {
  final bool alreadyCovered =
      switcher.held.any((RoleSwitchEntry entry) => entry.role == row.role);
  if (alreadyCovered) return row.location;
  // A kitchen's first step is the application, never a document list: the ID is
  // asked for after approval, and a documents screen in front of «كن طبّاخ»
  // delays the one thing she came to do. This used to fall out of the cook
  // having no specs at all; 20270205 gave her one, so the rule is explicit now
  // rather than a side effect of an empty list.
  if (row.role == UserRole.cook) return row.location;
  if (roleDocumentSpecs(row.role).isEmpty) return row.location;
  return '${AppRoutes.roleActivation}?role=${row.role.apiValue}'
      '&next=${Uri.encodeQueryComponent(row.location)}';
}

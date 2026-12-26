import 'package:material_ui/material_ui.dart';

import '../../../core/config/roles_offered.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../docs/domain/document_matrix.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../../docs/domain/role_document_specs.dart';
import '../../navigation/role_navigation.dart';
import '../domain/entities/app_user.dart';

/// «مستنداتي» — every role the account holds, one card each, on one page.
///
/// His words: «عايز تصميم يجمع كل الأدوار فى المستندات» and then «وايضا مش يكونوا
/// فى تصميم عشوائي». So the cards follow the app's own fixed role order
/// ([RolesOffered.all]), they share one grid — the same margins, the same gap,
/// the same card width — and only the roles he actually holds appear. A role he
/// is activating is appended in its own place, so the flow that opened it still
/// has somewhere to land.
///
/// The rules the screen keeps, in his words: no total, no fraction and no
/// percentage anywhere; approved papers are folded to one line inside their own
/// role; a paper that is in the reviewer's hands is its own state and never a
/// thing to upload; and the button at the bottom is the next real action, named.
class DocumentsGroupedView extends StatelessWidget {
  const DocumentsGroupedView({
    super.key,
    required this.user,
    required this.held,
    required this.currentRole,
    required this.matrix,
    required this.states,
    required this.uploading,
    required this.subject,
    required this.onBack,
    required this.onUpload,
    required this.onAccept,
    required this.onRegister,
    required this.onOpen,
    required this.onNewRole,
    required this.onRefresh,
    this.error,
    required this.onRetry,
  });

  final AppUser user;

  /// The roles the account holds, in whatever order the caller read them.
  final List<UserRole> held;

  /// The role in force, marked «الحالي» on its card.
  final UserRole currentRole;

  /// The whole document matrix: every paper, with its state and the roles that
  /// ask for it. The cards are cut from it, so nothing here is re-derived from
  /// a second source.
  final List<MatrixPaper> matrix;

  final Map<UserRole, RoleActivationState> states;
  final Map<String, bool> uploading;

  /// The role being activated from an invitation, when there is one.
  final UserRole? subject;

  final VoidCallback onBack;
  final void Function(UserRole role, RoleDocumentSpec spec) onUpload;
  final void Function(UserRole role) onAccept;
  final void Function(UserRole role) onRegister;
  final void Function(UserRole role) onOpen;
  final VoidCallback onNewRole;
  final Future<void> Function() onRefresh;

  /// The last read's failure, when there was one: shown above the cards with the
  /// way to try again, instead of a page that quietly looks complete.
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<_RoleGroup> groups = _groups();
    final _NextAction? next = _nextAction(l10n, groups);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: <Widget>[
              _Hero(
                user: user,
                roles: <UserRole>[
                  for (final UserRole role in _ordered())
                    if (held.contains(role)) role,
                ],
                onBack: onBack,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s20, AppSpacing.s16, AppSpacing.s20, AppSpacing.s20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (error != null) ...<Widget>[
                      _Notice(
                        color: AppColors.danger,
                        icon: Icons.error_outline_rounded,
                        text: error!,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: GhostButton(
                          label: l10n.t('retry'),
                          onPressed: onRetry,
                        ),
                      ),
                      AppSpacing.h8,
                    ],
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.s10),
                      child: Text(l10n.t('documentsYourRoles'),
                          style: AppTextStyles.caption11(
                              AppColors.textSecondary)),
                    ),
                    for (final _RoleGroup group in groups) ...<Widget>[
                      _RoleGroupCard(
                        group: group,
                        current: group.role == currentRole,
                        activating: !group.held,
                        busy: (String key) =>
                            uploading['${group.role.apiValue}:$key'] ?? false,
                        onUpload: onUpload,
                        onAccept: onAccept,
                        onOpen: onOpen,
                        onRegister: onRegister,
                      ),
                      AppSpacing.h12,
                    ],
                    // «فعّل دور جديد» is never offered twice on one screen. When
                    // the button below is already doing it, this line is gone;
                    // when the button is carrying a real paper, the door to a
                    // new role stays here instead of disappearing.
                    if (_registerable.isNotEmpty &&
                        next?.key != 'documents-activate-role')
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: const ValueKey<String>('documents-activate-role'),
                          onPressed: onNewRole,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text(l10n.t('activateNewRole')),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: next == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s20, AppSpacing.s8, AppSpacing.s20, AppSpacing.md),
                child: AppButton(
                  key: ValueKey<String>(next.key),
                  label: next.label,
                  icon: next.icon,
                  onPressed: next.run,
                ),
              ),
            ),
    );
  }

  /// The app's own role order, then any role this build holds that the picker
  /// does not offer — a role is never hidden from the person who holds it.
  List<UserRole> _ordered() => <UserRole>[
        ...RolesOffered.all,
        for (final UserRole role in UserRole.values)
          if (role != UserRole.admin && !RolesOffered.all.contains(role)) role,
      ];

  List<UserRole> get _registerable => <UserRole>[
        for (final UserRole role in RolesOffered.enabled)
          if (!held.contains(role)) role,
      ];

  List<_RoleGroup> _groups() => <_RoleGroup>[
        for (final UserRole role in _ordered())
          if (held.contains(role) || role == subject)
            _RoleGroup.of(role, matrix,
                state: states[role], held: held.contains(role)),
      ];

  /// The next thing he can actually do, named. A paper in review is not one:
  /// it is in the reviewer's hands, and a button that says «ارفع» over it asks
  /// for something the screen will refuse.
  _NextAction? _nextAction(AppLocalizations l10n, List<_RoleGroup> groups) {
    for (final _RoleGroup group in groups) {
      if (!group.held) {
        return _NextAction(
          key: 'documents-register-${group.role.apiValue}',
          label: l10n.t('documentsContinueRegistration'),
          icon: Icons.arrow_back_rounded,
          run: () => onRegister(group.role),
        );
      }
      for (final MatrixPaper paper in group.open) {
        if (paper.status == DocumentStatus.pending) continue;
        final RoleDocumentSpec spec =
            RoleDocumentSpec(paper.kind, paper.side);
        final bool declaration = paper.kind == DocumentKind.foodSafetyDeclaration;
        return _NextAction(
          key: 'documents-upload-missing',
          label: declaration
              ? l10n.t('cookDeclarationReview')
              : (paper.status == DocumentStatus.rejected
                  ? l10n.t('documentsReuploadNamed',
                      <String, Object?>{'document': paper.titleOf(l10n)})
                  : l10n.t('documentsNextUpload',
                      <String, Object?>{'document': paper.titleOf(l10n)})),
          icon: declaration
              ? Icons.fact_check_outlined
              : Icons.add_a_photo_outlined,
          run: () => declaration
              ? onAccept(group.role)
              : onUpload(group.role, spec),
        );
      }
    }
    if (_registerable.isEmpty) return null;
    return _NextAction(
      key: 'documents-activate-role',
      label: l10n.t('activateNewRole'),
      icon: Icons.add_rounded,
      run: onNewRole,
    );
  }
}

class _NextAction {
  const _NextAction({
    required this.key,
    required this.label,
    required this.icon,
    required this.run,
  });

  final String key;
  final String label;
  final IconData icon;
  final VoidCallback run;
}

/// One role, cut from the matrix: the papers it requires, the papers it merely
/// offers, and the server's stage for it when that has been read.
class _RoleGroup {
  const _RoleGroup(this.role, this.required, this.optional, this.state, this.held);

  factory _RoleGroup.of(
    UserRole role,
    List<MatrixPaper> matrix, {
    RoleActivationState? state,
    required bool held,
  }) {
    int byOrder(MatrixPaper a, MatrixPaper b) => a.order.compareTo(b.order);
    return _RoleGroup(
      role,
      <MatrixPaper>[
        for (final MatrixPaper paper in matrix)
          if (paper.roles.contains(role)) paper,
      ]..sort(byOrder),
      <MatrixPaper>[
        for (final MatrixPaper paper in matrix)
          if (paper.optionalIn.contains(role) && !paper.roles.contains(role))
            paper,
      ]..sort(byOrder),
      state,
      held,
    );
  }

  final UserRole role;
  final List<MatrixPaper> required;
  final List<MatrixPaper> optional;
  final RoleActivationState? state;
  final bool held;

  List<MatrixPaper> get approved => <MatrixPaper>[
        for (final MatrixPaper paper in required)
          if (paper.status == DocumentStatus.approved) paper,
      ];

  /// Everything not approved, in the platform's own order: what is missing, what
  /// was rejected, and what is waiting for the reviewer.
  List<MatrixPaper> get open => <MatrixPaper>[
        for (final MatrixPaper paper in required)
          if (paper.status != DocumentStatus.approved) paper,
      ];

  List<MatrixPaper> get optionalOpen => <MatrixPaper>[
        for (final MatrixPaper paper in optional)
          if (paper.status != DocumentStatus.approved) paper,
      ];

  bool get anyPending => required.any(
      (MatrixPaper paper) => paper.status == DocumentStatus.pending);

  bool get anyRejected => required.any(
      (MatrixPaper paper) => paper.status == DocumentStatus.rejected);

  bool get anyMissing => required.any((MatrixPaper paper) =>
      paper.status == DocumentStatus.missing ||
      paper.status == DocumentStatus.rejected);

  double get progress =>
      required.isEmpty ? 0 : approved.length / required.length;
}

/// The green shelf the page starts with: who this is, and which roles the cards
/// below belong to.
class _Hero extends StatelessWidget {
  const _Hero({required this.user, required this.roles, required this.onBack});

  final AppUser user;
  final List<UserRole> roles;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String? photo = user.photoUrl;
    return Container(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.s20, AppSpacing.s12, AppSpacing.s20, AppSpacing.s20),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius:
            const BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                key: const ValueKey<String>('documents-back'),
                onPressed: onBack,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints(minWidth: 40, minHeight: 40),
                icon: const Icon(Icons.arrow_forward_rounded,
                    size: 22, color: Colors.white),
              ),
              const Spacer(),
              Text(l10n.t('myDocuments'),
                  style: AppTextStyles.caption11Strong(
                      Colors.white.withValues(alpha: 0.75))),
            ],
          ),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                  image: photo != null && photo.trim().isNotEmpty
                      ? DecorationImage(
                          image: photo.startsWith('assets/')
                              ? AssetImage(photo) as ImageProvider<Object>
                              : NetworkImage(photo),
                          fit: BoxFit.cover,
                          onError: (Object _, StackTrace? __) {},
                        )
                      : null,
                ),
                child: photo == null || photo.trim().isEmpty
                    ? const Icon(Icons.person_rounded, color: Colors.white)
                    : null,
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      (user.name == null || user.name!.trim().isEmpty)
                          ? user.phone
                          : user.name!,
                      style: AppTextStyles.h4(Colors.white),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (roles.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.s2),
                        child: Text(
                          roles.map((UserRole role) => role.label).join(' · '),
                          style: AppTextStyles.caption11(
                              Colors.white.withValues(alpha: 0.82)),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One role's card: where it stands, its papers that still need something, and
/// one folded line for the ones already approved.
class _RoleGroupCard extends StatelessWidget {
  const _RoleGroupCard({
    required this.group,
    required this.current,
    required this.activating,
    required this.busy,
    required this.onUpload,
    required this.onAccept,
    required this.onOpen,
    required this.onRegister,
  });

  final _RoleGroup group;
  final bool current;
  final bool activating;
  final bool Function(String key) busy;
  final void Function(UserRole role, RoleDocumentSpec spec) onUpload;
  final void Function(UserRole role) onAccept;
  final void Function(UserRole role) onOpen;
  final void Function(UserRole role) onRegister;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final _Word? word = _word(l10n);
    return Container(
      key: ValueKey<String>('documents-role-card-${group.role.apiValue}'),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg + 2),
        boxShadow: <BoxShadow>[
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, 5)),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.s12, AppSpacing.s12, AppSpacing.s12, AppSpacing.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: AppSpacing.s32,
                height: AppSpacing.s32,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppRadius.sm + 2),
                ),
                child: Icon(roleIcon(group.role),
                    size: 18, color: AppColors.primary),
              ),
              const SizedBox(width: AppSpacing.s10),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(group.role.label,
                          style: AppTextStyles.label14Strong(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (current) ...<Widget>[
                      SizedBox(width: AppSpacing.s6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s6, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(l10n.t('documentsCurrentRole'),
                            style: AppTextStyles.micro9Bold(AppColors.primary)),
                      ),
                    ],
                  ],
                ),
              ),
              if (word != null) ...<Widget>[
                const SizedBox(width: AppSpacing.s8),
                Flexible(child: _DotWord(text: word.text, color: word.color)),
              ],
            ],
          ),
          if (group.required.isNotEmpty) ...<Widget>[
            AppSpacing.h10,
            _SoftBar(value: group.progress, tip: group.anyPending),
          ],
          AppSpacing.h6,
          for (final MatrixPaper paper in group.open)
            _PaperLine(
              role: group.role,
              paper: paper,
              busy: busy(paper.key),
              hint: documentKindHint(l10n, paper.kind),
              onUpload: onUpload,
              onAccept: onAccept,
            ),
          if (group.optionalOpen.isNotEmpty)
            for (final MatrixPaper paper in group.optionalOpen)
              _PaperLine(
                role: group.role,
                paper: paper,
                busy: busy(paper.key),
                hint: documentKindHint(l10n, paper.kind),
                optional: true,
                onUpload: onUpload,
                onAccept: onAccept,
              ),
          if (group.approved.isNotEmpty)
            _FoldedApproved(role: group.role, papers: group.approved),
          if (group.required.isEmpty && group.optional.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
              child: Text(l10n.t('documentsNoRequiredPapers'),
                  style: AppTextStyles.body13(AppColors.textSecondary)),
            ),
          if (group.state?.stage == RoleActivationStage.suspended)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s8),
              child: _Notice(
                key: const ValueKey<String>('documents-suspended'),
                color: AppColors.danger,
                icon: Icons.block_rounded,
                text: l10n.t('documentsSuspended'),
              ),
            ),
          if (group.state?.rejectedDocs.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s8),
              child: _Notice(
                key: const ValueKey<String>('documents-rejected'),
                color: AppColors.danger,
                icon: Icons.error_outline_rounded,
                text: l10n.t('documentsRejected', <String, Object?>{
                  'docs': group.state!.rejectedDocs
                      .map((RoleRequiredDoc doc) => doc.labelOf(l10n))
                      .join(l10n.t('documentsListSeparator')),
                }),
              ),
            ),
          if (!activating &&
              group.state?.stage == RoleActivationStage.approved &&
              group.role != UserRole.admin)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: ValueKey<String>('role-open-${group.role.apiValue}'),
                onPressed: () => onOpen(group.role),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: Text(l10n.t('documentsOpenRole',
                    <String, Object?>{'role': group.role.label})),
              ),
            ),
        ],
      ),
    );
  }

  _Word? _word(AppLocalizations l10n) {
    if (group.state?.stage == RoleActivationStage.suspended) {
      return _Word(l10n.t('documentsRoleWordSuspended'), AppColors.danger);
    }
    if (group.required.isEmpty) return null;
    if (group.anyRejected) {
      return _Word(l10n.t('documentsRoleWordMissing'), AppColors.danger);
    }
    if (group.anyMissing) {
      return _Word(l10n.t('documentsRoleWordMissing'), AppColors.warning);
    }
    if (group.anyPending) {
      return _Word(l10n.t('documentsRoleWordReview'), AppColors.warning);
    }
    return _Word(l10n.t('documentsRoleWordDone'), AppColors.accent);
  }
}

class _Word {
  const _Word(this.text, this.color);
  final String text;
  final Color color;
}

/// The progress bar he chose: one soft bar, the accent gradient, a gentle inner
/// shadow so it sits in the card, filling from the right. When a paper of this
/// role is with the reviewer the tip turns pale orange; otherwise it stays the
/// accent. It carries no number, and it never will.
class _SoftBar extends StatelessWidget {
  const _SoftBar({required this.value, required this.tip});

  final double value;
  final bool tip;

  @override
  Widget build(BuildContext context) {
    final double filled = value.clamp(0.0, 1.0);
    final Color paleTip = Color.lerp(AppColors.warning, Colors.white, 0.45)!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.xs),
      child: SizedBox(
        height: AppSpacing.s8,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = constraints.maxWidth * filled;
            return Stack(
              children: <Widget>[
                Positioned.fill(child: ColoredBox(color: AppColors.border)),
                if (width > 0)
                  PositionedDirectional(
                    start: 0,
                    top: 0,
                    bottom: 0,
                    width: width,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: <Color>[
                                  AppColors.primary.withValues(alpha: 0.82),
                                  AppColors.primary,
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (tip && width > 26)
                          SizedBox(width: AppSpacing.s12, child: ColoredBox(color: paleTip)),
                      ],
                    ),
                  ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.black.withValues(alpha: 0.08),
                          Colors.transparent,
                        ],
                        stops: const <double>[0, 0.55],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One paper that still needs something from him. The whole row is the action:
/// a photograph to hand in, or an agreement to read and accept.
class _PaperLine extends StatelessWidget {
  const _PaperLine({
    required this.role,
    required this.paper,
    required this.busy,
    required this.onUpload,
    required this.onAccept,
    this.hint,
    this.optional = false,
  });

  final UserRole role;
  final MatrixPaper paper;
  final bool busy;
  final String? hint;
  final bool optional;
  final void Function(UserRole role, RoleDocumentSpec spec) onUpload;
  final void Function(UserRole role) onAccept;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final DocumentStatus status = paper.status;
    final bool locked = status == DocumentStatus.pending;
    final bool declaration = paper.kind == DocumentKind.foodSafetyDeclaration;
    final Color color = switch (status) {
      DocumentStatus.approved => AppColors.accent,
      DocumentStatus.pending => AppColors.warning,
      DocumentStatus.rejected => AppColors.danger,
      DocumentStatus.missing => AppColors.warning,
    };
    final VoidCallback? action = locked
        ? null
        : () => declaration
            ? onAccept(role)
            : onUpload(role, RoleDocumentSpec(paper.kind, paper.side));
    return KeyedSubtree(
      key: ValueKey<String>('role-upload-${role.apiValue}:${paper.key}'),
      child: InkWell(
        key: ValueKey<String>('documents-row-${role.apiValue}-${paper.key}'),
        onTap: action,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.s6),
          child: Row(
            children: <Widget>[
              _PaperThumb(paper: paper),
              const SizedBox(width: AppSpacing.s10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(paper.titleOf(l10n),
                              style: AppTextStyles.label14(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                        ),
                        if (optional) ...<Widget>[
                          AppSpacing.w4,
                          Text(l10n.t('documentsOptionalPill'),
                              style: AppTextStyles.micro9Bold(
                                  AppColors.textSecondary)),
                        ],
                      ],
                    ),
                    if (hint != null && hint!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.s2),
                        child: Text(hint!,
                            style: AppTextStyles.micro9(
                                AppColors.textSecondary)),
                      ),
                  ],
                ),
              ),
              AppSpacing.w8,
              if (busy)
                const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
              else
                _DotWord(text: _word(l10n, status), color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// A paper's state as one short word: the row already says what the paper is,
/// and «غير مرفوعة» reads as a sentence about somebody's mistake.
String _word(AppLocalizations l10n, DocumentStatus status) => switch (status) {
      DocumentStatus.approved => l10n.t('documentsStageApproved'),
      DocumentStatus.pending => l10n.t('documentsGroupPending'),
      DocumentStatus.rejected => l10n.t('documentsPaperRejected'),
      DocumentStatus.missing => l10n.t('documentsPaperMissing'),
    };

/// The papers already approved, folded to one line inside their own role. One
/// tap opens them: «معتمد» is something he can see, not something the screen
/// promises.
class _FoldedApproved extends StatefulWidget {
  const _FoldedApproved({required this.role, required this.papers});

  final UserRole role;
  final List<MatrixPaper> papers;

  @override
  State<_FoldedApproved> createState() => _FoldedApprovedState();
}

class _FoldedApprovedState extends State<_FoldedApproved> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          key: ValueKey<String>(
              'documents-folded-${widget.role.apiValue}'),
          onTap: () => setState(() => _open = !_open),
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s6),
            child: Row(
              children: <Widget>[
                Icon(Icons.check_circle_rounded,
                    size: 16, color: AppColors.accent),
                AppSpacing.w8,
                Text(l10n.t('documentsApprovedFolded'),
                    style: AppTextStyles.caption11(AppColors.textSecondary)),
                const Spacer(),
                Icon(
                    _open
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_left_rounded,
                    size: 18,
                    color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
        if (_open)
          for (final MatrixPaper paper in widget.papers)
            Padding(
              key: ValueKey<String>(
                  'documents-row-${widget.role.apiValue}-${paper.key}'),
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
              child: Row(
                children: <Widget>[
                  _PaperThumb(paper: paper),
                  const SizedBox(width: AppSpacing.s10),
                  Expanded(
                    child: Text(paper.titleOf(l10n),
                        style: AppTextStyles.body13(AppColors.textSecondary)),
                  ),
                  _DotWord(
                      text: l10n.t(DocumentStatus.approved.labelKey),
                      color: AppColors.accent),
                ],
              ),
            ),
      ],
    );
  }
}

/// The paper's thumbnail: one size for every row in every card, so the cards
/// line up down the page.
const double _thumbSize = 38;

class _PaperThumb extends StatelessWidget {
  const _PaperThumb({required this.paper});

  final MatrixPaper paper;

  @override
  Widget build(BuildContext context) {
    final String? url = paper.fileUrl;
    final bool hasImage = url != null && url.trim().isNotEmpty;
    final bool pending = paper.status == DocumentStatus.pending;
    return SizedBox(
      width: _thumbSize,
      height: _thumbSize,
      child: Stack(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Container(
              width: _thumbSize,
              height: _thumbSize,
              color: AppColors.background,
              child: hasImage
                  ? (url.startsWith('assets/')
                      ? Image.asset(url, fit: BoxFit.cover)
                      : Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (BuildContext _, Object __,
                                  StackTrace? ___) =>
                              Icon(Icons.image_outlined,
                                  size: 18,
                                  color: AppColors.textSecondary),
                        ))
                  : Icon(_icon(), size: 18, color: _color()),
            ),
          ),
          if (pending && hasImage)
            PositionedDirectional(
              bottom: 0,
              end: 0,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.s2),
                decoration: BoxDecoration(
                    color: AppColors.warning, shape: BoxShape.circle),
                child: const Icon(Icons.schedule_rounded,
                    size: AppSpacing.s10, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }

  IconData _icon() => switch (paper.status) {
        DocumentStatus.approved => Icons.verified_rounded,
        DocumentStatus.pending => Icons.schedule_rounded,
        DocumentStatus.rejected => Icons.error_rounded,
        DocumentStatus.missing => _kindIcon(),
      };

  Color _color() => switch (paper.status) {
        DocumentStatus.approved => AppColors.accent,
        DocumentStatus.pending => AppColors.warning,
        DocumentStatus.rejected => AppColors.danger,
        DocumentStatus.missing => AppColors.textSecondary,
      };

  IconData _kindIcon() => switch (paper.kind) {
        DocumentKind.nationalId => Icons.badge_outlined,
        DocumentKind.passport => Icons.menu_book_outlined,
        DocumentKind.selfie => Icons.face_retouching_natural_outlined,
        DocumentKind.drivingLicense => Icons.drive_eta_outlined,
        DocumentKind.vehicleLicense => Icons.directions_car_outlined,
        DocumentKind.vehiclePhoto => Icons.photo_camera_outlined,
        DocumentKind.healthCertificate => Icons.health_and_safety_outlined,
        DocumentKind.commercialLicense => Icons.store_mall_directory_outlined,
        DocumentKind.taxCard => Icons.receipt_long_outlined,
        DocumentKind.policeRecord => Icons.gavel_outlined,
        DocumentKind.licenseGrade => Icons.workspace_premium_outlined,
        DocumentKind.foodSafetyDeclaration => Icons.fact_check_outlined,
      };
}

class _DotWord extends StatelessWidget {
  const _DotWord({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        AppSpacing.w4,
        Flexible(
          child: Text(text,
              style: AppTextStyles.caption11(color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.s8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, color: color, size: 18),
          AppSpacing.w8,
          Expanded(child: Text(text, style: AppTextStyles.caption11())),
        ],
      ),
    );
  }
}

String owedText(AppLocalizations l10n, int uploads, int agreements) {
  if (uploads > 0 && agreements > 0) {
    return l10n.t('documentsOwedSplit',
        <String, Object?>{'upload': uploads, 'agree': agreements});
  }
  if (agreements > 0) {
    return l10n.t('documentsOwedAgree', <String, Object?>{'agree': agreements});
  }
  if (uploads == 0) {
    // Nothing left: a count, and no verb. «0 ترفعه» tells a man to upload
    // nothing, which is a sentence with a hole in it.
    return l10n.t('documentsOwedNone', <String, Object?>{'count': uploads});
  }
  return l10n.t('documentsOwedUpload',
      <String, Object?>{'upload': uploads});
}

/// The sentence beside each paper, derived from the rows the panel edits: all
/// roles, every role but a few, some roles, one — or, for a paper nobody is
/// required to hand in, «اختياري».
///
/// It used to read «مطلوب» alone over a row tagged «اختياري»: two words that
/// contradict each other on one line.
String documentRolesSentence(
    AppLocalizations l10n, MatrixPaper paper, Set<UserRole> everyRole) {
  if (paper.sharedByEveryRole) return l10n.t('docSharedAll');
  final Set<UserRole> missing = everyRole.difference(paper.roles.toSet());
  if (paper.roles.length > 1 && missing.length == 1) {
    return l10n.t('docSharedExcept', <String, Object?>{'roles': missing.single.label});
  }
  // A paper the panel saved with no role at all, and no role offering it: the
  // sentence used to read «مطلوب لدور .» — a hole where the name should be.
  if (paper.roles.isEmpty && paper.optionalIn.isEmpty) return l10n.t('docRequiredGeneral');
  if (paper.roles.isEmpty) {
    return l10n.t('documentsOptionalForRoles', <String, Object?>{
      'roles': _names(l10n, paper.optionalIn.map((UserRole r) => r.label).toList()),
    });
  }
  final String names = _names(l10n, paper.roles.map((UserRole r) => r.label).toList());
  if (paper.roles.length > 1) {
    return l10n.t('docSharedSome', <String, Object?>{'roles': names});
  }
  return l10n.t('docRequiredFor', <String, Object?>{'roles': names});
}

String _names(AppLocalizations l10n, List<String> values) {
  if (values.isEmpty) return '';
  if (values.length == 1) return values.first;
  return l10n.t('documentsListAnd', <String, Object?>{
    'head': values.sublist(0, values.length - 1).join(l10n.t('documentsListSeparator')),
    'last': values.last,
  });
}

/// The one line a paper needs when its name alone does not say what to bring.
///
/// «درجة الرخصة» was the paper he asked about by name: the word is the traffic
/// department's, and a driver reading it on a phone does not know whether it
/// wants a number, a photo or a grade.
String? documentKindHint(AppLocalizations l10n, DocumentKind kind) =>
    switch (kind) {
      DocumentKind.licenseGrade => l10n.t('docHint_license_grade'),
      _ => null,
    };

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/config/roles_offered.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../kitchens/data/kitchen_repository.dart';
import '../../kitchens/providers/kitchen_providers.dart';
import '../../docs/data/document_matrix_provider.dart';
import '../../docs/domain/document_matrix.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../../docs/domain/role_document_specs.dart';
import '../../navigation/role_navigation.dart';
import '../../support/domain/entities/support_models.dart';
import '../../support/presentation/notification_center.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';

/// «مستنداتي» — every document the account has, for one role at a time.
///
/// His words: «كل دور بيعرض مستنداته لوحده والشاشة بقت تقيلة؛ عايز المستندات
/// كلها في تاب واحد، ولما أختار دور تظهر مستنداته هو، الإلزامي منها إلزامي
/// والباقي اختياري، و«فعّل دور جديد» يوريني اللي الدور ده ناقصه بس».
///
/// The screen has a **subject**: one role. What it shows depends on the
/// question being asked about that role:
///
///   * the account holds it — every document of the role, required ones first
///     and marked «إلزامي», optional ones below in their own section, each with
///     its own state. An approved document is never asked for again.
///   * the account does not hold it («فعّل دور جديد») — only what the role
///     still needs: required and not yet approved first, optional and not yet
///     approved below. Nothing approved, nothing already counted.
///
/// The data does the two things this screen has to show honestly, and neither
/// is re-derived here: `role_required_documents` (mirrored as
/// `kRoleDocumentSpecs`) declares which documents a role needs and which are
/// optional, and `resolveRoleActivation` decides whether a document counts —
/// a shared kind (selfie, national ID) counts for every role and carries
/// `fromRole`, a role-specific kind counts only for the role it was uploaded
/// for. A shared document therefore appears **once**, in the role it was
/// approved under, and every other role says «محسوب من دور …».
class RoleActivationScreen extends ConsumerStatefulWidget {
  const RoleActivationScreen({super.key, this.initialRole, this.initialNext});

  /// The role the screen opens on. The role sheet's «أضف دور» passes the role
  /// that was chosen, so the screen arrives already asking the right question.
  final UserRole? initialRole;

  /// The flow «كمّل تسجيل الدور» continues into, when the screen was opened
  /// from an invitation that already knew it. Null means the role's own
  /// registration route.
  final String? initialNext;

  @override
  ConsumerState<RoleActivationScreen> createState() =>
      _RoleActivationScreenState();
}

class _RoleActivationScreenState extends ConsumerState<RoleActivationScreen> {
  bool _loading = false;
  bool _opening = false;
  final ImagePicker _picker = ImagePicker();

  /// Drives the sticky «ارفع الناقص» button, which takes him to the top of the
  /// list where the missing papers are.
  final ScrollController _scroll = ScrollController();

  /// The role card is where a missing paper is actually handed in, so the sticky
  /// button takes him there rather than to the top of the page — the top is the
  /// progress card, which has nothing to press.
  final GlobalKey _roleCardKey = GlobalKey();

  final Map<UserRole, RoleActivationState> _states =
      <UserRole, RoleActivationState>{};
  final Map<UserRole, String> _errors = <UserRole, String>{};
  final Map<UserRole, bool> _roleLoading = <UserRole, bool>{};
  final Map<String, bool> _uploading = <String, bool>{};

  /// The role this screen is about. Set from the route when it comes from the
  /// sheet, otherwise the role the account is acting as.
  UserRole? _subject;

  /// True when the subject is a role the account does not hold yet: the screen
  /// then shows what that role still needs instead of everything it has.
  bool _activating = false;

  @override
  void initState() {
    super.initState();
    _subject = widget.initialRole;
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _loadStates(showSpinner: true));
  }

  AppUser? get _user => ref.read(currentUserProvider);

  List<UserRole> get _held {
    final AppUser? user = _user;
    if (user == null) return const <UserRole>[];
    final List<UserRole> roles =
        user.roles.isEmpty ? <UserRole>[user.role] : user.roles;
    return roles;
  }

  /// The role in force, which is what the screen opens on when nothing chose a
  /// role for it.
  UserRole get _activeRole {
    final AppUser? user = _user;
    final UserRole? subject = _subject;
    if (subject != null) return subject;
    if (user == null) return UserRole.rider;
    return user.role;
  }

  /// Every role the app can register, minus the ones the account holds.
  /// The roles the operator still offers, minus the ones he already holds. A
  /// role turned off in the panel is not offered here either — the same list the
  /// picker draws from.
  List<UserRole> get _registerable => <UserRole>[
        for (final UserRole role in RolesOffered.enabled)
          if (!_held.contains(role)) role,
      ];

  Future<void> _loadStates({bool showSpinner = true}) async {
    final AppUser? user = _user;
    if (user == null) return;
    final List<UserRole> roles = <UserRole>[
      ..._held,
      if (_subject != null && !_held.contains(_subject)) _subject!,
    ];
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        for (final UserRole role in roles) {
          _roleLoading[role] = true;
          _errors.remove(role);
        }
      });
    }
    await Future.wait(roles.map((UserRole role) async {
      try {
        final RoleActivationState state =
            await ref.read(documentsRepositoryProvider).roleActivation(role);
        if (!mounted) return;
        setState(() {
          _states[role] = state;
          _errors.remove(role);
          _roleLoading[role] = false;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _errors[role] = AppErrors.message(error);
          _roleLoading[role] = false;
        });
      }
    }));
    if (mounted) setState(() => _loading = false);
  }

  /// Chooses the role the screen is about.
  void _choose(UserRole role) {
    setState(() {
      _subject = role;
      _activating = !_held.contains(role);
    });
    if (!_states.containsKey(role)) _loadStates(showSpinner: false);
  }

  /// «فعّل دور جديد»: the roles the account does not hold.
  Future<void> _pickNewRole() async {
    final AppLocalizations l10n = context.l10n;
    final List<UserRole> candidates = _registerable;
    if (candidates.isEmpty) {
      showAppSnack(context, l10n.t('activateNewRoleNone'));
      return;
    }
    final UserRole? picked = await showModalBottomSheet<UserRole>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.s20, AppSpacing.s16,
                  AppSpacing.s20, AppSpacing.s8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child:
                    Text(l10n.t('activateNewRole'), style: AppTextStyles.h3()),
              ),
            ),
            for (final UserRole role in candidates)
              ListTile(
                key: ValueKey<String>('documents-new-role-${role.name}'),
                leading: Icon(roleIcon(role), color: AppColors.primary),
                title: Text(role.label, style: AppTextStyles.label14()),
                trailing: const Icon(Icons.chevron_left_rounded, size: 20),
                onTap: () => Navigator.of(sheet).pop(role),
              ),
            const SizedBox(height: AppSpacing.s16),
          ],
        ),
      ),
    );
    if (picked != null) _choose(picked);
  }

  Future<void> _openRole(UserRole role) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      if (_user?.role != role) {
        try {
          await ref
              .read(authControllerProvider.notifier)
              .switchActiveRole(role);
        } catch (error) {
          final String raw = error.toString();
          if (raw.contains('role_not_held') ||
              raw.contains('role_not_approved')) {
            await ref
                .read(documentsRepositoryProvider)
                .requestRoleActivation(role);
            await ref
                .read(authControllerProvider.notifier)
                .switchActiveRole(role);
          } else {
            rethrow;
          }
        }
      }
      if (mounted) context.go(roleLanding(role));
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  /// The registration flow of a role the account does not hold: the documents
  /// are the first half of it, and this is the door to the second.
  ///
  /// [RoleActivationScreen.initialNext] wins when it is set: the invitation that
  /// sent somebody here already named the flow, and rerouting it would quietly
  /// change where «كن كابتن» leads.
  void _register(UserRole role) {
    context.push(widget.initialNext ?? roleRegistration(role));
  }

  /// The declaration is not a paper: there is nothing to photograph, and «ارفع»
  /// over it asks a cook for a file that does not exist.
  ///
  /// She reads the words the server holds and agrees; the server records the
  /// version she agreed to, with the words it holds, so the row can always say
  /// what was agreed and when.
  Future<void> _acceptDeclaration(UserRole role) async {
    final KitchenRepository kitchens = ref.read(kitchenRepositoryProvider);
    String? text;
    try {
      text = await kitchens.declarationText(kCookDeclarationVersion);
    } catch (_) {
      text = null;
    }
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      showAppSnack(context, context.l10n.t('declarationUnavailable'), error: true);
      return;
    }
    final bool? agreed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n.t('cookDeclarationTitle')),
        content: SingleChildScrollView(
          child: Text(
            text!,
            key: const ValueKey<String>('documents-declaration-text'),
            style: AppTextStyles.body13(),
          ),
        ),
        actions: <Widget>[
          GhostButton(
            label: dialogContext.l10n.t('cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          PrimaryButton(
            key: const ValueKey<String>('documents-declaration-agree'),
            label: dialogContext.l10n.t('cookDeclarationAgree'),
            expand: false,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return;
    try {
      await kitchens.recordDeclaration(kCookDeclarationVersion);
      if (mounted) showAppSnack(context, context.l10n.t('cookDeclarationRecorded'));
      await _loadStates(showSpinner: false);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  Future<void> _uploadSpec(UserRole role, RoleDocumentSpec spec) async {
    final String key = '${role.apiValue}:${spec.key}';
    setState(() => _uploading[key] = true);
    try {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 70,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (picked == null) return;
      final String path =
          await ref.read(documentsRepositoryProvider).uploadDocument(
                kind: spec.kind,
                side: spec.side,
                file: picked,
              );
      await ref.read(documentsRepositoryProvider).saveDocument(
            kind: spec.kind,
            side: spec.side,
            storagePath: path,
            role: role,
          );
      await ref.read(documentsRepositoryProvider).requestRoleActivation(role);
      if (mounted) {
        showAppSnack(
            context,
            context.l10n
                .t('documentUploaded', <String, Object?>{'title': spec.titleOf(context.l10n)}));
      }
      await _loadStates(showSpinner: false);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _uploading.remove(key));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppUser? user = ref.watch(currentUserProvider);

    ref.listen<AsyncValue<AppNotification>>(
      notificationCenterProvider,
      (AsyncValue<AppNotification>? previous,
          AsyncValue<AppNotification> next) {
        if (next.hasValue) _loadStates(showSpinner: false);
      },
    );

    final List<MatrixPaper> matrix =
        ref.watch(documentMatrixProvider).valueOrNull ?? const <MatrixPaper>[];
    final UserRole subject = _activeRole;
    // The count belongs to the role this screen is about: the strip, the role
    // card and this button are one answer, so a rider whose own papers are all
    // approved is never asked to upload two more for a role he has not opened.
    final int missingPapers = missingPaperCount(matrix, subject);
    final RoleActivationState? state = _states[subject];
    final bool held = _held.contains(subject);
    final bool activating = _activating || !held;

    return Scaffold(
      appBar: AppBar(
        // The button under this bar used to slide under it: a transparent bar
        // over a scrolling list reads as a clipped control, which is exactly
        // what he photographed. The bar is an opaque surface with a hairline
        // now, the same treatment every other screen's bar has.
        title: Text(l10n.t('myDocuments')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: AppColors.border),
        ),
        leading: IconButton(
          key: const ValueKey<String>('documents-back'),
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      bottomNavigationBar: missingPapers == 0
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.s8, AppSpacing.md, AppSpacing.md),
                child: AppButton(
                  key: const ValueKey<String>('documents-upload-missing'),
                  label: l10n.t('documentsUploadMissing', <String, Object?>{
                    'count': missingPapers,
                  }),
                  // Not an upload arrow: half of what is missing is an
                  // agreement, and an arrow pointing up promises a file.
                  icon: Icons.playlist_add_check_rounded,
                  // The count is the role on screen's own missing papers, which
                  // is exactly the number of rows the card below offers to
                  // upload — one number, one list.
                  onPressed: () {
                    final BuildContext? target = _roleCardKey.currentContext;
                    if (target != null) {
                      Scrollable.ensureVisible(target,
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                          alignment: 0.02);
                    }
                  },
                ),
              ),
            ),
      body: SafeArea(
        child: user == null
            ? StateViews.empty(
                icon: Icons.lock_outline_rounded,
                title: l10n.t('documentsSignIn'),
              )
            : RefreshIndicator(
                onRefresh: () => _loadStates(showSpinner: false),
                child: ListView(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  // The sticky «ارفع الناقص» button floats over the list: the
                  // bottom padding is the button plus its margin, or the last
                  // group hides behind it.
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    missingPapers == 0 ? AppSpacing.s32 : 96,
                  ),
                  children: <Widget>[
                    _ProgressCard(
                      papers: matrix,
                      held: _held,
                      current: subject,
                    ),
                    AppSpacing.h12,
                    if (bestUnlock(matrix, _held) != null) ...<Widget>[
                      _StartHereCard(
                        sides: bestUnlock(matrix, _held)!,
                        papers: matrix,
                        held: _held,
                        onUpload: (UserRole role, RoleDocumentSpec spec) =>
                            _uploadSpec(role, spec),
                        onAccept: _acceptDeclaration,
                      ),
                      AppSpacing.h12,
                    ],
                    _RoleChips(
                      held: _held,
                      states: _states,
                      selected: subject,
                      onSelected: _choose,
                      onNewRole: _pickNewRole,
                      activating: activating,
                    ),
                    AppSpacing.h16,
                    _MatrixSection(
                        role: subject,
                        onUpload: (UserRole role, RoleDocumentSpec spec) =>
                            _uploadSpec(role, spec),
                        onAccept: _acceptDeclaration),
                    AppSpacing.h16,
                    if (_errors[subject] != null)
                      _ErrorCard(
                          message: _errors[subject]!,
                          onRetry: () => _loadStates())
                    else
                      _RoleDocuments(
                        key: _roleCardKey,
                        role: subject,
                        state: state,
                        loading: _roleLoading[subject] ?? _loading,
                        activating: activating,
                        uploading: _uploading,
                        matrix: matrix,
                        onUpload: (RoleDocumentSpec spec) =>
                            _uploadSpec(subject, spec),
                        onAccept: () => _acceptDeclaration(subject),
                        onOpen: _opening ? null : () => _openRole(subject),
                        onRegister: () => _register(subject),
                        onRetry: () => _loadStates(showSpinner: false),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Every paper the platform can ask for, with the roles that need it beside it.
///
/// His words: «التفضل فى قائمة المستندات يتم عرض كل المستندات لكل الادوار واظهار
/// رسالة للمستخدم للتمتع بكل الادوار قم برفع المستندات وبجانب المستندات المشتركة
/// الزانى والغير مشتركة تم توضيح المستند مطلوب لدور اية». So this is not the
/// current role's list any more: it is the whole matrix, one row per paper, and
/// the sentence beside each paper is derived from the rows the panel edits.
///
/// Three states, because the screen has one job: a filled green check for what he
/// has, a clock for what the admin is reviewing, an empty circle for what is
/// genuinely his to upload. A paper under review is its own group — telling a
/// person to upload something he cannot upload is a screen lying about what it
/// wants from him.
class _MatrixSection extends ConsumerWidget {
  const _MatrixSection({
    required this.onUpload,
    required this.onAccept,
    required this.role,
  });

  final void Function(UserRole role, RoleDocumentSpec spec) onUpload;
  final void Function(UserRole role) onAccept;

  /// The role the numbers describe.
  final UserRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final List<MatrixPaper> papers =
        ref.watch(documentMatrixProvider).valueOrNull ?? const <MatrixPaper>[];
    if (papers.isEmpty) return const SizedBox.shrink();
    final AppUser? user = ref.watch(currentUserProvider);
    final List<UserRole> held = <UserRole>{
      if (user != null) ...user.roles,
      if (user != null) user.role,
    }.toList();
    // This section answers one question — what another role would cost him — so
    // it lists only papers no role he holds asks for. His own papers are the
    // role card below: the same paper in both places, under a heading that
    // counted something else, is how a captain's page came to list a cook's
    // health certificate under «مطلوب كمان لـ» with no role named at all.
    // The subject role is the card below, even when he does not hold it yet: its
    // papers in this list too would be one paper counted in two places, which is
    // the defect this section was rebuilt to remove.
    final List<MatrixPaper> forOthers = <MatrixPaper>[
      for (final MatrixPaper paper in papersForRolesNotHeld(papers, held))
        if (!paper.roles.contains(role)) paper,
    ];
    final List<_PaperRow> rows = <_PaperRow>[
      for (final _PaperRow row in _PaperRow.merge(forOthers))
        if (row.group != MatrixGroup.haveIt) row,
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    final int missingRows = rows
        .where((_PaperRow r) =>
            r.group == MatrixGroup.mustUpload || r.group == MatrixGroup.otherRole)
        .length;
    final int pendingRows =
        rows.where((_PaperRow r) => r.group == MatrixGroup.pendingReview).length;
    final Set<UserRole> everyRole = <UserRole>{
      for (final MatrixPaper paper in papers) ...paper.roles,
    };

    final List<Widget> children = <Widget>[
      AppCard(
        key: const ValueKey<String>('documents-invite-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.workspace_premium_rounded, color: AppColors.primary, size: 20),
                AppSpacing.w8,
                Expanded(
                  child: Text(l10n.t('documentsMatrixInviteTitle'),
                      style: AppTextStyles.label14Strong()),
                ),
              ],
            ),
            AppSpacing.h8,
            _OtherRolesStrip(
              missingPapers: missingRows,
              pendingPapers: pendingRows,
              readyRoles: readyToActivateCount(papers, held),
            ),
          ],
        ),
      ),
    ];

    /// The roles a group's papers are owed by, named rather than counted.
    String rolesOf(List<_PaperRow> rows, MatrixGroup group) {
      final List<UserRole> roles = rolesOfPapers(<MatrixPaper>[
        for (final _PaperRow row in rows.where((_PaperRow r) => r.group == group))
          row.lead,
      ]);
      final List<String> names = <String>[
        for (final UserRole role in roles) role.label,
      ];
      // «كابتن» / «كابتن ومحاسب»: the same joining the paper rows use.
      if (names.isEmpty) return '';
      if (names.length == 1) return names.single;
      return '${names.sublist(0, names.length - 1).join('، ')} و${names.last}';
    }

    MatrixGroup? lastGroup;
    List<Widget> group = <Widget>[];
    void flush() {
      if (group.isEmpty) return;
      children.add(AppSpacing.h8);
      children.add(AppCard(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
        child: Column(children: group),
      ));
      group = <Widget>[];
    }

    for (final _PaperRow row in rows) {
      if (row.group != lastGroup) {
        flush();
        lastGroup = row.group;
        children
          ..add(AppSpacing.h16)
          ..add(Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  // The group names **who** the papers are for, not how many of
                  // them there are. «ناقص ترفعه 2» sat under a strip that said
                  // «0 ناقص ترفعه»: same words, two numbers, one page. A count
                  // beside a word that already carries a count is the defect.
                  switch (row.group) {
                    MatrixGroup.mustUpload => l10n.t('documentsMissingForRoles',
                        <String, Object?>{'roles': rolesOf(rows, row.group)}),
                    MatrixGroup.pendingReview => l10n.t('documentsGroupPending'),
                    MatrixGroup.haveIt => l10n.t('documentsGroupApproved'),
                    MatrixGroup.otherRole => l10n.t('documentsMissingForRoles',
                        <String, Object?>{'roles': rolesOf(rows, row.group)}),
                  },
                  style: AppTextStyles.label14Strong(),
                ),
              ),
            ],
          ));
      } else {
        group.add(Divider(height: 1, thickness: 1, color: AppColors.border));
      }
      group.add(_MatrixRow(
        row: row,
        held: held,
        everyRole: everyRole,
        onUpload: onUpload,
        onAccept: onAccept,
      ));
    }
    flush();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

/// «3 معتمد · 3 ناقص · 4 أدوار تانية», with a dot per part: the strip is what
/// makes the screen feel like it is going somewhere.
/// What a role still owes, named by what closes it.
///
/// One counter over both actions made the screen say «ارفع الناقص (2)» while the
/// row under it said «راجع الإقرار ووافق»: a man goes looking for two files and
/// finds one. The words follow the kinds, so a role that owes only papers reads
/// exactly as it did, and any role that owes a declaration — today the cook,
/// tomorrow whichever the panel adds — reads right without a special case.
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

/// The numbers of the «another role» section, each naming its own unit.
///
/// This card used to print the role on screen's progress — «كابتن · 4 معتمد ·
/// 1 ترفعه» — above a list of every role's papers, so the count and the rows
/// under it were answers to two different questions. Here every number counts
/// what the section actually lists: papers he can hand in, papers under review,
/// and the roles those papers would open.
class _OtherRolesStrip extends StatelessWidget {
  const _OtherRolesStrip({
    required this.missingPapers,
    required this.pendingPapers,
    required this.readyRoles,
  });

  /// Papers another role asks for that he has not uploaded: one per row.
  final int missingPapers;

  /// Papers another role asks for that are already with the admin.
  final int pendingPapers;

  /// Roles he does not hold whose papers are all approved: nothing to do.
  final int readyRoles;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Wrap(
      spacing: AppSpacing.s12,
      runSpacing: AppSpacing.s4,
      children: <Widget>[
        if (missingPapers > 0)
          _StripItem(
              color: AppColors.primary,
              text: l10n.plural('documentsOtherMissing', missingPapers)),
        if (pendingPapers > 0)
          _StripItem(
              color: AppColors.warning,
              text: l10n.plural('documentsOtherPending', pendingPapers)),
        // «دور واحد تقدر تفعله» — a count and a noun that agree. «1 أدوار» was
        // the screen printing a plural over a single role.
        _StripItem(
            color: AppColors.accent,
            text: l10n.plural('documentsReadyRoles', readyRoles)),
      ],
    );
  }
}

class _StripItem extends StatelessWidget {
  const _StripItem({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
      Container(
        width: AppSpacing.s8,
        height: AppSpacing.s8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      AppSpacing.w4,
      Text(text, style: AppTextStyles.caption11()),
    ]);
  }
}

/// One paper as the list shows it: both sides together, one action.
class _PaperRow {
  const _PaperRow(this.sides);

  final List<MatrixPaper> sides;

  MatrixPaper get lead => sides.first;

  /// A paper is never shown as «ناقص ترفعه» while one of its sides is waiting
  /// for the admin: under review comes before missing, so a person is not asked
  /// for something he has already handed in.
  MatrixGroup get group => groupOfSides(sides);

  bool get approved => sides.every((MatrixPaper s) => s.status == DocumentStatus.approved);

  bool get pending =>
      !approved && sides.any((MatrixPaper s) => s.status == DocumentStatus.pending);

  List<MatrixPaper> get missingSides => sides
      .where((MatrixPaper s) =>
          s.status == DocumentStatus.missing || s.status == DocumentStatus.rejected)
      .toList();

  String get key => lead.kind.apiValue;

  static List<_PaperRow> merge(List<MatrixPaper> papers) =>
      <_PaperRow>[for (final List<MatrixPaper> sides in mergePaperSides(papers)) _PaperRow(sides)];
}

class _MatrixRow extends StatelessWidget {
  const _MatrixRow({
    required this.row,
    required this.held,
    required this.everyRole,
    required this.onUpload,
    required this.onAccept,
  });

  final _PaperRow row;
  final List<UserRole> held;
  final Set<UserRole> everyRole;
  final void Function(UserRole role, RoleDocumentSpec spec) onUpload;
  final void Function(UserRole role) onAccept;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final bool approved = row.approved;
    final bool pending = row.pending;
    final UserRole? owner = row.lead.roles.where(held.contains).firstOrNull;
    final bool required = row.sides.any((MatrixPaper s) => s.roles.isNotEmpty);
    final bool twoSides = row.sides.length > 1;
    // A declaration is agreed, never photographed: the row offers «راجع الإقرار
    // ووافق» instead of «ارفع», because there is no file to upload.
    final bool isDeclaration =
        row.lead.kind == DocumentKind.foodSafetyDeclaration;
    return Padding(
      key: ValueKey<String>('documents-matrix-${row.key}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // One affordance per row: the thumbnail carries the state when there
          // is an image, the icon does when there is not. Two marks for one fact
          // read as two different things.
          _PaperThumb(paper: row.lead, approved: approved, pending: pending),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        twoSides
                            ? '${l10n.t(row.lead.kind.labelKey)} — ${l10n.t('docSidesBoth')}'
                            : row.lead.titleOf(l10n),
                        style: AppTextStyles.label14Strong(),
                      ),
                    ),
                    AppSpacing.w8,
                    _Pill(
                      label: l10n.t(required
                          ? 'documentsRequiredPill'
                          : 'documentsOptionalPill'),
                      filled: required,
                    ),
                  ],
                ),
                AppSpacing.h4,
                Text(documentRolesSentence(l10n, row.lead, everyRole),
                    style: AppTextStyles.caption11()),
                if (documentKindHint(l10n, row.lead.kind) case final String hint)
                  Text(hint, style: AppTextStyles.caption11()),
                if (row.group == MatrixGroup.mustUpload && owner != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: KeyedSubtree(
                      key: ValueKey<String>('documents-matrix-upload-${row.key}'),
                      child: GhostButton(
                        label: isDeclaration
                            ? l10n.t('cookDeclarationReview')
                            : l10n.t(row.missingSides.length > 1 || twoSides
                                ? 'documentsUploadBoth'
                                : 'documentsUploadOne'),
                        onPressed: () {
                          if (isDeclaration) {
                            onAccept(owner);
                            return;
                          }
                          for (final MatrixPaper side in row.missingSides) {
                            onUpload(owner, RoleDocumentSpec(side.kind, side.side));
                          }
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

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
      'roles': _names(paper.optionalIn.map((UserRole r) => r.label).toList()),
    });
  }
  final String names = _names(paper.roles.map((UserRole r) => r.label).toList());
  if (paper.roles.length > 1) {
    return l10n.t('docSharedSome', <String, Object?>{'roles': names});
  }
  return l10n.t('docRequiredFor', <String, Object?>{'roles': names});
}

String _names(List<String> values) {
  if (values.isEmpty) return '';
  if (values.length == 1) return values.first;
  return '${values.sublist(0, values.length - 1).join('، ')} و${values.last}';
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

/// A tag that reads as a tag: filled for what is mandatory, outlined for what is
/// not.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.filled});

  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final Color color = filled ? AppColors.primary : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s4),
      decoration: BoxDecoration(
        color: filled ? color.withValues(alpha: 0.14) : Colors.transparent,
        border: Border.all(color: color.withValues(alpha: filled ? 0.0 : 0.4)),
        borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
      ),
      child: Text(label, style: AppTextStyles.caption11Strong(color)),
    );
  }
}

/// «تقدّمك في كل دور»: one row per role, counted per paper — the same unit the
/// strip and the sticky button use, so the three cannot disagree.
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.papers, required this.held, required this.current});

  final List<MatrixPaper> papers;
  final List<UserRole> held;
  final UserRole current;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<RoleProgress> progress = roleProgress(papers, held);
    if (progress.isEmpty) return const SizedBox.shrink();
    return AppCard(
      key: const ValueKey<String>('documents-progress-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.t('documentsProgressTitle'), style: AppTextStyles.label14Strong()),
          AppSpacing.h4,
          Text(l10n.t('documentsProgressHint'), style: AppTextStyles.body13(AppColors.textSecondary)),
          AppSpacing.h12,
          for (final RoleProgress role in progress) ...<Widget>[
            _ProgressRow(
              progress: role,
              current: role.role == current,
              held: held.contains(role.role),
            ),
            AppSpacing.h8,
          ],
        ],
      ),
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.progress,
    required this.current,
    required this.held,
  });

  final RoleProgress progress;
  final bool current;

  /// The card lists every role; the chip row lists the ones he holds. The card
  /// says which is which, so the two do not look like two answers to one
  /// question.
  final bool held;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final RoleProgress p = progress;
    return Row(
      key: ValueKey<String>('documents-progress-${p.role.name}'),
      children: <Widget>[
        Icon(
          held || p.complete ? roleIcon(p.role) : Icons.lock_outline_rounded,
          size: 18,
          color: AppColors.textSecondary,
        ),
        AppSpacing.w8,
        Text(p.role.label, style: AppTextStyles.label14()),
        if (current) ...<Widget>[
          AppSpacing.w4,
          _Pill(label: l10n.t('documentsCurrentRole'), filled: false),
        ] else if (!held && p.complete) ...<Widget>[
          AppSpacing.w4,
          // Every paper he needs is already approved: this is a role he can have
          // today, and a lock would read as one he cannot.
          _Pill(label: l10n.t('documentsReadyToActivate'), filled: true),
        ] else if (!held) ...<Widget>[
          AppSpacing.w4,
          _Pill(label: l10n.t('documentsLockedRole'), filled: false),
        ],
        AppSpacing.w8,
        // Words, from the same counts the strip prints: «2 معتمد · 0 ناقص».
        // It was a bar with `approved+pending/total` beside it, and the two could
        // read differently — a full green bar above «0/2» is the same defect as
        // two counts on one page, one row down.
        //
        // `Expanded`, not a `Spacer` and a fixed text: at 360 wide the row
        // overflowed by 19 pixels and the striped overflow banner landed in the
        // golden. The words take what is left and wrap.
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              if (p.complete)
                Icon(Icons.check_circle_rounded, size: 18, color: AppColors.accent),
              if (p.complete) AppSpacing.w4,
              Flexible(
                child: Text(
                  // One sentence per role, in the unit the role card below
                  // counts: sides. It used to say «4 معتمد» over a card that
                  // said «6 من 10 معتمدة», and hide the papers under review
                  // behind neither number.
                  p.asksForNothing
                      ? l10n.t('documentsNoRequiredPapers')
                      : <String>[
                          '${p.approved} ${l10n.t('documentsGroupApproved')}',
                          if (p.pending > 0)
                            '${p.pending} ${l10n.t('documentsGroupPending')}',
                          owedText(l10n, p.uploads, p.agreements),
                        ].join(' · '),
                  style: AppTextStyles.caption11Strong(),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// «ابدأ من هنا»: the paper that opens the most roles he does not hold. Picked
/// from the matrix, never written by hand, and absent when nothing opens a new
/// role.
class _StartHereCard extends StatelessWidget {
  const _StartHereCard({
    required this.sides,
    required this.papers,
    required this.held,
    required this.onUpload,
    required this.onAccept,
  });

  /// Both sides of the paper: the card offers the whole paper, not half of it.
  final List<MatrixPaper> sides;

  /// The whole matrix, so the card can tell «يفتح تاجر» only when the role is
  /// one paper away from done — a commercial register on its own opens nothing.
  final List<MatrixPaper> papers;
  final List<UserRole> held;
  final void Function(UserRole role, RoleDocumentSpec spec) onUpload;

  /// The paper that opens the most roles can be the declaration — it opens the
  /// cook role like the ID does — and a card that says «ارفع» over it is the
  /// same wrong word in a second place.
  final void Function(UserRole role) onAccept;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final MatrixPaper paper = sides.first;
    final List<UserRole> opens = rolesOpenedBy(paper, held);
    final String names = opens.map((UserRole r) => r.label).join(' و');
    // «يفتح تاجر في نفس الوقت» was printed over a paper that opens nothing on
    // its own: the shop still owed its tax card. The promise is made only when
    // this paper is the last thing the role is waiting for; otherwise the card
    // says what the paper is for, and promises nothing.
    final List<UserRole> completes = rolesCompletedBy(papers, sides, held);
    // Handed in for the role that needs it. The card used to upload under a
    // role he already holds — a commercial register went onto the captain's file
    // because the captain held it and the shop did not.
    final UserRole? owner = paper.roles.where(held.contains).firstOrNull ??
        (paper.roles.isEmpty ? null : paper.roles.first);
    final List<MatrixPaper> missing = sides
        .where((MatrixPaper s) =>
            s.status == DocumentStatus.missing || s.status == DocumentStatus.rejected)
        .toList();
    return AppCard(
      key: const ValueKey<String>('documents-start-here'),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.t('documentsStartHere'), style: AppTextStyles.caption11()),
                AppSpacing.h4,
                Text(
                  sides.length > 1
                      ? '${l10n.t(paper.kind.labelKey)} — ${l10n.t('docSidesBoth')}'
                      : paper.titleOf(l10n),
                  style: AppTextStyles.label14Strong(),
                ),
                AppSpacing.h4,
                Text(
                    completes.isEmpty
                        ? l10n.t('docRequiredFor', <String, Object?>{'roles': names})
                        : l10n.t('documentsStartHereOpens', <String, Object?>{
                            'roles':
                                completes.map((UserRole r) => r.label).join(' و'),
                          }),
                    style: AppTextStyles.caption11()),
              ],
            ),
          ),
          if (owner != null)
            GhostButton(
              label: paper.kind == DocumentKind.foodSafetyDeclaration
                  ? l10n.t('cookDeclarationReview')
                  : l10n.t('documentsUploadAction'),
              onPressed: () {
                if (paper.kind == DocumentKind.foodSafetyDeclaration) {
                  onAccept(owner);
                  return;
                }
                for (final MatrixPaper side in missing.isEmpty ? sides : missing) {
                  onUpload(owner, RoleDocumentSpec(side.kind, side.side));
                }
              },
            ),
        ],
      ),
    );
  }
}

/// The uploaded paper itself, small: a tick says a paper exists, a thumbnail
/// shows him his own.
class _PaperThumb extends StatelessWidget {
  const _PaperThumb({required this.paper, required this.approved, required this.pending});

  final MatrixPaper paper;
  final bool approved;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final String? url = paper.fileUrl;
    final bool hasImage = url != null && url.trim().isNotEmpty;
    return SizedBox(
      width: AppSpacing.s32,
      height: AppSpacing.s32,
      child: Stack(
        children: <Widget>[
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(AppRadius.sm)),
            child: Container(
              width: AppSpacing.s32,
              height: AppSpacing.s32,
              color: AppColors.background,
              child: hasImage
                  ? (url.startsWith('assets/')
                      // The demo carries bundled images so the screen can be seen
                      // with the papers in it without a network.
                      ? Image.asset(url, fit: BoxFit.cover)
                      : Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                              Icon(Icons.image_outlined, size: 18, color: AppColors.textSecondary),
                        ))
                  : Icon(
                      approved
                          ? Icons.check_circle_rounded
                          : pending
                              ? Icons.schedule_rounded
                              : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: approved ? AppColors.accent : AppColors.textSecondary,
                    ),
            ),
          ),
          if (pending && hasImage)
            PositionedDirectional(
              bottom: 0,
              end: 0,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.s2),
                decoration: BoxDecoration(
                  color: AppColors.warning,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.schedule_rounded, size: AppSpacing.s10, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }
}

/// The role selector: one chip per role the account holds, plus «فعّل دور جديد».
class _RoleChips extends StatelessWidget {
  const _RoleChips({
    required this.held,
    required this.states,
    required this.selected,
    required this.onSelected,
    required this.onNewRole,
    required this.activating,
  });

  final List<UserRole> held;
  final Map<UserRole, RoleActivationState> states;
  final UserRole selected;
  final ValueChanged<UserRole> onSelected;
  final VoidCallback onNewRole;
  final bool activating;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    // Roles first, one add control at the end, and the row scrolls: the roles he
    // holds are what the row is for, and a wrapped «+» beside a labelled button
    // read as two controls doing one job.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final UserRole role in held) ...<Widget>[
            ChoiceChip(
              key: ValueKey<String>('documents-role-${role.name}'),
              avatar: Icon(roleIcon(role), size: 18),
              label: Text(role.label),
              selected: !activating && selected == role,
              onSelected: (_) => onSelected(role),
            ),
            AppSpacing.w8,
          ],
          if (activating && !held.contains(selected)) ...<Widget>[
            ChoiceChip(
              key: ValueKey<String>('documents-role-${selected.name}'),
              avatar: Icon(roleIcon(selected), size: 18),
              label: Text(selected.label),
              selected: true,
              onSelected: (_) {},
            ),
            AppSpacing.w8,
          ],
          Tooltip(
            message: l10n.t('activateNewRole'),
            child: ActionChip(
              key: const ValueKey<String>('documents-new-role'),
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const SizedBox.shrink(),
              onPressed: onNewRole,
            ),
          ),
        ],
      ),
    );
  }
}

/// One role's documents, in the order the question is asked: what is required
/// and not done yet, then what is optional.
class _RoleDocuments extends StatelessWidget {
  const _RoleDocuments({
    super.key,
    required this.role,
    required this.state,
    required this.loading,
    required this.activating,
    required this.uploading,
    required this.matrix,
    required this.onUpload,
    required this.onAccept,
    required this.onOpen,
    required this.onRegister,
    required this.onRetry,
  });

  final UserRole role;
  final RoleActivationState? state;
  final bool loading;
  final bool activating;
  final Map<String, bool> uploading;

  /// The whole matrix, so each of this role's papers can say who else asks for
  /// it. Read, never re-derived here.
  final List<MatrixPaper> matrix;
  final void Function(RoleDocumentSpec) onUpload;
  final VoidCallback onAccept;
  final VoidCallback? onOpen;
  final VoidCallback onRegister;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final RoleActivationState? current = state;
    final List<RoleDocumentSpec> known = roleDocumentSpecs(role);
    // The database can require papers the constant map does not know: a captain's
    // vehicle class adds a commercial licence, a licence grade and a police
    // record. Those rows were read and then dropped against the map, so a heavy
    // captain was told his documents were pending and shown a list that did not
    // include the ones missing. What the database requires is the list; the map
    // is the offline fallback.
    //
    // Deduplicated by (kind, side), which is the part that was missing: the
    // database returns a row per vehicle class, so a captain with four classes
    // had four identical «رخصة القيادة» rows — and the union turned a hidden
    // requirement into a list nobody could read. One paper is one upload,
    // however many classes owe it.
    final List<RoleDocumentSpec> specs = <RoleDocumentSpec>[];
    final Set<String> seen = <String>{};
    //
    // The database's rows come first, with the `required` the panel set: a row
    // that says optional must not be listed as mandatory because the constant
    // map still says otherwise. The map only fills in papers no row mentions.
    for (final RoleDocumentSpec spec in <RoleDocumentSpec>[
      if (current != null)
        for (final RoleRequiredDoc doc in current.docs)
          RoleDocumentSpec(doc.kind, doc.side, required: doc.required),
      ...known,
    ]) {
      if (seen.add(spec.key)) specs.add(spec);
    }

    // The two lists this screen exists for. An approved document is done: it is
    // never asked for again, and while activating it is not shown at all,
    // because it is not something the role still needs.
    final List<RoleDocumentSpec> required = <RoleDocumentSpec>[
      for (final RoleDocumentSpec spec in specs)
        if (spec.required &&
            !(activating &&
                _statusOf(current, spec) == DocumentStatus.approved))
          spec,
    ];
    final List<RoleDocumentSpec> optional = <RoleDocumentSpec>[
      for (final RoleDocumentSpec spec in specs)
        if (!spec.required &&
            !(activating &&
                _statusOf(current, spec) == DocumentStatus.approved))
          spec,
    ];
    // The ones already done, shown read-only while activating so "counted once"
    // is something he can see rather than something the screen promises.
    final List<RoleDocumentSpec> counted = <RoleDocumentSpec>[
      if (activating)
        for (final RoleDocumentSpec spec in specs)
          if (_statusOf(current, spec) == DocumentStatus.approved) spec,
    ];

    return Column(
      key: ValueKey<String>('documents-role-card-${role.apiValue}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(roleIcon(role), color: AppColors.primary),
            AppSpacing.w8,
            Expanded(child: Text(role.label, style: AppTextStyles.h3())),
            if (current != null)
              StatusBadge(
                  label: _stageLabel(l10n, current),
                  color: _stageColor(current)),
          ],
        ),
        if (current != null) ...<Widget>[
          AppSpacing.h8,
          Text(
            // Counted from the list this card draws, not from the rows the
            // server sent: the table carries one row per vehicle class, so a
            // captain on four classes read «24 من 32» above eight papers.
            l10n.t('documentsProgress', <String, Object?>{
              'approved': specs
                  .where((RoleDocumentSpec spec) =>
                      _statusOf(current, spec) == DocumentStatus.approved)
                  .length,
              'total': specs.length,
            }),
            style: AppTextStyles.caption11(),
          ),
        ],
        if (loading && current == null) ...<Widget>[
          AppSpacing.h24,
          const Center(
              child: SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2))),
        ],
        if (current?.stage == RoleActivationStage.suspended) ...<Widget>[
          AppSpacing.h12,
          _Notice(
            key: const ValueKey<String>('documents-suspended'),
            color: AppColors.danger,
            icon: Icons.block_rounded,
            text: l10n.t('documentsSuspended'),
          ),
        ],
        if (current?.rejectedDocs.isNotEmpty ?? false) ...<Widget>[
          AppSpacing.h12,
          _Notice(
            key: const ValueKey<String>('documents-rejected'),
            color: AppColors.danger,
            icon: Icons.error_outline_rounded,
            text: l10n.t('documentsRejected', <String, Object?>{
              'docs': current!.rejectedDocs
                  .map((RoleRequiredDoc d) => d.labelOf(l10n))
                  .join('، '),
            }),
          ),
        ],
        AppSpacing.h16,
        _SectionTitle(l10n.t('documentsRequiredSection')),
        for (final RoleDocumentSpec spec in required)
          _DocumentRow(
            role: role,
            spec: spec,
            doc: current?.find(spec.kind, spec.side),
            busy: uploading['${role.apiValue}:${spec.key}'] ?? false,
            onUpload: () => onUpload(spec),
            onAccept: onAccept,
            sentence: _sentenceFor(l10n, spec),
            hint: documentKindHint(l10n, spec.kind),
          ),
        if (required.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
            // A role that asks for nothing is not a role he has finished: «كل
            // المطلوب معتمد» over an empty list told a rider he had passed a
            // test nobody set him.
            child: Text(
                l10n.t(specs.any((RoleDocumentSpec s) => s.required)
                    ? 'documentsRequiredDone'
                    : 'documentsNoRequiredPapers'),
                style: AppTextStyles.body13(specs.any((RoleDocumentSpec s) => s.required)
                    ? AppColors.accent
                    : AppColors.textSecondary)),
          ),
        if (optional.isNotEmpty) ...<Widget>[
          AppSpacing.h16,
          _SectionTitle(l10n.t('documentsOptionalSection')),
          for (final RoleDocumentSpec spec in optional)
            _DocumentRow(
              role: role,
              spec: spec,
              doc: current?.find(spec.kind, spec.side),
              busy: uploading['${role.apiValue}:${spec.key}'] ?? false,
              onUpload: () => onUpload(spec),
              onAccept: onAccept,
              sentence: _sentenceFor(l10n, spec),
              hint: documentKindHint(l10n, spec.kind),
            ),
        ],
        // While activating a role, an approved document is not something to do
        // — but hiding it would hide the promise the screen makes: a document
        // approved once is counted here, not asked for again. It is listed
        // read-only, with the role it was approved under.
        if (activating && counted.isNotEmpty) ...<Widget>[
          AppSpacing.h16,
          _SectionTitle(l10n.t('documentsAlreadyCounted')),
          for (final RoleDocumentSpec spec in counted)
            _DocumentRow(
              role: role,
              spec: spec,
              doc: current?.find(spec.kind, spec.side),
              busy: false,
              onUpload: () => onUpload(spec),
              onAccept: onAccept,
              sentence: _sentenceFor(l10n, spec),
              hint: documentKindHint(l10n, spec.kind),
            ),
        ],
        AppSpacing.h20,
        if (activating)
          AppButton(
            key: ValueKey<String>('documents-register-${role.apiValue}'),
            label: l10n.t('documentsContinueRegistration'),
            icon: Icons.arrow_back_rounded,
            onPressed: onRegister,
          )
        else if (current?.stage == RoleActivationStage.approved &&
            role != UserRole.admin)
          AppButton(
            key: ValueKey<String>('role-open-${role.apiValue}'),
            label: l10n
                .t('documentsOpenRole', <String, Object?>{'role': role.label}),
            icon: Icons.arrow_back_rounded,
            onPressed: onOpen,
          )
        else if (current?.stage == RoleActivationStage.underReview)
          Text(l10n.t('documentsUnderReview'),
              style: AppTextStyles.body13(AppColors.textSecondary))
        else
          OutlinedButton.icon(
            key: ValueKey<String>('role-refresh-${role.apiValue}'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(l10n.t('documentsRecheck')),
          ),
      ],
    );
  }

  /// Which roles ask for this paper, in his words. Derived from the matrix, so
  /// the sentence cannot outlive the rows the panel edits.
  String? _sentenceFor(AppLocalizations l10n, RoleDocumentSpec spec) {
    final MatrixPaper? paper =
        matrix.where((MatrixPaper p) => p.kind == spec.kind).firstOrNull;
    if (paper == null) return null;
    return documentRolesSentence(
      l10n,
      paper,
      <UserRole>{for (final MatrixPaper p in matrix) ...p.roles},
    );
  }

  DocumentStatus _statusOf(RoleActivationState? state, RoleDocumentSpec spec) =>
      state?.find(spec.kind, spec.side)?.status ?? DocumentStatus.missing;

  String _stageLabel(AppLocalizations l10n, RoleActivationState state) =>
      switch (state.stage) {
        RoleActivationStage.approved => l10n.t('documentsStageApproved'),
        RoleActivationStage.underReview => l10n.t('documentsStageUnderReview'),
        RoleActivationStage.needsUpload => state.rejectedDocs.isNotEmpty
            ? l10n.t('documentsStageRejected')
            : l10n.t('documentsStageNeedsUpload'),
        RoleActivationStage.suspended => l10n.t('documentsStageSuspended'),
      };

  Color _stageColor(RoleActivationState state) => switch (state.stage) {
        RoleActivationStage.approved => AppColors.accent,
        RoleActivationStage.underReview => AppColors.warning,
        RoleActivationStage.needsUpload =>
          state.rejectedDocs.isNotEmpty ? AppColors.danger : AppColors.warning,
        RoleActivationStage.suspended => AppColors.danger,
      };
}

/// One document: what it is, whether it is mandatory, where it stands, and the
/// one action that is possible in that state.
class _DocumentRow extends StatelessWidget {
  const _DocumentRow({
    required this.role,
    required this.spec,
    required this.doc,
    required this.busy,
    required this.onUpload,
    required this.onAccept,
    this.sentence,
    this.hint,
  });

  final UserRole role;
  final RoleDocumentSpec spec;
  final RoleRequiredDoc? doc;
  final bool busy;
  final VoidCallback onUpload;
  final VoidCallback onAccept;

  /// Which roles ask for this paper — «مشترك في كل الأدوار», «مطلوب لدور كابتن
  /// بس». He asked to see, beside each paper, who needs it; the sentence lived
  /// only in the matrix section, so his own papers never carried it.
  final String? sentence;

  /// A line for a paper whose name alone does not say what to bring.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final DocumentStatus status = doc?.status ?? DocumentStatus.missing;
    final Color color = switch (status) {
      DocumentStatus.approved => AppColors.accent,
      DocumentStatus.pending => AppColors.warning,
      DocumentStatus.rejected => AppColors.danger,
      DocumentStatus.missing => AppColors.textSecondary,
    };
    // An approved or a pending document is not re-uploadable: the first is
    // done, and the second is in the reviewer's hands.
    final bool locked =
        status == DocumentStatus.approved || status == DocumentStatus.pending;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
      child: Row(
        key: ValueKey<String>('documents-row-${role.apiValue}-${spec.key}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            status == DocumentStatus.approved
                ? Icons.verified_rounded
                : (status == DocumentStatus.rejected
                    ? Icons.error_rounded
                    : Icons.circle_outlined),
            size: 18,
            color: color,
          ),
          AppSpacing.w8,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                        child: Text(spec.titleOf(context.l10n), style: AppTextStyles.body13())),
                    if (spec.required) ...<Widget>[
                      AppSpacing.w4,
                      _Tag(
                        key: ValueKey<String>(
                            'documents-mandatory-${role.apiValue}-${spec.key}'),
                        text: l10n.t('documentMandatory'),
                        color: AppColors.primary,
                      ),
                    ],
                  ],
                ),
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.s2),
                    child: Text(hint!, style: AppTextStyles.caption11()),
                  ),
                if (sentence != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.s2),
                    child: Text(sentence!,
                        style: AppTextStyles.caption11(AppColors.textSecondary)),
                  ),
                if (status != DocumentStatus.missing)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(context.l10n.t(status.labelKey),
                        style: AppTextStyles.caption11(color)),
                  ),
                // The whole point of one documents tab: a shared document was
                // approved once, under another role, and this role counts it
                // without asking for it again.
                if (doc?.fromRole != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      l10n.t('documentsCountedFrom', <String, Object?>{
                        'role': UserRole.values
                            .firstWhere(
                                (UserRole r) => r.apiValue == doc!.fromRole,
                                orElse: () => role)
                            .label,
                      }),
                      style: AppTextStyles.caption11(AppColors.accent),
                    ),
                  ),
                if (doc?.rejectReason != null && doc!.rejectReason!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      l10n.t('documentsRejectReason',
                          <String, Object?>{'reason': doc!.rejectReason!}),
                      style: AppTextStyles.caption11(AppColors.danger),
                    ),
                  ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2))
          else if (!locked)
            Flexible(
              child: TextButton(
                key: ValueKey<String>(
                    'role-upload-${role.apiValue}:${spec.key}'),
                onPressed: spec.kind == DocumentKind.foodSafetyDeclaration
                    ? onAccept
                    : onUpload,
                // Named, not «رفع». Four buttons all reading «رفع» is the same
                // confusion for a sighted user and for a screen reader, which
                // read «رفع, رفع, رفع, رفع».
                child: Text(
                  spec.kind == DocumentKind.foodSafetyDeclaration
                      ? l10n.t('cookDeclarationReview')
                      : (status == DocumentStatus.rejected
                          ? l10n.t('documentsReuploadNamed',
                              <String, Object?>{
                                'document': spec.titleOf(context.l10n)
                              })
                          : l10n.t('documentsUploadNamed',
                              <String, Object?>{
                                'document': spec.titleOf(context.l10n)
                              })),
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  softWrap: true,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: AppTextStyles.caption11(color)),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s4),
      child: Text(text,
          style: AppTextStyles.body13Strong(AppColors.textSecondary)),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(
      {super.key, required this.color, required this.icon, required this.text});

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: color.withValues(alpha: 0.08),
      borderColor: color.withValues(alpha: 0.35),
      child: Row(
        children: <Widget>[
          Icon(icon, color: color, size: 20),
          AppSpacing.w8,
          Expanded(child: Text(text, style: AppTextStyles.body13())),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.danger.withValues(alpha: 0.08),
      borderColor: AppColors.danger.withValues(alpha: 0.35),
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline_rounded, color: AppColors.danger),
          AppSpacing.w8,
          Expanded(child: Text(message, style: AppTextStyles.body13())),
          TextButton(onPressed: onRetry, child: Text(context.l10n.t('retry'))),
        ],
      ),
    );
  }
}

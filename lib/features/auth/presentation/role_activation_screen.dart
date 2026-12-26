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
import 'documents_grouped_view.dart';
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
  bool _opening = false;
  final ImagePicker _picker = ImagePicker();

  final Map<UserRole, RoleActivationState> _states =
      <UserRole, RoleActivationState>{};
  final Map<UserRole, String> _errors = <UserRole, String>{};
  final Map<UserRole, bool> _roleLoading = <UserRole, bool>{};
  final Map<String, bool> _uploading = <String, bool>{};

  /// The role this screen is about. Set from the route when it comes from the
  /// sheet, otherwise the role the account is acting as.
  UserRole? _subject;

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
    if (mounted) setState(() {});
  }

  /// Chooses the role the screen is about.
  void _choose(UserRole role) {
    setState(() => _subject = role);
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
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppUser? user = ref.watch(currentUserProvider);

    ref.listen<AsyncValue<AppNotification>>(
      notificationCenterProvider,
      (AsyncValue<AppNotification>? previous, AsyncValue<AppNotification> next) {
        if (next.hasValue) _loadStates(showSpinner: false);
      },
    );

    final List<MatrixPaper> matrix =
        ref.watch(documentMatrixProvider).valueOrNull ?? const <MatrixPaper>[];

    if (user == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(l10n.t('myDocuments')),
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            key: const ValueKey<String>('documents-back'),
            icon: const Icon(Icons.arrow_forward_rounded),
            onPressed: () => context.pop(),
          ),
        ),
        body: SafeArea(
          child: StateViews.empty(
            icon: Icons.lock_outline_rounded,
            title: l10n.t('documentsSignIn'),
          ),
        ),
      );
    }

    return DocumentsGroupedView(
      user: user,
      held: _held,
      currentRole: user.role,
      matrix: matrix,
      states: _states,
      uploading: _uploading,
      // A role the account does not hold is on the page only while it is being
      // activated, and it carries the door to the rest of that flow.
      subject: _subject != null && !_held.contains(_subject!) ? _subject : null,
      error: _errors[_subject] ?? _errors.values.firstOrNull,
      onBack: () => context.pop(),
      onUpload: _uploadSpec,
      onAccept: _acceptDeclaration,
      onRegister: _register,
      onOpen: _openRole,
      onNewRole: _pickNewRole,
      onRetry: () => _loadStates(),
      onRefresh: () => _loadStates(showSpinner: false),
    );
  }
}

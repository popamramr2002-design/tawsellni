import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../../docs/domain/role_document_specs.dart';
import '../../support/domain/entities/support_models.dart';
import '../../support/presentation/notification_center.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';

/// One activation gate for every role: rider, captain, guardian, artisan and
/// delivery agent share the same states (needs upload / under review /
/// approved / suspended) and the same shared identity documents.
class RoleActivationScreen extends ConsumerStatefulWidget {
  const RoleActivationScreen({super.key});

  @override
  ConsumerState<RoleActivationScreen> createState() =>
      _RoleActivationScreenState();
}

class _RoleActivationScreenState extends ConsumerState<RoleActivationScreen> {
  bool _loading = false;
  bool _opening = false;
  final ImagePicker _picker = ImagePicker();
  final Map<UserRole, RoleActivationState> _states =
      <UserRole, RoleActivationState>{};
  final Map<UserRole, String> _errors = <UserRole, String>{};
  final Map<UserRole, bool> _roleLoading = <UserRole, bool>{};
  final Map<String, bool> _uploading = <String, bool>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStates(showSpinner: true));
  }

  Future<void> _loadStates({bool showSpinner = true}) async {
    final AppUser? user = ref.read(currentUserProvider);
    if (user == null) return;
    final List<UserRole> roles = user.roles.isEmpty ? <UserRole>[user.role] : user.roles;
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

  Future<void> _continue() async {
    final AppUser? user = ref.read(currentUserProvider);
    if (user == null) return;
    final List<UserRole> roles = user.roles.isEmpty ? <UserRole>[user.role] : user.roles;
    final List<UserRole> approved = roles
        .where((UserRole r) => _states[r]?.stage == RoleActivationStage.approved)
        .toList();
    if (approved.isNotEmpty) {
      final UserRole target = approved.contains(user.role) ? user.role : approved.first;
      await _openRole(user, target);
      return;
    }
    final RoleActivationStage? stage = _states[user.role]?.stage;
    if (stage == RoleActivationStage.underReview) {
      showAppSnack(context, 'مستنداتك قيد المراجعة. سيتم فتح الدور بعد الاعتماد.');
      return;
    }
    if (stage == RoleActivationStage.suspended) {
      showAppSnack(context, 'هذا الدور محظور حاليًا. تواصل مع الدعم.', error: true);
      return;
    }
    setState(() => _loading = true);
    try {
      if (user.role == UserRole.captain) {
        context.go(AppRoutes.captainRegistration);
      } else if (user.role == UserRole.rider) {
        context.go('${AppRoutes.riderRegistration}?signup=1');
      } else {
        context.go(_landingFor(user.role));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _landingFor(UserRole role) => switch (role) {
        UserRole.rider => AppRoutes.home,
        UserRole.captain => AppRoutes.captainHome,
        UserRole.artisan => AppRoutes.handyman,
        UserRole.guardian => AppRoutes.school,
        UserRole.deliveryAgent => AppRoutes.deliveryAgent,
        UserRole.cook => AppRoutes.cook,
        UserRole.admin => AppRoutes.adminDashboard,
      };

  Future<void> _openRole(AppUser user, UserRole role) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      if (user.role != role) {
        try {
          await ref.read(authControllerProvider.notifier).switchActiveRole(role);
        } catch (error) {
          final String raw = error.toString();
          if (raw.contains('role_not_held') || raw.contains('role_not_approved')) {
            await ref.read(documentsRepositoryProvider).requestRoleActivation(role);
            await ref.read(authControllerProvider.notifier).switchActiveRole(role);
          } else {
            rethrow;
          }
        }
      }
      if (mounted) context.go(_landingFor(role));
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _uploadSpec(AppUser user, UserRole role, RoleDocumentSpec spec) async {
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
      final path = await ref.read(documentsRepositoryProvider).uploadDocument(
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
      if (mounted) showAppSnack(context, 'تم رفع ${spec.title} — قيد المراجعة');
      await _loadStates(showSpinner: false);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _uploading.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppUser? user = ref.watch(authControllerProvider).valueOrNull;
    final List<UserRole> roles = user?.roles ?? <UserRole>[UserRole.rider];

    ref.listen<AsyncValue<AppNotification>>(
      notificationCenterProvider,
      (AsyncValue<AppNotification>? previous, AsyncValue<AppNotification> next) {
        if (next.hasValue) _loadStates(showSpinner: false);
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('تفعيل الأدوار'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _loadStates(showSpinner: false),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        'أنت الآن تملك ${roles.length} دور${roles.length > 1 ? 'اً' : ''}.',
                        style: theme.textTheme.headlineSmall,
                      ),
                      AppSpacing.h8,
                      Text(
                        'كل دور له حالته: يحتاج رفع مستندات، قيد المراجعة، أو معتمد. '
                        'المستندات المشتركة مثل الصورة الشخصية وبطاقة الرقم القومي تُحتسب مرة واحدة لكل الأدوار.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      AppSpacing.h24,
                      for (final UserRole role in roles)
                        _RoleActivationCard(
                          role: role,
                          state: _states[role],
                          loading: _roleLoading[role] ?? _loading,
                          error: _errors[role],
                          uploading: _uploading,
                          onUpload: (RoleDocumentSpec spec) {
                            if (user != null) _uploadSpec(user, role, spec);
                          },
                          onOpen: user == null || _opening ? null : () => _openRole(user, role),
                          onRetry: () => _loadStates(showSpinner: false),
                        ),
                    ],
                  ),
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
                label: 'متابعة',
                loading: _loading || _opening,
                onPressed: _continue,
                icon: Icons.arrow_back_rounded,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoleActivationCard extends StatelessWidget {
  const _RoleActivationCard({
    required this.role,
    required this.state,
    required this.loading,
    required this.error,
    required this.uploading,
    required this.onUpload,
    required this.onOpen,
    required this.onRetry,
  });

  final UserRole role;
  final RoleActivationState? state;
  final bool loading;
  final String? error;
  final Map<String, bool> uploading;
  final void Function(RoleDocumentSpec) onUpload;
  final VoidCallback? onOpen;
  final VoidCallback onRetry;

  IconData get _icon => switch (role) {
        UserRole.rider => Icons.person_rounded,
        UserRole.captain => Icons.two_wheeler_rounded,
        UserRole.artisan => Icons.handyman_rounded,
        UserRole.guardian => Icons.family_restroom_rounded,
        UserRole.deliveryAgent => Icons.delivery_dining_rounded,
        UserRole.cook => Icons.soup_kitchen_rounded,
        UserRole.admin => Icons.admin_panel_settings_rounded,
      };

  String _roleLabel(String? apiValue) {
    if (apiValue == null || apiValue.isEmpty) return '';
    return UserRole.values
        .firstWhere((UserRole r) => r.apiValue == apiValue,
            orElse: () => UserRole.rider)
        .label;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final RoleActivationState? current = state;
    final RoleActivationStage? stage = current?.stage;
    final Color badgeColor = switch (stage) {
      RoleActivationStage.approved => AppColors.accent,
      RoleActivationStage.underReview => AppColors.warning,
      RoleActivationStage.needsUpload => (current?.rejectedDocs.isNotEmpty ?? false)
          ? AppColors.danger
          : AppColors.warning,
      RoleActivationStage.suspended => AppColors.danger,
      null => AppColors.textSecondary,
    };
    final String badgeLabel = switch (stage) {
      RoleActivationStage.approved => 'معتمد',
      RoleActivationStage.underReview => 'قيد المراجعة',
      RoleActivationStage.needsUpload => (current?.rejectedDocs.isNotEmpty ?? false)
          ? 'يوجد مستند مرفوض'
          : 'يحتاج رفع مستندات',
      RoleActivationStage.suspended => 'محظور',
      null => (loading ? 'جارٍ التحقق' : 'غير معروف'),
    };

    final List<RoleDocumentSpec> specs = roleDocumentSpecs(role);
    final bool showDocsList = current != null && stage != RoleActivationStage.suspended;

    return Card(
      key: ValueKey<String>('role-card-${role.apiValue}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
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
                    color: AppColors.primarySoft,
                    borderRadius: AppRadius.smAll,
                  ),
                  child: Icon(_icon, color: AppColors.primary),
                ),
                AppSpacing.w12,
                Expanded(
                  child: Text(role.label, style: theme.textTheme.titleMedium),
                ),
                StatusBadge(label: badgeLabel, color: badgeColor),
              ],
            ),
            if (loading && current == null) ...<Widget>[
              AppSpacing.h16,
              const Center(
                child: SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            ],
            if (error != null) ...<Widget>[
              AppSpacing.h12,
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      error!,
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger),
                    ),
                  ),
                  TextButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
                ],
              ),
            ],
            if (stage == RoleActivationStage.suspended) ...<Widget>[
              AppSpacing.h12,
              Text(
                'تم إيقاف هذا الدور من الإدارة. تواصل مع الدعم لمعرفة السبب.',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger),
              ),
            ],
            if (stage == RoleActivationStage.approved) ...<Widget>[
              AppSpacing.h12,
              AppCard(
                key: ValueKey<String>('role-approved-${role.apiValue}'),
                color: AppColors.accent.withValues(alpha: 0.10),
                borderColor: AppColors.accent.withValues(alpha: 0.35),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.verified_rounded, color: AppColors.accent),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(
                        'تم اعتماد مستنداتك وفتح دور ${role.label}.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              if (role != UserRole.admin) ...<Widget>[
                AppSpacing.h12,
                AppButton(
                  key: ValueKey<String>('role-open-${role.apiValue}'),
                  label: 'فتح شاشة ${role.label}',
                  icon: Icons.arrow_back_rounded,
                  onPressed: onOpen,
                ),
              ],
            ],
            if (stage == RoleActivationStage.underReview && current != null) ...<Widget>[
              AppSpacing.h12,
              AppCard(
                key: ValueKey<String>('role-under-review-${role.apiValue}'),
                color: AppColors.warning.withValues(alpha: 0.10),
                borderColor: AppColors.warning.withValues(alpha: 0.35),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.hourglass_top_rounded, color: AppColors.warning),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(
                        'مستنداتك قيد المراجعة (${current.approvedCount} من ${current.docs.length} معتمدة). '
                        'لا يمكن إعادة الرفع حتى تنتهي المراجعة، وسيتم فتح الدور تلقائيًا بعد اعتمادها بالكامل.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (stage == RoleActivationStage.needsUpload && current != null) ...<Widget>[
              AppSpacing.h12,
              if (current.rejectedDocs.isNotEmpty)
                AppCard(
                  key: ValueKey<String>('role-rejected-${role.apiValue}'),
                  color: AppColors.danger.withValues(alpha: 0.08),
                  borderColor: AppColors.danger.withValues(alpha: 0.35),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.error_outline_rounded, color: AppColors.danger),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          'مستندات مرفوضة: ${current.rejectedDocs.map((RoleRequiredDoc d) => d.label).join('، ')}. '
                          'أعد رفعها للمراجعة.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Text(
                  'ارفع المستندات المطلوبة أدناه لبدء المراجعة.',
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
                ),
            ],
            if (showDocsList) ...<Widget>[
              AppSpacing.h12,
              for (final RoleDocumentSpec spec in specs)
                _specRow(context, theme, current, spec),
              if (stage == RoleActivationStage.underReview || current.hasMissingOrRejected) ...<Widget>[
                AppSpacing.h8,
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: ValueKey<String>('role-refresh-${role.apiValue}'),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('إعادة التحقق'),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _specRow(
    BuildContext context,
    ThemeData theme,
    RoleActivationState current,
    RoleDocumentSpec spec,
  ) {
    final String key = '${role.apiValue}:${spec.key}';
    final bool busy = uploading[key] ?? false;
    final RoleRequiredDoc? doc = current.find(spec.kind, spec.side);
    final DocumentStatus status = doc?.status ?? DocumentStatus.missing;
    final bool locked = spec.required &&
        (status == DocumentStatus.pending || status == DocumentStatus.approved);
    final Color color = switch (status) {
      DocumentStatus.approved => AppColors.accent,
      DocumentStatus.pending => AppColors.warning,
      DocumentStatus.rejected => AppColors.danger,
      DocumentStatus.missing => AppColors.textSecondary,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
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
                    Text(
                      spec.title,
                      style: theme.textTheme.bodySmall,
                    ),
                    if (!spec.required)
                      Text(
                        'اختياري',
                        style: theme.textTheme.labelSmall?.copyWith(fontSize: 12),
                      ),
                    if (spec.required && status != DocumentStatus.missing)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          status.label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 12,
                            color: color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (doc?.fromRole != null)
                      Text(
                        'مستوفى من دور ${_roleLabel(doc!.fromRole)} — لا يُطلب مرة أخرى',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 12,
                          color: AppColors.accent,
                        ),
                      ),
                    if (doc?.rejectReason != null && doc!.rejectReason!.isNotEmpty)
                      Text(
                        'سبب الرفض: ${doc.rejectReason}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 12,
                          color: AppColors.danger,
                        ),
                      ),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (!locked)
                SizedBox(
                  width: 108,
                  child: OutlinedButton.icon(
                    key: ValueKey<String>('role-upload-$key'),
                    onPressed: () => onUpload(spec),
                    icon: const Icon(Icons.upload_file_rounded, size: 16),
                    label: Text(status == DocumentStatus.rejected ? 'إعادة رفع' : 'رفع'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

import 'dart:io' as io;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/network/supabase_providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';

class _RoleDocumentSpec {
  final DocumentKind kind;
  final DocumentSide side;
  _RoleDocumentSpec(this.kind, this.side);
}

final Map<UserRole, List<_RoleDocumentSpec>> _roleDocSpecs = {
  UserRole.rider: <_RoleDocumentSpec>[
    _RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
  ],
  UserRole.captain: <_RoleDocumentSpec>[
    _RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    _RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.front),
    _RoleDocumentSpec(DocumentKind.vehicleLicense, DocumentSide.front),
    _RoleDocumentSpec(DocumentKind.vehiclePhoto, DocumentSide.single),
  ],
  UserRole.artisan: <_RoleDocumentSpec>[
    _RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    _RoleDocumentSpec(DocumentKind.policeRecord, DocumentSide.single),
  ],
  UserRole.guardian: <_RoleDocumentSpec>[
    _RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
  ],
  UserRole.deliveryAgent: <_RoleDocumentSpec>[
    _RoleDocumentSpec(DocumentKind.selfie, DocumentSide.single),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.front),
    _RoleDocumentSpec(DocumentKind.nationalId, DocumentSide.back),
    _RoleDocumentSpec(DocumentKind.drivingLicense, DocumentSide.front),
  ],
  UserRole.admin: <_RoleDocumentSpec>[],
};

extension _RoleDocumentSpecX on _RoleDocumentSpec {
  String get label => kind.label;
}

class RoleActivationScreen extends ConsumerStatefulWidget {
  const RoleActivationScreen({super.key});

  @override
  ConsumerState<RoleActivationScreen> createState() =>
      _RoleActivationScreenState();
}

class _RoleActivationScreenState extends ConsumerState<RoleActivationScreen> {
  bool _loading = false;
  final ImagePicker _picker = ImagePicker();
  final Map<String, bool> _uploaded = <String, bool>{};
  final Map<String, bool> _uploading = <String, bool>{};

  Future<void> _continue() async {
    setState(() => _loading = true);
    try {
      final AppUser? user = ref.read(authControllerProvider).valueOrNull;
      if (user == null) return;
      if (user.isCaptain) {
        context.go(AppRoutes.captainRegistration);
      } else {
        context.go('${AppRoutes.riderRegistration}?signup=1');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _uploadSpec(
    AppUser user,
    UserRole role,
    _RoleDocumentSpec spec,
  ) async {
    final String key = '${role.apiValue}:${spec.kind.apiValue}:${spec.side.name}';
    setState(() => _uploading[key] = true);
    try {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 70,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (picked == null) return;
      final io.File file = io.File(picked.path);

      final sb.SupabaseClient? clientOrNull = ref.read(supabaseClientProvider);
      if (clientOrNull == null) {
        if (mounted) showAppSnack(context, 'لا يوجد اتصال.', error: true);
        return;
      }
      final sb.SupabaseClient client = clientOrNull;

      final bytes = await file.readAsBytes();
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        if (mounted) {
          showAppSnack(context, 'حجم الصورة أكبر من 5 ميجابايت.', error: true);
        }
        return;
      }

      final String ext = picked.path.split('.').last.toLowerCase();
      final String mime = ext == 'png'
          ? 'image/png'
          : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
      final String path =
          '${user.id}/${spec.kind.apiValue}-${spec.side.name}-${DateTime.now().millisecondsSinceEpoch}.$ext';

      await client.storage.from('documents').uploadBinary(
            path,
            bytes,
            fileOptions: sb.FileOptions(contentType: mime, upsert: true),
          );

      await client.from('documents').upsert(<String, dynamic>{
        'user_id': user.id,
        'role': role.apiValue,
        'type': spec.kind.apiValue,
        'side': spec.side.name,
        'file_url': path,
        'status': 'pending',
      }, onConflict: 'user_id,role,type,side');

      if (mounted) {
        setState(() => _uploaded[key] = true);
        showAppSnack(context, 'تم رفع ${spec.label} بنجاح.');
      }
    } catch (error) {
      if (mounted) {
        showAppSnack(context, 'تعذّر رفع الصورة. تحقّق من الاتصال.', error: true);
      }
    } finally {
      if (mounted) setState(() => _uploading[key] = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppUser? user = ref.watch(authControllerProvider).valueOrNull;
    final List<UserRole> roles = user?.roles ?? <UserRole>[UserRole.rider];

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
              child: SingleChildScrollView(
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
                      'لتفعيل كل دور، أرفع الوثائق المطلوبة. ستراجع الإدارة طلبك وتفعّل الدور.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    AppSpacing.h24,
                    for (final UserRole role in roles)
                      _RoleActivationCard(
                        role: role,
                        user: user,
                        uploaded: _uploaded,
                        uploading: _uploading,
                        onUpload: (_RoleDocumentSpec spec) {
                          if (user != null) _uploadSpec(user, role, spec);
                        },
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
                label: 'متابعة',
                loading: _loading,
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
    required this.user,
    required this.uploaded,
    required this.uploading,
    required this.onUpload,
  });

  final UserRole role;
  final AppUser? user;
  final Map<String, bool> uploaded;
  final Map<String, bool> uploading;
  final void Function(_RoleDocumentSpec) onUpload;

  IconData get _icon => switch (role) {
        UserRole.rider => Icons.person_rounded,
        UserRole.captain => Icons.two_wheeler_rounded,
        UserRole.artisan => Icons.handyman_rounded,
        UserRole.guardian => Icons.family_restroom_rounded,
        UserRole.deliveryAgent => Icons.delivery_dining_rounded,
        UserRole.admin => Icons.admin_panel_settings_rounded,
      };

  List<_RoleDocumentSpec> get _requiredSpecs =>
      _roleDocSpecs[role] ?? <_RoleDocumentSpec>[];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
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
                  child: Text(
                    role.label,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.15),
                    borderRadius: AppRadius.smAll,
                  ),
                  child: Text(
                    'قيد الاعتماد',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            AppSpacing.h12,
            Text(
              'الوثائق المطلوبة:',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            AppSpacing.h8,
            for (final _RoleDocumentSpec spec in _requiredSpecs)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: <Widget>[
                    Builder(
                      builder: (BuildContext context) {
                        final String key =
                            '${role.apiValue}:${spec.kind.apiValue}:${spec.side.name}';
                        final bool done = uploaded[key] ?? false;
                        return Icon(
                          done
                              ? Icons.check_circle_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 16,
                          color: done ? AppColors.accent : AppColors.textSecondary,
                        );
                      },
                    ),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(
                        spec.label,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    Builder(
                      builder: (BuildContext context) {
                        final String key =
                            '${role.apiValue}:${spec.kind.apiValue}:${spec.side.name}';
                        final bool done = uploaded[key] ?? false;
                        final bool busy = uploading[key] ?? false;
                        if (busy) {
                          return const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          );
                        }
                        return SizedBox(
                          width: 104,
                          child: OutlinedButton.icon(
                            onPressed: () => onUpload(spec),
                            icon: const Icon(Icons.upload_file_rounded, size: 16),
                            label: Text(done ? 'إعادة رفع' : 'رفع'),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
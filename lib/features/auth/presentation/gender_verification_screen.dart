import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/gender_verification_repository.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';

/// Identity + gender verification: the account holder picks their gender and
/// uploads the national ID (front, back, optional selfie). An admin reviews it
/// in the dashboard (`/verifications`). Opened from the sign-up flow and from
/// «حسابي → توثيق الجنس».
class GenderVerificationScreen extends ConsumerStatefulWidget {
  const GenderVerificationScreen({super.key, this.fromSignup = false});

  final bool fromSignup;

  @override
  ConsumerState<GenderVerificationScreen> createState() => _GenderVerificationScreenState();
}

class _GenderVerificationScreenState extends ConsumerState<GenderVerificationScreen> {
  final ImagePicker _picker = ImagePicker();
  String? _gender;
  XFile? _front;
  XFile? _back;
  XFile? _selfie;
  GenderVerification _existing = const GenderVerification();
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final AppUser? user = ref.read(currentUserProvider);
    _gender = user?.gender;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final GenderVerification current = await ref.read(genderVerificationRepositoryProvider).mine();
      if (!mounted) return;
      setState(() {
        _existing = current;
        _gender ??= current.declaredGender;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickImage(String kind) async {
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: Text(context.l10n.t('gvCameraTitle')),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: Text(context.l10n.t('gvGalleryTitle')),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
            AppSpacing.h16,
          ],
        ),
      ),
    );
    if (source == null) return;
    final XFile? file = await _picker.pickImage(source: source, imageQuality: 82, maxWidth: 2000);
    if (file == null || !mounted) return;
    setState(() {
      if (kind == 'front') _front = file;
      if (kind == 'back') _back = file;
      if (kind == 'selfie') _selfie = file;
    });
  }

  Future<void> _submit() async {
    final String? gender = _gender;
    if (gender != 'male' && gender != 'female') {
      showAppSnack(context, context.l10n.t('gvChooseGender'), error: true);
      return;
    }
    final String genderValue = gender ?? 'female';
    final bool hasFront =
        _front != null || _existing.isApproved || (_existing.idFrontPath ?? '').isNotEmpty;
    final bool hasBack =
        _back != null || _existing.isApproved || (_existing.idBackPath ?? '').isNotEmpty;
    if (!hasFront) {
      showAppSnack(context, context.l10n.t('gvUploadFront'), error: true);
      return;
    }
    if (!hasBack) {
      showAppSnack(context, context.l10n.t('gvUploadBack'), error: true);
      return;
    }
    // Required since 2026-12-25: the verification this screen is for asks for a
    // face as well, and a request without one is the one that proves least.
    final bool hasSelfie = _selfie != null || (_existing.selfiePath ?? '').isNotEmpty;
    if (!hasSelfie) {
      showAppSnack(context, context.l10n.t('gvUploadSelfie'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final GenderVerificationRepository repo = ref.read(genderVerificationRepositoryProvider);
      String? frontPath;
      if (_front != null) frontPath = await repo.uploadIdImage(file: _front!, side: 'front');
      String? backPath;
      if (_back != null) backPath = await repo.uploadIdImage(file: _back!, side: 'back');
      String? selfiePath;
      if (_selfie != null) selfiePath = await repo.uploadIdImage(file: _selfie!, side: 'selfie');
      await repo.submit(
        gender: genderValue,
        idFrontPath: frontPath ?? _existing.idFrontPath ?? '',
        idBackPath: backPath ?? _existing.idBackPath,
        selfiePath: selfiePath,
      );
      await ref.read(authControllerProvider.notifier).refreshProfile();
      if (!mounted) return;
      showAppSnack(context, context.l10n.t('gvSubmitted'));
      if (widget.fromSignup) {
        context.go(AppRoutes.home);
      } else {
        await _load();
        if (mounted) context.pop();
      }
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _skip() => context.go(AppRoutes.home);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppUser? user = ref.watch(currentUserProvider);
    final bool verified = user?.genderVerified == true || _existing.isApproved;
    final bool pending = !verified && _existing.isPending;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.t('gvScreenTitle')),
        actions: <Widget>[
          if (widget.fromSignup && !verified)
            TextButton(
              key: const ValueKey<String>('gender-skip'),
              onPressed: _busy ? null : _skip,
              child: Text(context.l10n.t('rideScheduleLater')),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.s8,
                    AppSpacing.lg,
                    AppSpacing.lg,
                  ),
                  children: <Widget>[
                    if (widget.fromSignup && !verified) ...<Widget>[
                      Text(
                        context.l10n.t('gvLastStep'),
                        style: theme.textTheme.labelMedium?.copyWith(color: AppColors.accent),
                      ),
                      AppSpacing.h4,
                    ],
                    Text(
                      verified ? context.l10n.t('gvVerified') : context.l10n.t('gvComplete'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    AppSpacing.h8,
                    Text(
                      verified
                          ? context.l10n.t('gvFemaleDriverNote')
                          : context.l10n.t('gvChooseGenderDesc'),
                      style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
                    ),
                    AppSpacing.h16,
                    if (pending)
                      _StatusCard(
                        icon: Icons.hourglass_top_rounded,
                        color: AppColors.warning,
                        text: context.l10n.t('gvPendingNote'),
                      ),
                    if (!verified && _existing.isRejected)
                      _StatusCard(
                        icon: Icons.error_outline_rounded,
                        color: AppColors.danger,
                        text:
                            context.l10n.t('gvRejected', <String, Object?>{'reason': _existing.rejectReason ?? context.l10n.t('gvUnclearPhoto')}),
                      ),
                    AppSpacing.h20,
                    Text(context.l10n.t('gvGenderLabel'), style: theme.textTheme.titleSmall),
                    AppSpacing.h8,
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _GenderOption(
                            key: const ValueKey<String>('gender-male'),
                            label: context.l10n.t('gvMale'),
                            icon: Icons.male_rounded,
                            selected: _gender == 'male',
                            onTap: verified ? null : () => setState(() => _gender = 'male'),
                          ),
                        ),
                        AppSpacing.w12,
                        Expanded(
                          child: _GenderOption(
                            key: const ValueKey<String>('gender-female'),
                            label: context.l10n.t('gvFemale'),
                            icon: Icons.female_rounded,
                            selected: _gender == 'female',
                            onTap: verified ? null : () => setState(() => _gender = 'female'),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.h20,
                    Text(context.l10n.t('gvIdPhotosTitle'), style: theme.textTheme.titleSmall),
                    AppSpacing.h8,
                    _UploadTile(
                      key: const ValueKey<String>('gender-front-tile'),
                      title: context.l10n.t('gvIdFrontTitle'),
                      subtitle: context.l10n.t('gvRequired'),
                      picked: _front != null || (_existing.idFrontPath ?? '').isNotEmpty,
                      onTap: verified ? null : () => _pickImage('front'),
                    ),
                    AppSpacing.h8,
                    _UploadTile(
                      key: const ValueKey<String>('gender-back-tile'),
                      title: context.l10n.t('gvIdBackTitle'),
                      subtitle: context.l10n.t('gvRequired'),
                      picked: _back != null || (_existing.idBackPath ?? '').isNotEmpty,
                      onTap: verified ? null : () => _pickImage('back'),
                    ),
                    AppSpacing.h8,
                    _UploadTile(
                      key: const ValueKey<String>('gender-selfie-tile'),
                      title: context.l10n.t('gvSelfieTitle'),
                      subtitle: context.l10n.t('gvRequired'),
                      picked: _selfie != null || (_existing.selfiePath ?? '').isNotEmpty,
                      onTap: verified ? null : () => _pickImage('selfie'),
                    ),
                    AppSpacing.h16,
                    Row(
                      children: <Widget>[
                        Icon(Icons.lock_outline_rounded, size: 16, color: AppColors.textSecondary),
                        AppSpacing.w8,
                        Expanded(
                          child: Text(
                            context.l10n.t('gvPrivacyNote'),
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      bottomNavigationBar: _loading || verified
          ? null
          : SafeArea(
              top: false,
              child: Container(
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
                  key: const ValueKey<String>('gender-submit'),
                  label: pending ? context.l10n.t('gvResubmit') : context.l10n.t('gvSubmit'),
                  icon: Icons.send_rounded,
                  loading: _busy,
                  onPressed: _submit,
                ),
              ),
            ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s12,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, color: color, size: 20),
          AppSpacing.w8,
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

class _GenderOption extends StatelessWidget {
  const _GenderOption({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : theme.colorScheme.surface,
          borderRadius: AppRadius.mdAll,
          border: Border.all(
            color: selected ? AppColors.primary : theme.dividerColor,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: AppRadius.mdAll,
          child: InkWell(
            borderRadius: AppRadius.mdAll,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s12,
              ),
              child: Row(
                children: <Widget>[
                  Icon(icon, size: 20, color: AppColors.primary),
                  AppSpacing.w8,
                  Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
                  Icon(
                    selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    size: 20,
                    color: selected ? AppColors.primary : theme.colorScheme.outline,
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

class _UploadTile extends StatelessWidget {
  const _UploadTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.picked,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = picked ? AppColors.success : AppColors.primary;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s12),
      borderColor: picked ? AppColors.success.withValues(alpha: 0.45) : null,
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppSpacing.s10),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: AppRadius.smAll),
            child: Icon(
              picked ? Icons.check_circle_rounded : Icons.upload_file_rounded,
              size: 20,
              color: color,
            ),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.titleSmall),
                AppSpacing.h2,
                Text(subtitle, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          AppSpacing.w8,
          if (picked)
            StatusBadge(label: context.l10n.t('gvSelected'), color: AppColors.success, icon: Icons.check_rounded)
          else
            Icon(Icons.chevron_left_rounded, color: theme.colorScheme.outline),
        ],
      ),
    );
  }
}

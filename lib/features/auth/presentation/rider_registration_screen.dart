import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/router/routes.dart';
import '../../../core/services/image_compressor.dart' as compressor;
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/gender_verification_repository.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';

/// Comprehensive passenger registration: profile photo, name, birth date,
/// nationality, gender and national-ID verification. Replaces the old
/// gender-only sign-up step for riders.
class RiderRegistrationScreen extends ConsumerStatefulWidget {
  const RiderRegistrationScreen({super.key, this.fromSignup = false});

  final bool fromSignup;

  @override
  ConsumerState<RiderRegistrationScreen> createState() =>
      _RiderRegistrationScreenState();
}

class _RiderRegistrationScreenState
    extends ConsumerState<RiderRegistrationScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _nationality = TextEditingController();

  XFile? _avatar;
  String? _avatarUrl;
  DateTime? _birthDate;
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
    _name.text = user?.name ?? '';
    _nationality.text = user?.nationality ?? '';
    _birthDate = user?.birthDate;
    _gender = user?.gender;
    _avatarUrl = user?.photoUrl;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _name.dispose();
    _nationality.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final GenderVerification current =
          await ref.read(genderVerificationRepositoryProvider).mine();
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

  Future<ImageSource?> _pickSource() {
    return showModalBottomSheet<ImageSource>(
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
  }

  Future<void> _pickAvatar() async {
    final ImageSource? source = await _pickSource();
    if (source == null) return;
    final XFile? file = await _picker.pickImage(
      source: source,
      imageQuality: 82,
      maxWidth: 1600,
    );
    if (file == null || !mounted) return;
    setState(() => _avatar = file);
  }

  Future<void> _pickImage(String kind) async {
    final ImageSource? source = await _pickSource();
    if (source == null) return;
    final XFile? file = await _picker.pickImage(
      source: source,
      imageQuality: 82,
      maxWidth: 2000,
    );
    if (file == null || !mounted) return;
    setState(() {
      if (kind == 'front') _front = file;
      if (kind == 'back') _back = file;
      if (kind == 'selfie') _selfie = file;
    });
  }

  Future<String?> _uploadAvatar() async {
    final XFile? file = _avatar;
    if (file == null) return _avatarUrl;
    final sb.SupabaseClient? client = ref.read(supabaseClientProvider);
    if (client == null) return _avatarUrl;
    final String uid = client.auth.currentUser?.id ?? '';
    if (uid.isEmpty) return _avatarUrl;
    final compressor.CompressedImage compressed = await compressor.compressForUpload(file);
    final Uint8List bytes = compressed.bytes;
    final String ext = compressed.extension;
    final String mime = compressed.mimeType;
    final String path =
        '$uid/avatar-${DateTime.now().millisecondsSinceEpoch}.$ext';
    try {
      await client.storage.from('avatars').uploadBinary(
            path,
            bytes,
            fileOptions: sb.FileOptions(
              contentType: mime,
              upsert: true,
            ),
          );
      return client.storage.from('avatars').getPublicUrl(path);
    } catch (_) {
      if (mounted) {
        showAppSnack(context, context.l10n.t('avatarUploadFailed'), error: true);
      }
      return _avatarUrl;
    }
  }

  Future<void> _submit() async {
    final String name = _name.text.trim();
    if (name.length < 3) {
      showAppSnack(context, context.l10n.t('nameRequired'), error: true);
      return;
    }
    final String? gender = _gender;
    if (gender != 'male' && gender != 'female') {
      showAppSnack(context, context.l10n.t('genderRequired'), error: true);
      return;
    }
    final bool hasFront = _front != null ||
        _existing.isApproved ||
        (_existing.idFrontPath ?? '').isNotEmpty;
    if (!hasFront) {
      showAppSnack(context, context.l10n.t('idFrontRequired'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final String? photoUrl = await _uploadAvatar();
      await ref.read(authControllerProvider.notifier).updateProfile(
            name: name,
            nationality: _nationality.text.trim().isEmpty
                ? null
                : _nationality.text.trim(),
            birthDate: _birthDate,
            gender: gender,
            photoUrl: photoUrl,
          );

      final GenderVerificationRepository repo =
          ref.read(genderVerificationRepositoryProvider);
      String? frontPath;
      if (_front != null) {
        frontPath = await repo.uploadIdImage(file: _front!, side: 'front');
      }
      String? backPath;
      if (_back != null) {
        backPath = await repo.uploadIdImage(file: _back!, side: 'back');
      }
      String? selfiePath;
      if (_selfie != null) {
        selfiePath = await repo.uploadIdImage(file: _selfie!, side: 'selfie');
      }
      await repo.submit(
        gender: gender!,
        idFrontPath: frontPath ?? _existing.idFrontPath ?? '',
        idBackPath: backPath ?? _existing.idBackPath,
        selfiePath: selfiePath,
      );
      await ref.read(authControllerProvider.notifier).refreshProfile();
      if (!mounted) return;
      showAppSnack(context, context.l10n.t('registrationSaved'));
      if (widget.fromSignup) {
        context.go(AppRoutes.home);
      } else {
        context.pop();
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

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.t('riderRegTitle')),
        actions: <Widget>[
          if (widget.fromSignup && !verified)
            TextButton(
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
                    Text(
                      context.l10n.t('riderRegSubtitle'),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: AppColors.textSecondary),
                    ),
                    AppSpacing.h16,
                    Center(
                      // The photo is the button: the whole circle opens the
                      // picker, not only the small camera badge on its corner.
                      child: InkWell(
                        onTap: _busy ? null : _pickAvatar,
                        customBorder: const CircleBorder(),
                        child: Stack(
                        children: <Widget>[
                          CircleAvatar(
                            radius: 46,
                            backgroundColor: AppColors.primarySoft,
                            backgroundImage: (_avatarUrl != null &&
                                    _avatarUrl!.isNotEmpty)
                                ? NetworkImage(_avatarUrl!)
                                : null,
                            child: _avatar != null
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 40,
                                    color: Colors.white,
                                  )
                                : ((_avatarUrl == null || _avatarUrl!.isEmpty)
                                    ? Icon(
                                        Icons.person_rounded,
                                        size: 40,
                                        color: AppColors.primaryDark,
                                      )
                                    : null),
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.all(AppSpacing.s6),
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.camera_alt_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                        ),
                      ),
                    ),
                    AppSpacing.h4,
                    Center(
                      child: Text(
                        context.l10n.t('profilePhotoOptional'),
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                    AppSpacing.h16,
                    TextField(
                      controller: _name,
                      decoration: InputDecoration(
                        labelText: context.l10n.t('fullNameLabel'),
                        prefixIcon: const Icon(Icons.person_outline_rounded),
                      ),
                    ),
                    AppSpacing.h12,
                    TextField(
                      controller: _nationality,
                      decoration: InputDecoration(
                        labelText: context.l10n.t('nationalityLabel'),
                        prefixIcon: const Icon(Icons.public_rounded),
                      ),
                    ),
                    AppSpacing.h12,
                    InkWell(
                      onTap: () async {
                        final DateTime? picked = await showDatePicker(
                          context: context,
                          initialDate: _birthDate ?? DateTime(2000),
                          firstDate: DateTime(1950),
                          lastDate: DateTime.now()
                              .subtract(const Duration(days: 365 * 16)),
                          locale: const Locale('ar', 'EG'),
                        );
                        if (picked != null) setState(() => _birthDate = picked);
                      },
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: context.l10n.t('birthDateLabel'),
                          prefixIcon: const Icon(Icons.event_rounded),
                        ),
                        child: Text(
                          _birthDate == null
                              ? context.l10n.t('notSpecified')
                              : Dates.dayShort(_birthDate!),
                        ),
                      ),
                    ),
                    AppSpacing.h16,
                    Text(
                      context.l10n.t('genderLabel'),
                      style: theme.textTheme.titleSmall,
                    ),
                    AppSpacing.h8,
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _GenderOption(
                            key: const ValueKey<String>('gender-male'),
                            label: context.l10n.t('gvMale'),
                            icon: Icons.male_rounded,
                            selected: _gender == 'male',
                            onTap: verified
                                ? null
                                : () => setState(() => _gender = 'male'),
                          ),
                        ),
                        AppSpacing.w12,
                        Expanded(
                          child: _GenderOption(
                            key: const ValueKey<String>('gender-female'),
                            label: context.l10n.t('gvFemale'),
                            icon: Icons.female_rounded,
                            selected: _gender == 'female',
                            onTap: verified
                                ? null
                                : () => setState(() => _gender = 'female'),
                          ),
                        ),
                      ],
                    ),
                    AppSpacing.h16,
                    Text(
                      context.l10n.t('gvIdPhotosTitle'),
                      style: theme.textTheme.titleSmall,
                    ),
                    AppSpacing.h8,
                    _UploadTile(
                      key: const ValueKey<String>('gender-front-tile'),
                      title: context.l10n.t('gvIdFrontTitle'),
                      subtitle: context.l10n.t('gvRequired'),
                      picked: _front != null ||
                          (_existing.idFrontPath ?? '').isNotEmpty,
                      onTap: verified ? null : () => _pickImage('front'),
                    ),
                    AppSpacing.h8,
                    _UploadTile(
                      key: const ValueKey<String>('gender-back-tile'),
                      title: context.l10n.t('gvIdBackTitle'),
                      subtitle: context.l10n.t('gvOptionalExtra'),
                      picked: _back != null ||
                          (_existing.idBackPath ?? '').isNotEmpty,
                      onTap: verified ? null : () => _pickImage('back'),
                    ),
                    AppSpacing.h8,
                    _UploadTile(
                      key: const ValueKey<String>('gender-selfie-tile'),
                      title: context.l10n.t('gvSelfieTitle'),
                      subtitle: context.l10n.t('gvOptionalExtra'),
                      picked: _selfie != null,
                      onTap: verified ? null : () => _pickImage('selfie'),
                    ),
                    AppSpacing.h16,
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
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
                  key: const ValueKey<String>('rider-reg-submit'),
                  label: context.l10n.t('submitRegistration'),
                  icon: Icons.send_rounded,
                  loading: _busy,
                  onPressed: _submit,
                ),
              ),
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
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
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
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s12,
      ),
      borderColor: picked ? AppColors.success.withValues(alpha: 0.45) : null,
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppSpacing.s10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: AppRadius.smAll,
            ),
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
            StatusBadge(
              label: context.l10n.t('gvSelected'),
              color: AppColors.success,
              icon: Icons.check_rounded,
            )
          else
            Icon(Icons.chevron_left_rounded, color: theme.colorScheme.outline),
        ],
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_providers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/page_bar.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../domain/entities/captain_models.dart';
import 'providers/captain_providers.dart';
import '../../../core/format/numbers.dart';

/// Captain profile, laid out as the reference menu: identity card, level and
/// vehicle, then the ten menu rows (documents, archive, levels, rules, …).
class CaptainProfileScreen extends ConsumerWidget {
  const CaptainProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<CaptainProfile> profileAsync = ref.watch(captainProfileProvider);
    final AsyncValue<DocumentSummary> docsAsync = ref.watch(documentsSummaryProvider);
    final ThemeMode mode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: const AppPageBar(
        title: 'ملف الكابتن',
        showHome: false,
        fallbackLocation: AppRoutes.captainHome,
      ),
      backgroundColor: AppColors.background,
      body: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(captainProfileProvider),
        ),
        data: (CaptainProfile profile) {
          final DocumentSummary? docs = docsAsync.valueOrNull;
          return ListView(
            padding: EdgeInsets.zero,
            children: <Widget>[
              _ProfileHeader(profile: profile),
              Transform.translate(
                offset: const Offset(0, -20),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: Column(
                    children: <Widget>[
                      _VehicleCard(profile: profile),
                      AppSpacing.h12,
                      _MenuCard(
                        children: <Widget>[
                          _MenuRow(
                            icon: Icons.directions_car_rounded,
                            title: 'المركبات المسجلة',
                            onTap: () => _vehiclesSheet(context, profile),
                          ),
                          _MenuRow(
                            icon: Icons.person_rounded,
                            title: 'بياناتي الشخصية',
                            onTap: () => context.push(AppRoutes.editProfile),
                          ),
                          _MenuRow(
                            icon: Icons.description_rounded,
                            title: 'الوثائق',
                            badge: docs?.pendingOrMissing ?? 0,
                            onTap: () => _documentsSheet(context, ref, docs),
                          ),
                          _MenuRow(
                            icon: Icons.star_rounded,
                            title: 'ارشيف التقييمات',
                            onTap: () => _ratingsSheet(context, ref),
                          ),
                          _MenuRow(
                            icon: Icons.workspace_premium_rounded,
                            title: 'المستويات',
                            onTap: () => context.push(AppRoutes.captainLevels),
                          ),
                          _MenuRow(
                            icon: Icons.menu_book_rounded,
                            title: 'اللوائح',
                            onTap: () => _rulesDialog(context, ref),
                          ),
                          _MenuRow(
                            icon: Icons.warning_amber_rounded,
                            title: 'المخالفات والعقوبات',
                            badge: ref.watch(violationsProvider).valueOrNull?.length ?? 0,
                            onTap: () => _violationsSheet(context, ref),
                          ),
                          _MenuRow(
                            icon: Icons.link_rounded,
                            title: 'روابط هامة',
                            onTap: () => _linksSheet(context),
                          ),
                          _MenuRow(
                            icon: Icons.block_rounded,
                            title: 'عدد مرات الحظر',
                            trailingText: profile.isBlocked ? 'محظور حاليًا' : '0',
                            onTap: () => _blockSheet(context, profile),
                          ),
                          _MenuRow(
                            icon: Icons.support_agent_rounded,
                            title: 'الشكاوي',
                            onTap: () => context.push(AppRoutes.support),
                          ),
                        ],
                      ),
                      AppSpacing.h12,
                      _MenuCard(
                        children: <Widget>[
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: profile.schoolServiceEnabled,
                            onChanged: (bool value) async {
                              try {
                                await ref
                                    .read(captainRepositoryProvider)
                                    .setSchoolServiceEnabled(value);
                                ref.invalidate(captainProfileProvider);
                                if (context.mounted) {
                                  showAppSnack(
                                    context,
                                    value
                                        ? 'تم تفعيل خدمة النقل المدرسي'
                                        : 'تم إيقاف خدمة النقل المدرسي',
                                  );
                                }
                              } catch (error) {
                                if (context.mounted) {
                                  showAppSnack(context, AppErrors.message(error), error: true);
                                }
                              }
                            },
                            secondary: Icon(Icons.school_outlined, color: AppColors.primary),
                            title: const Text('خدمة النقل المدرسي'),
                            subtitle: const Text('عند تفعيلها تظهر طلبات المدارس في القائمة'),
                          ),
                          const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: mode == ThemeMode.dark,
                            onChanged: (bool value) {
                              AppColors.setDark(value);
                              ref.read(themeModeProvider.notifier).state =
                                  value ? ThemeMode.dark : ThemeMode.light;
                            },
                            secondary: Icon(Icons.dark_mode_outlined, color: AppColors.primary),
                            title: const Text('الوضع الليلي'),
                          ),
                          const Divider(height: 1),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.text_fields_rounded, color: AppColors.primary),
                            title: const Text('حجم الخط'),
                            subtitle: Text('${(ref.watch(textScaleProvider) * 100).round()}%'),
                            trailing: SizedBox(
                              width: 130,
                              child: Slider(
                                value: ref.watch(textScaleProvider),
                                min: 1,
                                max: 1.4,
                                divisions: 4,
                                onChanged: (double value) =>
                                    ref.read(textScaleProvider.notifier).state = value,
                              ),
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.h16,
                      OutlinedButton.icon(
                        onPressed: () async {
                          await ref.read(authControllerProvider.notifier).signOut();
                          if (context.mounted) context.go(AppRoutes.login);
                        },
                        icon: Icon(Icons.logout_rounded, color: AppColors.danger),
                        label: Text('تسجيل الخروج', style: TextStyle(color: AppColors.danger)),
                      ),
                      AppSpacing.h16,
                      Center(
                        child: Text(
                          'عمهم • الإصدار 1.0.0',
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                      AppSpacing.h24,
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _vehiclesSheet(BuildContext context, CaptainProfile profile) {
    final List<VehicleInfo> vehicles = profile.vehicles;
    _showSheet(
      context,
      title: 'المركبات المسجلة',
      child: vehicles.isEmpty
          ? const Text('لم تسجّل مركبة بعد.')
          : Column(
              children: <Widget>[
                for (final VehicleInfo vehicle in vehicles)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          vehicle.type == 'scooter'
                              ? Icons.two_wheeler_rounded
                              : Icons.directions_car_rounded,
                          color: vehicle.isActive ? AppColors.accent : AppColors.primary,
                        ),
                        AppSpacing.w8,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(vehicle.summary, style: const TextStyle(fontSize: 13)),
                              Text(
                                vehicle.isActive
                                    ? 'نشطة للعمل'
                                    : (vehicle.verified ? 'معتمدة' : 'قيد المراجعة'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: vehicle.isActive ? AppColors.accent : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                AppSpacing.h8,
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.push(AppRoutes.captainVehicle);
                  },
                  child: const Text('إدارة المركبات وإضافة مركبة'),
                ),
              ],
            ),
    );
  }

  void _documentsSheet(BuildContext context, WidgetRef ref, DocumentSummary? docs) {
    _showSheet(
      context,
      title: 'الوثائق',
      child: docs == null
          ? const Text('جارٍ تحميل حالة الوثائق…')
          : Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ClipRRect(
                        borderRadius: AppRadius.pillAll,
                        child: LinearProgressIndicator(value: docs.completion, minHeight: 8),
                      ),
                    ),
                    AppSpacing.w12,
                    Text('${docs.completionPercent}%'),
                  ],
                ),
                AppSpacing.h12,
                ...<DocumentKind>[
                  DocumentKind.selfie,
                  DocumentKind.nationalId,
                  DocumentKind.drivingLicense,
                  DocumentKind.vehicleLicense,
                  DocumentKind.vehiclePhoto,
                ].map(
                  (DocumentKind kind) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: <Widget>[
                        Icon(_statusIcon(docs.statusOf(kind)), size: 16, color: _statusColor(docs.statusOf(kind))),
                        AppSpacing.w8,
                        Expanded(child: Text(context.l10n.t(kind.labelKey), style: const TextStyle(fontSize: 13))),
                        Text(
                          context.l10n.t(docs.statusOf(kind).labelKey),
                          style: TextStyle(fontSize: 12, color: _statusColor(docs.statusOf(kind))),
                        ),
                      ],
                    ),
                  ),
                ),
                AppSpacing.h8,
                AppButton(
                  label: 'استكمال الوثائق',
                  icon: Icons.upload_file_rounded,
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.push(AppRoutes.onboarding);
                  },
                ),
              ],
            ),
    );
  }

  void _ratingsSheet(BuildContext context, WidgetRef ref) {
    _showSheet(
      context,
      title: 'ارشيف التقييمات',
      child: ref.watch(ratingsArchiveProvider).when(
            loading: () => const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (Object error, StackTrace stack) => Text(AppErrors.message(error)),
            data: (List<({int stars, String? comment, DateTime? date, String? from})> list) => list.isEmpty
                ? const Text('لا توجد تقييمات بعد.')
                : Column(
                    children: list
                        .map(
                          (({int stars, String? comment, DateTime? date, String? from}) item) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: <Widget>[
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: List<Widget>.generate(
                                    5,
                                    (int i) => Icon(
                                      i < item.stars ? Icons.star_rounded : Icons.star_border_rounded,
                                      size: 13,
                                      color: AppColors.warning,
                                    ),
                                  ),
                                ),
                                AppSpacing.w8,
                                Expanded(
                                  child: Text(
                                    item.comment ?? 'بدون تعليق',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                if (item.date != null)
                                  Text(
                                    Dates.dayShort(item.date!),
                                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                  ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
    );
  }

  void _violationsSheet(BuildContext context, WidgetRef ref) {
    _showSheet(
      context,
      title: 'المخالفات والعقوبات',
      child: ref.watch(violationsProvider).when(
            loading: () => const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (Object error, StackTrace stack) => Text(AppErrors.message(error)),
            data: (List<Violation> list) => list.isEmpty
                ? const Text('لا توجد مخالفات مسجلة — استمر في الالتزام باللوائح.')
                : Column(
                    children: list
                        .map(
                          (Violation v) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: <Widget>[
                                Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.danger),
                                AppSpacing.w8,
                                Expanded(
                                  child: Text(
                                    '${v.type}${v.note == null ? '' : ' — ${v.note}'}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
    );
  }

  void _linksSheet(BuildContext context) {
    _showSheet(
      context,
      title: 'روابط هامة',
      child: Column(
        children: <Widget>[
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.explore_rounded, color: AppColors.primary),
            title: const Text('دليل الخدمات والأسعار'),
            onTap: () {
              Navigator.of(context).pop();
              context.push(AppRoutes.captainGuide);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.account_balance_wallet_rounded, color: AppColors.primary),
            title: const Text('المحفظة والتقرير الشهري'),
            onTap: () {
              Navigator.of(context).pop();
              context.push(AppRoutes.captainWallet);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.notifications_rounded, color: AppColors.primary),
            title: const Text('الإشعارات'),
            onTap: () {
              Navigator.of(context).pop();
              context.push(AppRoutes.notifications);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.support_agent_rounded, color: AppColors.primary),
            title: const Text('الدعم والشكاوي'),
            onTap: () {
              Navigator.of(context).pop();
              context.push(AppRoutes.support);
            },
          ),
        ],
      ),
    );
  }

  void _blockSheet(BuildContext context, CaptainProfile profile) {
    _showSheet(
      context,
      title: 'عدد مرات الحظر',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            profile.isBlocked
                ? 'حسابك محظور مؤقتًا حتى ${profile.blockedUntil ?? '—'}'
                : 'لا يوجد حظر حالي على حسابك.',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 8),
          Text(
            'يتم الحظر المؤقت عند تكرار الإلغاء أو ثبوت مخالفة اللوائح، ويُرفع تلقائيًا بعد انتهاء المدة.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.6),
          ),
        ],
      ),
    );
  }

  void _rulesDialog(BuildContext context, WidgetRef ref) {
    // The rate the money actually charges him, not the settings row: a captain
    // on an admin's 0% window was reading 10% here.
    final double rate = ref
        .read(commissionCalculatorProvider)
        .rateFor(ref.read(captainProfileProvider).valueOrNull?.level);
    showAboutDialog(
      context: context,
      applicationName: 'عمهم — لوائح الكباتن',
      applicationVersion: '1.0.0',
      children: <Widget>[
        Text(
          '• لا يُسمح باستقبال الطلبات قبل اعتماد الوثائق.\n'
          '• عمولة المنصة ${Numbers.number(rate.round())}% من السعر النهائي، تُخصم حسب مستواك الشهري.\n'
          '• الإلغاء المتكرر يعرّض الحساب للحظر المؤقت.\n'
          '• التقييم إلزامي بعد كل تسليم ولا يغيّر السعر المتفق عليه.',
        ),
      ],
    );
  }

  void _showSheet(BuildContext context, {required String title, required Widget child}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.sheet,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              AppSpacing.h12,
              child,
            ],
          ),
        ),
      ),
    );
  }

  static IconData _statusIcon(DocumentStatus status) => switch (status) {
        DocumentStatus.approved => Icons.verified_rounded,
        DocumentStatus.pending => Icons.hourglass_top_rounded,
        DocumentStatus.rejected => Icons.cancel_rounded,
        DocumentStatus.missing => Icons.upload_file_rounded,
      };

  static Color _statusColor(DocumentStatus status) => switch (status) {
        DocumentStatus.approved => AppColors.accent,
        DocumentStatus.pending => AppColors.warning,
        DocumentStatus.rejected => AppColors.danger,
        DocumentStatus.missing => AppColors.textSecondary,
      };
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.profile});

  final CaptainProfile profile;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 34),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  'ملف الكابتن',
                  style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => context.push(AppRoutes.captainMore),
                  icon: const Icon(Icons.menu_rounded, color: Colors.white),
                ),
              ],
            ),
            CircleAvatar(
              radius: 34,
              backgroundColor: Colors.white.withValues(alpha: 0.25),
              child: Text(
                (profile.name.isEmpty ? 'ك' : profile.name).characters.first,
                style: const TextStyle(
                  fontFamily: AppTextStyles.fontFamily,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            AppSpacing.h8,
            Text(
              profile.name.isEmpty ? 'كابتن' : profile.name,
              style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: profile.active ? AppColors.accent : Colors.white54,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  profile.active ? 'نشط' : 'غير نشط',
                  style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
                ),
              ],
            ),
            AppSpacing.h8,
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.star_rounded, size: 16, color: AppColors.warning),
                const SizedBox(width: 3),
                Text(
                  profile.rating > 0 ? profile.rating.fmt(1) : '—',
                  style: theme.textTheme.titleSmall?.copyWith(color: Colors.white),
                ),
                Text(
                  '  (${profile.tripsCount} رحلة)',
                  style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VehicleCard extends StatelessWidget {
  const _VehicleCard({required this.profile});

  final CaptainProfile profile;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final VehicleInfo? vehicle = profile.vehicle;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              _stat(theme, '${profile.tripsCount}', 'رحلة'),
              const SizedBox(width: 8),
              _stat(theme, '${profile.experienceYears}', 'سنوات خبرة'),
              const SizedBox(width: 8),
              _stat(theme, profile.rating > 0 ? profile.rating.fmt(1) : '—', 'تقييم'),
            ],
          ),
          const Divider(height: 18),
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(Icons.directions_car_rounded, color: AppColors.primaryDark, size: 22),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      vehicle == null ? 'لم تسجّل مركبة بعد' : vehicle.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      vehicle == null
                          ? 'أكمل بيانات المركبة من الوثائق'
                          : '${vehicle.color} • ${vehicle.plate}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: vehicle?.verified == true ? 'موثقة' : 'غير موثقة',
                color: vehicle?.verified == true ? AppColors.accent : AppColors.warning,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(ThemeData theme, String value, String label) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: AppRadius.smAll,
          ),
          child: Column(
            children: <Widget>[
              Text(value, style: theme.textTheme.titleMedium),
              Text(label, style: theme.textTheme.labelSmall?.copyWith(fontSize: 12)),
            ],
          ),
        ),
      );
}

class _MenuCard extends StatelessWidget {
  const _MenuCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final List<Widget> spaced = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      spaced.add(children[i]);
      if (i != children.length - 1) spaced.add(const Divider(height: 1));
    }
    return AppCard(padding: EdgeInsets.zero, child: Column(children: spaced));
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.badge = 0,
    this.trailingText,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final int badge;
  final String? trailingText;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: AppColors.primary, size: 21),
      title: Text(title, style: const TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 13)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (badge > 0)
            Badge(
              backgroundColor: AppColors.danger,
              label: Text('$badge', style: const TextStyle(fontSize: 12)),
            ),
          if (trailingText != null)
            Text(trailingText!, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const Icon(Icons.chevron_left_rounded, size: 18),
        ],
      ),
      onTap: onTap,
    );
  }
}

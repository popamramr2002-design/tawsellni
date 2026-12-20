import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';

/// "الكابتن" tab for riders: how to join, what is required, and the entry point to onboarding.
class CaptainModeScreen extends ConsumerWidget {
  const CaptainModeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final String name = ref.watch(currentUserProvider)?.name ?? '';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 96),
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                gradient: AppColors.headerGradient,
                borderRadius: AppRadius.lgAll,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: AppRadius.mdAll,
                        ),
                        child: const Icon(Icons.local_taxi_rounded, color: Colors.white, size: 28),
                      ),
                      AppSpacing.w12,
                      Expanded(
                        child: Text(
                          'انضم لكباتن توصّلني',
                          style: theme.textTheme.titleLarge?.copyWith(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  AppSpacing.h12,
                  Text(
                    'شغّل نفس التطبيق كابتن: استقبل الطلبات القريبة، قدّم تسعيرتك، وتابع أرباحك ومستواك الشهري.',
                    style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.9)),
                  ),
                ],
              ),
            ),
            AppSpacing.h16,
            const SectionHeader(title: 'المميزات'),
            AppCard(
              child: Column(
                children: <Widget>[
                  _benefit(theme, Icons.route_rounded, 'طلبات قريبة منك', 'داخل وخارج المدينة، شحن، طرود وماركت.'),
                  _benefit(theme, Icons.gavel_rounded, 'تسعير تفاوضي', 'اقبل سعر الراكب أو قدّم عرضك.'),
                  _benefit(theme, Icons.workspace_premium_rounded, 'مستويات شهرية', 'خصم يصل إلى 12 نقطة على عمولة المنصة.'),
                  _benefit(theme, Icons.account_balance_wallet_rounded, 'محفظة وأرباح', 'تقارير شهرية وحركات مالية واضحة.'),
                ],
              ),
            ),
            AppSpacing.h16,
            const SectionHeader(title: 'المطلوب للتسجيل', subtitle: '3 خطوات قصيرة'),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _step(theme, '1', 'بياناتك الأساسية', 'سيلفي، بطاقة الرقم القومي أو جواز السفر، الاسم وتاريخ الميلاد.'),
                  _step(theme, '2', 'رخصة القيادة', 'صورتان وتاريخ الانتهاء — الرخصة المنتهية غير مقبولة.'),
                  _step(theme, '3', 'بيانات المركبة', 'النوع واللوحة والرخصة وصورة للمركبة تظهر اللوحة.'),
                ],
              ),
            ),
            AppSpacing.h16,
            AppButton(
              label: name.isEmpty ? 'ابدأ تسجيل الكابتن' : 'ابدأ تسجيل الكابتن، $name',
              icon: Icons.arrow_forward_rounded,
              onPressed: () => context.push(AppRoutes.onboarding),
            ),
            AppSpacing.h8,
            TextButton(
              onPressed: () async {
                await ref.read(authControllerProvider.notifier).selectRoles(<UserRole>[UserRole.captain]);
                if (context.mounted) context.go(AppRoutes.captainHome);
              },
              child: const Text('عندي حساب كابتن بالفعل — بدّل لوضع الكابتن'),
            ),
            Text(
              'لا يمكن استقبال أي طلب قبل اعتماد كل الوثائق من فريق المراجعة.',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _benefit(ThemeData theme, IconData icon, String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: AppRadius.smAll,
              ),
              child: Icon(icon, size: 18, color: AppColors.primaryDark),
            ),
            AppSpacing.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: theme.textTheme.titleSmall),
                  Text(subtitle, style: theme.textTheme.labelSmall),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _step(ThemeData theme, String number, String title, String detail) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            CircleAvatar(
              radius: 12,
              backgroundColor: AppColors.primary,
              child: Text(number, style: const TextStyle(color: Colors.white, fontSize: 11)),
            ),
            AppSpacing.w8,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: theme.textTheme.titleSmall),
                  Text(detail, style: theme.textTheme.labelSmall),
                ],
              ),
            ),
          ],
        ),
      );
}

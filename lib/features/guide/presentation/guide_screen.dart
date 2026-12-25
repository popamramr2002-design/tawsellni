import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rider_orders/domain/entities/service_type.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';
import '../../../core/format/numbers.dart';

/// "الدليل" tab: the service catalogue with live fares, plus the quick rules and links.
class GuideScreen extends ConsumerWidget {
  const GuideScreen({super.key, this.captain = false});

  final bool captain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<ServiceType>> services = ref.watch(serviceTypesProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(serviceTypesProvider);
            await ref.read(serviceTypesProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 96),
            children: <Widget>[
              const _GuideHeader(),
              AppSpacing.h16,
              const SectionHeader(
                title: 'الخدمات والأسعار',
                subtitle: 'السعر النهائي يُحسب بالمسافة والزمن، وتقدر تعدّله أو تستقبل عروضًا',
              ),
              services.when(
                loading: () => const SkeletonList(itemCount: 4, height: 64),
                error: (Object error, StackTrace stack) => ErrorView(
                  message: AppErrors.message(error),
                  onRetry: () => ref.invalidate(serviceTypesProvider),
                ),
                data: (List<ServiceType> list) => AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < list.length; i++) ...<Widget>[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppColors.primarySoft,
                            child: Icon(list[i].iconData, color: AppColors.primaryDark, size: 20),
                          ),
                          title: Text(list[i].name, style: theme.textTheme.titleSmall),
                          subtitle: Text(
                            'يبدأ من ${list[i].minFare.fmt(0)} ج.م • ${list[i].perKm.fmt(1)} ج.م/كم'
                            '${list[i].variants.isEmpty ? '' : ' • ${list[i].variants.join(' / ')}'}',
                            style: theme.textTheme.labelSmall,
                          ),
                          trailing: const Icon(Icons.chevron_left_rounded, size: 18),
                          onTap: () => context.go(captain ? AppRoutes.captainHome : AppRoutes.home),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              AppSpacing.h16,
              const SectionHeader(title: 'روابط سريعة'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    if (!captain) ...<Widget>[
                      _link(
                        context,
                        theme,
                        Icons.shopping_basket_rounded,
                        context.l10n.t('drawer_grocery'),
                        'اطلب خضار وفاكهة ولحوم وتوصلك للمكان',
                        () => context.go(AppRoutes.grocery),
                      ),
                      const Divider(height: 1),
                    ],
                    _link(
                      context,
                      theme,
                      Icons.account_balance_wallet_rounded,
                      'المحفظة والحركات',
                      'الرصيد والعمولات والتقرير الشهري',
                      () => context.push(captain ? AppRoutes.captainWallet : AppRoutes.wallet),
                    ),
                    const Divider(height: 1),
                    if (captain) ...<Widget>[
                      _link(
                        context,
                        theme,
                        Icons.workspace_premium_rounded,
                        'المستويات والعمولة',
                        'خصومات شهرية حسب رحلاتك وشكاويك',
                        () => context.push(AppRoutes.captainLevels),
                      ),
                      const Divider(height: 1),
                    ],
                    _link(
                      context,
                      theme,
                      Icons.support_agent_rounded,
                      'الشكاوي والدعم',
                      'تواصل معنا في أي وقت',
                      () => context.push(AppRoutes.support),
                    ),
                    const Divider(height: 1),
                    _link(
                      context,
                      theme,
                      Icons.notifications_rounded,
                      'الإشعارات',
                      'آخر تحديثات طلباتك',
                      () => context.push(AppRoutes.notifications),
                    ),
                  ],
                ),
              ),
              AppSpacing.h16,
              const SectionHeader(title: 'قواعد مهمة'),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _rule('السعر المتفق عليه لا يتغيّر بعد قبول العرض.'),
                    _rule('قبول عرض واحد يلغي باقي العروض ويغلق الطلب.'),
                    _rule('التقييم إلزامي بعد كل تسليم.'),
                    _rule('الإلغاء المتكرر يؤثر على التقييم وقد يؤدي لحظر مؤقت.'),
                    if (captain) _rule('لا يمكن استقبال الطلبات قبل اعتماد كل الوثائق.'),
                  ],
                ),
              ),
              AppSpacing.h24,
            ],
          ),
        ),
      ),
    );
  }

  Widget _link(
    BuildContext context,
    ThemeData theme,
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    return ListTile(
      leading: Icon(icon, color: AppColors.primary),
      title: Text(title, style: theme.textTheme.bodyMedium),
      subtitle: Text(subtitle, style: theme.textTheme.labelSmall),
      trailing: const Icon(Icons.chevron_left_rounded),
      onTap: onTap,
    );
  }

  Widget _rule(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.check_circle_outline_rounded, size: 16, color: AppColors.accent),
            AppSpacing.w8,
            Expanded(
              child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.5)),
            ),
          ],
        ),
      );
}

class _GuideHeader extends StatelessWidget {
  const _GuideHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: AppRadius.lgAll,
      ),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: AppRadius.mdAll,
            ),
            child: const Icon(Icons.explore_rounded, color: Colors.white, size: 28),
          ),
          AppSpacing.w12,
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'دليل عمهم',
                  style: TextStyle(
                    fontFamily: AppTextStyles.fontFamily,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'كل الخدمات والأسعار والقواعد في مكان واحد',
                  style: TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 12, color: Colors.white70),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

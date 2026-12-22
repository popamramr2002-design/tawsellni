import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/handyman_models.dart';
import '../providers/handyman_providers.dart';
import 'widgets/handyman_widgets.dart';

/// `/handyman/profile/:id` — one handyman, as the customer deciding whether to
/// book him needs to see him: his rating, what he charges, where he works,
/// whether he is free today, and the jobs he has finished.
///
/// The request button is on this screen, not only in the list, because the
/// decision happens here.
class HandymanProfileScreen extends ConsumerWidget {
  const HandymanProfileScreen({super.key, required this.handymanId});

  static const String screenKey = 'handyman-profile-screen';

  final String handymanId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final AsyncValue<Handyman?> async = ref.watch(handymanProvider(handymanId));

    return ServiceScaffold(
      serviceId: 'handyman',
      title: l10n.t('drawer_handyman'),
      screenKey: const ValueKey<String>(HandymanProfileScreen.screenKey),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 90),
          error: (Object error, _) => ErrorState(
            message: l10n.t('handymanLoadFailed'),
            onRetry: () => ref.invalidate(handymanProvider(handymanId)),
          ),
          data: (Handyman? handyman) {
            if (handyman == null) {
              return EmptyState(
                title: l10n.t('handymanNotFound'),
                message: l10n.t('handymanNotFoundHint'),
                icon: Icons.person_off_rounded,
              );
            }
            return ServicePageBody(
              onRefresh: () async {
                ref.invalidate(handymanProvider(handymanId));
                await ref.read(handymanProvider(handymanId).future);
              },
              children: <Widget>[
                _ProfileHeader(handyman: handyman),
                AppSpacing.h16,
                if (!handyman.available) ...<Widget>[
                  AppCard(
                    key: const ValueKey<String>('handyman-busy-note'),
                    color: AppColors.warning.withValues(alpha: 0.08),
                    borderColor: AppColors.warning.withValues(alpha: 0.32),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.schedule_rounded, size: 18, color: AppColors.warning),
                        AppSpacing.w8,
                        Expanded(
                          child: Text(
                            l10n.t('handymanBusyNote'),
                            style: AppTextStyles.body13(AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.h16,
                ],
                _Facts(handyman: handyman),
                AppSpacing.h20,
                Text(l10n.t('handymanWork'), style: AppTextStyles.h3(AppColors.textPrimary)),
                AppSpacing.h12,
                if (handyman.work.isEmpty)
                  Text(
                    l10n.t('handymanNoWork'),
                    style: AppTextStyles.body13(AppColors.textSecondary),
                  )
                else
                  for (final HandymanWork work in handyman.work)
                    HandymanWorkTile(work: work, tradeId: handyman.tradeId),
                AppSpacing.h8,
                PrimaryButton(
                  label: l10n.t('handymanRequestCta'),
                  icon: Icons.handyman_rounded,
                  onPressed: () => context.pushHandymanRequest(handyman.id),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.handyman});

  final Handyman handyman;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              HandymanAvatar(handyman: handyman, size: 64),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(handyman.name, style: AppTextStyles.h2(AppColors.textPrimary)),
                    const SizedBox(height: 2),
                    Text(
                      l10n.t(handymanTradeKey(handyman.tradeId)),
                      style: AppTextStyles.body13(AppColors.textSecondary),
                    ),
                    AppSpacing.h6,
                    HandymanStars(rating: handyman.rating, jobsDone: handyman.jobsDone),
                  ],
                ),
              ),
            ],
          ),
          if (handyman.bio.trim().isNotEmpty) ...<Widget>[
            AppSpacing.h12,
            Text(handyman.bio, style: AppTextStyles.body13(AppColors.textPrimary)),
          ],
        ],
      ),
    );
  }
}

/// What it costs and where he works: the two facts a customer asks before the
/// job description.
class _Facts extends StatelessWidget {
  const _Facts({required this.handyman});

  final Handyman handyman;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _FactRow(
            icon: Icons.payments_rounded,
            label: l10n.t('handymanPrices'),
            value: '${Money.label(handyman.minPrice)} — ${Money.label(handyman.maxPrice)}',
          ),
          const Divider(height: AppSpacing.s24),
          _FactRow(
            icon: Icons.place_rounded,
            label: l10n.t('handymanAreas'),
            value: handyman.areas.join(' • '),
          ),
          const Divider(height: AppSpacing.s24),
          _FactRow(
            icon: Icons.event_available_rounded,
            label: l10n.t('handymanAvailability'),
            value: handyman.available
                ? l10n.t('handymanAvailable')
                : l10n.t('handymanBusy'),
            valueColor:
                handyman.available ? AppColors.success : AppColors.textSecondary,
          ),
        ],
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 18, color: AppColors.primary),
        AppSpacing.w8,
        Expanded(
          child: Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
        ),
        AppSpacing.w12,
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTextStyles.body13(valueColor ?? AppColors.textPrimary),
          ),
        ),
      ],
    );
  }
}

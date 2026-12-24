import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../data/delivery_agent_repository.dart';
import '../data/shipment_repository.dart';
import '../domain/entities/shipment_models.dart';
import '../providers/shipment_providers.dart';
import '../../../core/format/numbers.dart';

/// `/delivery-agent/work` — the courier's own board.
///
/// His words: «ظهر دور مندوب بس عند الضغط عليه بتفتح شاشة طلب مندوب وليس أوردر
/// توصيل» — the role's landing was the customer's booking page, because that was
/// the only screen `/delivery-agent` had.
///
/// This is the other side of the same auction the captain sees: `shipments` with
/// status `pending` and no carrier, newest first. Accepting calls
/// `captain_accept_shipment`, which since 20270162 accepts a verified delivery
/// agent as well as a verified captain, locks the row (`for update skip
/// locked`) so only the first tap wins, and hands the parcel over to the
/// tracking screen — the same door the captain's board uses, where pickup and
/// delivery happen.
///
/// It shows nothing to an account that does not hold the role: the drawer entry
/// that leads here is only drawn for a delivery agent, and the board itself is
/// behind the role too.
class DeliveryAgentWorkScreen extends ConsumerStatefulWidget {
  const DeliveryAgentWorkScreen({super.key});

  static const String screenKey = 'delivery-agent-work-screen';

  @override
  ConsumerState<DeliveryAgentWorkScreen> createState() => _DeliveryAgentWorkScreenState();
}

class _DeliveryAgentWorkScreenState extends ConsumerState<DeliveryAgentWorkScreen> {
  bool _busy = false;

  Future<void> _accept(Shipment shipment) async {
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome =
          await ref.read(shipmentRepositoryProvider).acceptShipment(shipment.id);
      if (!mounted) return;
      if (!outcome.ok) {
        showAppSnack(
          context,
          outcome.alreadyTaken
              ? context.l10n.t('deliveryAgentJobTaken')
              : context.l10n.t('deliveryAgentAcceptFailed'),
          error: true,
        );
        return;
      }
      showAppSnack(context, context.l10n.t('deliveryAgentAccepted'));
      await context.pushShipTracking(shipment.id);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<List<Shipment>> feed = ref.watch(availableShipmentsProvider);
    final bool serviceOn = ref.watch(deliveryServiceOnProvider).valueOrNull ?? true;

    return ServiceScaffold(
      serviceId: 'delivery_agent_work',
      title: l10n.t('deliveryAgentWorkTitle'),
      screenKey: const ValueKey<String>(DeliveryAgentWorkScreen.screenKey),
      body: Column(
        children: <Widget>[
          if (!serviceOn)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s12, AppSpacing.md, 0),
              child: AppCard(
                key: const ValueKey<String>('delivery-agent-unavailable'),
                color: AppColors.warning.withValues(alpha: 0.10),
                borderColor: AppColors.warning.withValues(alpha: 0.35),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.pause_circle_outline_rounded, color: AppColors.warning, size: 20),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(l10n.t('deliveryAgentUnavailableNotice'), style: AppTextStyles.body13()),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s16, AppSpacing.md, AppSpacing.s8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(l10n.t('deliveryAgentAvailableJobs'), style: AppTextStyles.h3()),
            ),
          ),
          Expanded(
            // The switch decides what this list contains: a service that is off
            // is not a service whose jobs you see.
            child: !serviceOn
                ? EmptyState(
                    key: const ValueKey<String>('delivery-agent-service-off'),
                    title: l10n.t('deliveryAgentServiceOffTitle'),
                    message: l10n.t('deliveryAgentServiceOffHint'),
                    icon: Icons.toggle_off_rounded,
                  )
                : feed.when(
              loading: () => const LoadingSkeleton(itemCount: 3, height: 128),
              error: (Object error, _) => ErrorState(
                message: l10n.t('deliveryAgentJobsError'),
                onRetry: () => ref.invalidate(availableShipmentsProvider),
              ),
              data: (List<Shipment> shipments) => shipments.isEmpty
                  ? EmptyState(
                      key: const ValueKey<String>('delivery-agent-no-jobs'),
                      title: l10n.t('deliveryAgentNoJobs'),
                      message: l10n.t('deliveryAgentNoJobsHint'),
                      icon: Icons.delivery_dining_outlined,
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        AppSpacing.s24,
                      ),
                      itemCount: shipments.length,
                      separatorBuilder: (_, __) => AppSpacing.h12,
                      itemBuilder: (BuildContext context, int index) => _JobCard(
                        shipment: shipments[index],
                        busy: _busy,
                        onAccept: () => _accept(shipments[index]),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One parcel on the board: what it is, where it goes, what it pays.
class _JobCard extends StatelessWidget {
  const _JobCard({required this.shipment, required this.busy, required this.onAccept});

  final Shipment shipment;
  final bool busy;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final bool cod = shipment.paymentChannel == ShipmentPaymentChannel.cod;
    return AppCard(
      key: ValueKey<String>('delivery-agent-job-${shipment.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.inventory_2_rounded, color: AppColors.primary, size: 20),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  '${shipment.size.label} • ${shipment.size.description}',
                  style: AppTextStyles.label14(AppColors.textPrimary),
                ),
              ),
              Text(
                Numbers.money(shipment.price, compact: true),
                style: AppTextStyles.label14Strong(AppColors.primaryDark),
              ),
            ],
          ),
          AppSpacing.h8,
          _PlaceLine(icon: Icons.trip_origin_rounded, text: shipment.from.label),
          AppSpacing.h4,
          _PlaceLine(icon: Icons.place_rounded, text: shipment.to.label),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Icon(
                cod ? Icons.payments_rounded : Icons.account_balance_wallet_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              AppSpacing.w4,
              Expanded(
                child: Text(
                  cod ? l10n.t('deliveryAgentCashOnDelivery') : l10n.t('deliveryAgentWalletParcel'),
                  style: AppTextStyles.caption11(),
                ),
              ),
              SizedBox(
                width: 132,
                child: AppButton(
                  key: ValueKey<String>('delivery-agent-accept-${shipment.id}'),
                  label: l10n.t('deliveryAgentAccept'),
                  loading: busy,
                  onPressed: busy ? null : onAccept,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlaceLine extends StatelessWidget {
  const _PlaceLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 14, color: AppColors.textSecondary),
        AppSpacing.w4,
        Expanded(
          child: Text(
            text.isEmpty ? '—' : text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body13(),
          ),
        ),
      ],
    );
  }
}

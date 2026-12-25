import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../data/delivery_agent_repository.dart';
import '../data/shipment_repository.dart';
import '../domain/entities/shipment_models.dart';
import '../providers/shipment_providers.dart';
import 'cancel_route_sheet.dart';
import 'shipment_feedback.dart';
import 'widgets/ship_status_badge.dart';
import '../../../core/format/numbers.dart';

/// `/delivery-agent/work` — the courier's own board.
///
/// His words: «ظهر دور مندوب بس عند الضغط عليه بتفتح شاشة طلب مندوب وليس أوردر
/// توصيل» — the role's landing was the customer's booking page, because that was
/// the only screen `/delivery-agent` had.
///
/// Two lists, and the second is the reason the first can let go of a parcel:
///
/// * «طلبات متاحة» — the auction: `shipments` with status `pending` and no
///   carrier, newest first. Accept calls `captain_accept_shipment`, which locks
///   the row (`for update skip locked`) so only the first tap wins.
/// * «شغالي — طلبات معايا» — the parcels he already holds, with the next action
///   on each. Without this, accepting a parcel would remove it from the board
///   and leave him no way back to it; with it, the parcel is one tap away from
///   the moment he accepts until the moment it is delivered, and the delivered
///   one leaves both lists.
///
/// Rejection is his rule (24 Dec): «الرفض بيكون من المستخدم فقط مش بيرفض الطلب
/// من المندوب الآخر، وعند عمل تحديث لقائمة الطلبات يظهر الطلب مرة أخرى». So a
/// reject hides the card for him alone, writes nothing, keeps the parcel on every
/// other courier's board, and comes back on the next refresh — where he can
/// accept it after all.
class DeliveryAgentWorkScreen extends ConsumerStatefulWidget {
  const DeliveryAgentWorkScreen({super.key});

  static const String screenKey = 'delivery-agent-work-screen';

  @override
  ConsumerState<DeliveryAgentWorkScreen> createState() => _DeliveryAgentWorkScreenState();
}

class _DeliveryAgentWorkScreenState extends ConsumerState<DeliveryAgentWorkScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Opening the board is a list refresh, and a refresh is what brings a
    // rejected job back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(rejectedShipmentsProvider.notifier).clear();
    });
  }

  /// Re-reads both lists and drops the local rejects, which is exactly what he
  /// described: the next refresh shows the rejected parcel again.
  void _refresh() {
    ref.read(rejectedShipmentsProvider.notifier).clear();
    ref.invalidate(availableShipmentsProvider);
    ref.invalidate(myShipmentsProvider);
  }

  Future<void> _accept(Shipment shipment) async {
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome =
          await ref.read(shipmentRepositoryProvider).acceptShipment(shipment.id);
      if (!mounted) return;
      if (!outcome.ok) {
        // A refusal is the database talking: «اتاخد من مندوب تاني»، «رصيدك تحت
        // الحد»، «حسابك مش مفعّل». Say which one instead of a generic failure.
        showAppSnack(context, shipmentRefusalMessage(context.l10n, outcome.error), error: true);
        _refresh();
        return;
      }
      showAppSnack(context, context.l10n.t('deliveryAgentAccepted'));
      _refresh();
      // The parcel now lives in «شغالي», and the tracking screen is where pickup
      // and delivery happen.
      await context.pushShipTracking(shipment.id);
      if (!mounted) return;
      _refresh();
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Hides a job for this courier only, with the undo he can reach in the same
  /// second. Nothing is written: another courier still sees the parcel.
  void _reject(Shipment shipment) {
    ref.read(rejectedShipmentsProvider.notifier).reject(shipment.id);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        key: const ValueKey<String>('delivery-agent-rejected'),
        content: Text(context.l10n.t('deliveryAgentRejected')),
        action: SnackBarAction(
          key: const ValueKey<String>('delivery-agent-undo'),
          label: context.l10n.t('deliveryAgentUndo'),
          onPressed: () => ref.read(rejectedShipmentsProvider.notifier).restore(shipment.id),
        ),
      ),
    );
  }

  Future<void> _openJob(Shipment shipment) async {
    await context.pushShipTracking(shipment.id);
    if (!mounted) return;
    _refresh();
  }

  /// The pickup step, done from the card: it is the step a courier skips by
  /// accident, and it is the one the delivery function refuses without.
  Future<void> _pickup(Shipment shipment) async {
    final AppLocalizations l10n = context.l10n;
    final bool confirmed = await ConfirmationDialog.show(
      context,
      title: l10n.t('deliveryAgentPickupConfirmTitle'),
      message: l10n.t('deliveryAgentPickupConfirmBody'),
      confirmLabel: l10n.t('deliveryAgentConfirmYes'),
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome =
          await ref.read(shipmentRepositoryProvider).pickupShipment(shipment.id);
      if (!mounted) return;
      showAppSnack(
        context,
        outcome.ok
            ? l10n.t('deliveryAgentPickupDone')
            : shipmentRefusalMessage(l10n, outcome.error),
        error: !outcome.ok,
      );
      _refresh();
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// One button, one next step, decided by where the parcel is.
  ///
  /// Pickup asks for confirmation because it is the step a courier skips by
  /// accident and the delivery function refuses without. The two stages after
  /// it ask nothing: they say what he is doing, and he is doing it.
  Future<void> _nextStep(Shipment shipment) async {
    if (shipment.isReturning) {
      await _openJob(shipment);
      return;
    }
    if (shipment.awaitsPickup) {
      if (shipment.awaitsWalletPayment) {
        await _openJob(shipment);
      } else {
        await _pickup(shipment);
      }
      return;
    }
    final AppLocalizations l10n = context.l10n;
    final ShipmentRepository repo = ref.read(shipmentRepositoryProvider);
    final Future<ShipmentActionOutcome> Function() step = switch (shipment.status) {
      ShipmentStatus.pickedUp => () => repo.markInTransit(shipment.id),
      ShipmentStatus.inTransit => () => repo.markOutForDelivery(shipment.id),
      _ => () async => const ShipmentActionOutcome(ok: true),
    };
    if (shipment.status != ShipmentStatus.pickedUp &&
        shipment.status != ShipmentStatus.inTransit) {
      await _openJob(shipment);
      return;
    }
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome = await step();
      if (!mounted) return;
      showAppSnack(
        context,
        outcome.ok
            ? l10n.t('deliveryAgentStageDone')
            : shipmentRefusalMessage(l10n, outcome.error),
        error: !outcome.ok,
      );
      _refresh();
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The cancel he already has, with the behaviour he asked for: «عند الغاء
  /// المندوب لطلب معين قبل تسليمة تلقائيا البرنامج ينزلة مرة اخرى فى العرض على
  /// الكباتن والمناديب».
  ///
  /// So a courier's cancel does not kill the parcel — it puts it back in the pool
  /// for every captain and courier, and a wallet parcel he already paid for is
  /// refunded with it. Only before pickup: after that, cancelling is abandoning
  /// somebody's parcel.
  Future<void> _cancelJob(Shipment shipment) async {
    final AppLocalizations l10n = context.l10n;
    final bool paidFromWallet =
        shipment.paymentStatus == ShipmentPaymentStatus.paidToPlatform &&
            shipment.paymentChannel == ShipmentPaymentChannel.wallet;
    // His shape (أ): two buttons at the moment he taps cancel, each one naming
    // what it costs him.
    final CancelChoice? choice = await showCancelRouteSheet(context, l10n);
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome = await ref
          .read(shipmentRepositoryProvider)
          .cancelAsCourier(shipment.id, route: choice.route, reason: choice.reason);
      if (!mounted) return;
      if (!outcome.ok) {
        showAppSnack(context, shipmentRefusalMessage(l10n, outcome.error), error: true);
        _refresh();
        return;
      }
      final String message = switch (outcome.mode) {
        'return' => l10n.t('deliveryAgentReturnOpened'),
        'charged' => l10n.t('deliveryAgentClosedCharged'),
        _ => paidFromWallet
            ? l10n.t('deliveryAgentCancelledRefunded')
            : l10n.t('deliveryAgentCancelled'),
      };
      showAppSnack(context, message);
      _refresh();
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showDetails(Shipment shipment, {required bool available}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => _JobDetailsSheet(
        shipment: shipment,
        available: available,
        onAccept: () {
          Navigator.of(sheetContext).pop();
          _accept(shipment);
        },
        onReject: () {
          Navigator.of(sheetContext).pop();
          _reject(shipment);
        },
        onOpen: () {
          Navigator.of(sheetContext).pop();
          _openJob(shipment);
        },
        onPickup: () {
          Navigator.of(sheetContext).pop();
          _pickup(shipment);
        },
        onCancelJob: () {
          Navigator.of(sheetContext).pop();
          _cancelJob(shipment);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<List<Shipment>> mine = ref.watch(myShipmentsProvider);
    final AsyncValue<List<Shipment>> feed = ref.watch(availableShipmentsProvider);
    final bool serviceOn = ref.watch(deliveryServiceOnProvider).valueOrNull ?? true;
    final Set<String> rejected = ref.watch(rejectedShipmentsProvider);

    final List<Shipment> myJobs = mine.valueOrNull ?? const <Shipment>[];
    final List<Shipment> open = <Shipment>[
      for (final Shipment shipment in feed.valueOrNull ?? const <Shipment>[])
        if (!rejected.contains(shipment.id)) shipment,
    ];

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
                : RefreshIndicator(
                    onRefresh: () async => _refresh(),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.s16,
                        AppSpacing.md,
                        AppSpacing.s24,
                      ),
                      children: <Widget>[
                        _SectionHeader(
                          title: l10n.t('deliveryAgentMyJobs'),
                          count: myJobs.length,
                          key: const ValueKey<String>('delivery-agent-my-jobs-header'),
                        ),
                        AppSpacing.h12,
                        if (myJobs.isEmpty)
                          _SectionNote(
                            key: const ValueKey<String>('delivery-agent-my-jobs-empty'),
                            title: l10n.t('deliveryAgentMyJobsEmpty'),
                            message: l10n.t('deliveryAgentMyJobsEmptyHint'),
                            icon: Icons.assignment_turned_in_outlined,
                          )
                        else
                          for (final Shipment shipment in myJobs) ...<Widget>[
                            _MyJobCard(
                              shipment: shipment,
                              busy: _busy,
                              onOpen: () => _openJob(shipment),
                              onNext: () => _nextStep(shipment),
                              onCancelJob: () => _cancelJob(shipment),
                              onDetails: () => _showDetails(shipment, available: false),
                            ),
                            AppSpacing.h12,
                          ],
                        AppSpacing.h16,
                        _SectionHeader(
                          title: l10n.t('deliveryAgentAvailableJobs'),
                          count: open.length,
                          key: const ValueKey<String>('delivery-agent-available-header'),
                        ),
                        AppSpacing.h12,
                        if (feed.hasError)
                          _SectionNote(
                            key: const ValueKey<String>('delivery-agent-jobs-error'),
                            title: l10n.t('deliveryAgentJobsError'),
                            message: '',
                            icon: Icons.error_outline_rounded,
                            onRetry: () => ref.invalidate(availableShipmentsProvider),
                          )
                        else if (feed.valueOrNull == null)
                          const LoadingSkeleton(itemCount: 2, height: 128)
                        else if (open.isEmpty)
                          EmptyState(
                            key: const ValueKey<String>('delivery-agent-no-jobs'),
                            title: l10n.t('deliveryAgentNoJobs'),
                            message: l10n.t('deliveryAgentNoJobsHint'),
                            icon: Icons.delivery_dining_outlined,
                          )
                        else
                          for (final Shipment shipment in open) ...<Widget>[
                            Dismissible(
                              key: ValueKey<String>('delivery-agent-swipe-${shipment.id}'),
                              direction: DismissDirection.endToStart,
                              onDismissed: (DismissDirection _) => _reject(shipment),
                              background: const _SwipeRejectBackground(),
                              child: _JobCard(
                                shipment: shipment,
                                busy: _busy,
                                onAccept: () => _accept(shipment),
                                onReject: () => _reject(shipment),
                                onDetails: () => _showDetails(shipment, available: true),
                              ),
                            ),
                            AppSpacing.h12,
                          ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({super.key, required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    // The count belongs to the title, not to a pill floating at the outside
    // edge of an RTL header: a bare «1» there read as a stray artifact.
    return Text(
      '$title (${Numbers.count(count)})',
      style: AppTextStyles.h3(),
    );
  }
}

class _SectionNote extends StatelessWidget {
  const _SectionNote({
    super.key,
    required this.title,
    required this.message,
    required this.icon,
    this.onRetry,
  });

  final String title;
  final String message;
  final IconData icon;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.surfaceMuted,
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: AppColors.textSecondary),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppTextStyles.label14(AppColors.textPrimary)),
                if (message.isNotEmpty) ...<Widget>[
                  AppSpacing.h4,
                  Text(message, style: AppTextStyles.caption11(AppColors.textSecondary)),
                ],
              ],
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: Text(context.l10n.t('retry')),
            ),
        ],
      ),
    );
  }
}

/// One parcel on the auction: what it is, where it goes, what it pays.
class _JobCard extends StatelessWidget {
  const _JobCard({
    required this.shipment,
    required this.busy,
    required this.onAccept,
    required this.onReject,
    required this.onDetails,
  });

  final Shipment shipment;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return AppCard(
      key: ValueKey<String>('delivery-agent-job-${shipment.id}'),
      onTap: onDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _ServiceChip(shipment: shipment),
              AppSpacing.w4,
              _PaymentChip(shipment: shipment),
              const Spacer(),
              // The price is the one thing a courier reads at a traffic light, so
              // it is the largest element on the card and carries its own colour,
              // taken from the theme's palette so it stays legible in every theme
              // the owner ships.
              Text(
                Numbers.money(shipment.price),
                key: ValueKey<String>('delivery-agent-price-${shipment.id}'),
                style: AppTextStyles.h2(AppColors.success),
              ),
            ],
          ),
          AppSpacing.h8,
          _PlaceLine(icon: Icons.trip_origin_rounded, text: shipment.from.label),
          AppSpacing.h4,
          _PlaceLine(icon: Icons.place_rounded, text: shipment.to.label),
          AppSpacing.h4,
          _PlaceLine(
            icon: Icons.inventory_2_rounded,
            text: '${shipment.size.label} • ${shipment.size.description}',
          ),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Expanded(
                child: AppButton(
                  key: ValueKey<String>('delivery-agent-accept-${shipment.id}'),
                  label: l10n.t('deliveryAgentAccept'),
                  loading: busy,
                  onPressed: busy ? null : onAccept,
                ),
              ),
              AppSpacing.w8,
              TextButton.icon(
                key: ValueKey<String>('delivery-agent-reject-${shipment.id}'),
                onPressed: busy ? null : onReject,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: Text(l10n.t('deliveryAgentReject')),
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One parcel he is carrying, with its next action on it.
class _MyJobCard extends StatelessWidget {
  const _MyJobCard({
    required this.shipment,
    required this.busy,
    required this.onOpen,
    required this.onNext,
    required this.onCancelJob,
    required this.onDetails,
  });

  final Shipment shipment;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onNext;
  final VoidCallback onCancelJob;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    // A parcel on its way back has no next action of his: it waits for the
    // sender, so the card says that instead of offering a delivery.
    // The four steps in the courier's own voice: «استلمت» → «في الطريق» →
    // «قربت أوصل» → «سلّمت». Same words on the card and on the sheet, because a
    // button that changes its name between two screens is two buttons to him.
    final String nextLabel = shipment.isReturning
        ? l10n.t('shipReturnTitle')
        : shipment.awaitsPickup
            ? (shipment.awaitsWalletPayment
                ? l10n.t('deliveryAgentNextPay')
                : l10n.t('deliveryAgentNextPickup'))
            : switch (shipment.status) {
                ShipmentStatus.pickedUp => l10n.t('deliveryAgentNextInTransit'),
                ShipmentStatus.inTransit => l10n.t('deliveryAgentNextOutForDelivery'),
                _ => l10n.t('deliveryAgentNextDeliver'),
              };
    return AppCard(
      key: ValueKey<String>('delivery-agent-my-job-${shipment.id}'),
      onTap: onDetails,
      borderColor: AppColors.primary.withValues(alpha: 0.25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              ShipStatusBadge(shipment.status, compact: true),
              AppSpacing.w4,
              _ServiceChip(shipment: shipment),
              const Spacer(),
              // The price is the largest thing on the card: it is the reason he
              // takes the job, and at h3 it sat at the same size as the button.
              Text(
                Numbers.money(shipment.price),
                style: AppTextStyles.h2(AppColors.success),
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
              Expanded(
                child: AppButton(
                  key: ValueKey<String>('delivery-agent-next-${shipment.id}'),
                  label: nextLabel,
                  loading: busy,
                  onPressed: busy ? null : onNext,
                ),
              ),
              AppSpacing.w8,
              TextButton(
                key: ValueKey<String>('delivery-agent-open-${shipment.id}'),
                onPressed: onOpen,
                child: Text(l10n.t('deliveryAgentOpenJob')),
              ),
            ],
          ),
          // Only before the parcel is in his hands: after pickup, putting it
          // down is abandoning somebody's parcel, not a button.
          if (shipment.status.isLive && !shipment.isReturning)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: ValueKey<String>('delivery-agent-cancel-${shipment.id}'),
                onPressed: busy ? null : onCancelJob,
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: Text(l10n.t('deliveryAgentCancelJob')),
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              ),
            ),
        ],
      ),
    );
  }
}

/// توصيل vs شحن, from the palette's own pair so the board stays readable in
/// every theme. «أكل بيتي» is a kitchen order, not a shipment, and is not on this
/// board at all — painting a chip for it here would promise a job list that does
/// not exist.
class _ServiceChip extends StatelessWidget {
  const _ServiceChip({required this.shipment});

  final Shipment shipment;

  @override
  Widget build(BuildContext context) {
    final bool freight = shipment.tier != RideTier.intra;
    final Color foreground = freight ? AppColors.interFg : AppColors.intraFg;
    final Color background = freight ? AppColors.interBg : AppColors.intraBg;
    return Container(
      key: ValueKey<String>('delivery-agent-service-${shipment.id}'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadius.pillAll,
        border: Border.all(color: foreground.withValues(alpha: 0.3)),
      ),
      child: Text(
        freight ? context.l10n.t('deliveryAgentServiceShipping') : context.l10n.t('deliveryAgentServiceDelivery'),
        style: AppTextStyles.micro9Bold(foreground),
      ),
    );
  }
}

class _PaymentChip extends StatelessWidget {
  const _PaymentChip({required this.shipment});

  final Shipment shipment;

  @override
  Widget build(BuildContext context) {
    final bool cod = shipment.paymentChannel == ShipmentPaymentChannel.cod;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: 3),
      // The same weight as the service chip beside it: a fact about the money
      // is not a lesser fact than the service type, and on a pale wash it read
      // as disabled next to it. Amber is the board's money colour.
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: AppRadius.pillAll,
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
      ),
      child: Text(
        cod ? context.l10n.t('deliveryAgentCashOnDelivery') : context.l10n.t('deliveryAgentWalletParcel'),
        style: AppTextStyles.micro9Bold(AppColors.warning),
      ),
    );
  }
}

class _SwipeRejectBackground extends StatelessWidget {
  const _SwipeRejectBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: AlignmentDirectional.centerEnd,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.danger,
        borderRadius: AppRadius.lgAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.close_rounded, color: AppColors.onDanger, size: 20),
          AppSpacing.w8,
          Text(
            context.l10n.t('deliveryAgentReject'),
            style: AppTextStyles.label14Strong(AppColors.onDanger),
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

/// The whole job, opened by tapping the card: who sends it, who receives it,
/// where it goes, what it pays, and the two decisions.
class _JobDetailsSheet extends StatelessWidget {
  const _JobDetailsSheet({
    required this.shipment,
    required this.available,
    required this.onAccept,
    required this.onReject,
    required this.onOpen,
    required this.onPickup,
    required this.onCancelJob,
  });

  final Shipment shipment;
  final bool available;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onOpen;
  final VoidCallback onPickup;
  final VoidCallback onCancelJob;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final bool cod = shipment.paymentChannel == ShipmentPaymentChannel.cod;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(l10n.t('deliveryAgentDetails'), style: AppTextStyles.h3()),
                const Spacer(),
                Text(Numbers.money(shipment.price), style: AppTextStyles.h2(AppColors.success)),
              ],
            ),
            AppSpacing.h12,
            Row(
              children: <Widget>[
                _ServiceChip(shipment: shipment),
                AppSpacing.w4,
                _PaymentChip(shipment: shipment),
                AppSpacing.w4,
                if (!available) ShipStatusBadge(shipment.status, compact: true),
              ],
            ),
            AppSpacing.h16,
            _DetailRow(icon: Icons.trip_origin_rounded, label: shipment.from.label),
            AppSpacing.h8,
            _DetailRow(icon: Icons.place_rounded, label: shipment.to.label),
            AppSpacing.h8,
            _DetailRow(
              icon: Icons.inventory_2_rounded,
              label: '${shipment.size.label} • ${shipment.size.description}',
            ),
            if (shipment.senderName.isNotEmpty || shipment.senderPhone.isNotEmpty) ...<Widget>[
              AppSpacing.h16,
              _DetailBlock(
                title: l10n.t('deliveryAgentSender'),
                name: shipment.senderName,
                phone: shipment.senderPhone,
              ),
            ],
            if (shipment.recipientName.isNotEmpty || shipment.recipientPhone.isNotEmpty) ...<Widget>[
              AppSpacing.h16,
              _DetailBlock(
                title: l10n.t('deliveryAgentRecipient'),
                name: shipment.recipientName,
                phone: shipment.recipientPhone,
              ),
            ],
            if (shipment.building.isNotEmpty ||
                shipment.floor.isNotEmpty ||
                shipment.apartment.isNotEmpty) ...<Widget>[
              AppSpacing.h16,
              _DetailRow(
                icon: Icons.home_outlined,
                label: <String>[
                  if (shipment.building.isNotEmpty) '${shipment.building}',
                  if (shipment.floor.isNotEmpty) '${shipment.floor}',
                  if (shipment.apartment.isNotEmpty) '${shipment.apartment}',
                ].join(' • '),
              ),
            ],
            if (shipment.deliveryNotes.isNotEmpty) ...<Widget>[
              AppSpacing.h16,
              Text(l10n.t('deliveryAgentDeliveryNotes'), style: AppTextStyles.label14(AppColors.textPrimary)),
              AppSpacing.h4,
              Text(shipment.deliveryNotes, style: AppTextStyles.body13()),
            ],
            AppSpacing.h16,
            _DetailRow(
              icon: cod ? Icons.payments_rounded : Icons.account_balance_wallet_rounded,
              label: cod
                  ? l10n.t('deliveryAgentCashOnDelivery')
                  : l10n.t('deliveryAgentWalletParcel'),
            ),
            AppSpacing.h24,
            if (available)
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppButton(
                      key: ValueKey<String>('delivery-agent-sheet-accept-${shipment.id}'),
                      label: l10n.t('deliveryAgentAccept'),
                      onPressed: onAccept,
                    ),
                  ),
                  AppSpacing.w8,
                  TextButton.icon(
                    key: ValueKey<String>('delivery-agent-sheet-reject-${shipment.id}'),
                    onPressed: onReject,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: Text(l10n.t('deliveryAgentReject')),
                    style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  ),
                ],
              )
            else
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppButton(
                      key: ValueKey<String>('delivery-agent-sheet-open-${shipment.id}'),
                      label: shipment.awaitsPickup && !shipment.awaitsWalletPayment
                          ? l10n.t('deliveryAgentNextPickup')
                          : shipment.status == ShipmentStatus.pickedUp
                              ? l10n.t('deliveryAgentNextInTransit')
                              : shipment.status == ShipmentStatus.inTransit
                                  ? l10n.t('deliveryAgentNextOutForDelivery')
                                  : l10n.t('deliveryAgentOpenJob'),
                      onPressed: shipment.awaitsPickup && !shipment.awaitsWalletPayment
                          ? onPickup
                          : onOpen,
                    ),
                  ),
                  if (shipment.status.isLive && !shipment.isReturning) ...<Widget>[
                    AppSpacing.w8,
                    TextButton.icon(
                      key: ValueKey<String>('delivery-agent-sheet-cancel-${shipment.id}'),
                      onPressed: onCancelJob,
                      icon: const Icon(Icons.undo_rounded, size: 18),
                      label: Text(l10n.t('deliveryAgentCancelJob')),
                      style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 16, color: AppColors.textSecondary),
        AppSpacing.w8,
        Expanded(child: Text(label, style: AppTextStyles.body13())),
      ],
    );
  }
}

class _DetailBlock extends StatelessWidget {
  const _DetailBlock({required this.title, required this.name, required this.phone});

  final String title;
  final String name;
  final String phone;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: AppTextStyles.label14(AppColors.textPrimary)),
        if (name.isNotEmpty) Text(name, style: AppTextStyles.body13()),
        // The number is deliberately absent: it belongs to the other party, and
        // this block is read at a door with somebody standing next to you.
      ],
    );
  }
}

import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../order_call/presentation/order_call_button.dart';
import '../../order_chat/domain/order_chat_models.dart';
import '../../order_chat/presentation/order_chat_screen.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/services/image_compressor.dart' as compressor;

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/trip_timeline.dart';
import '../domain/entities/shipment_models.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../data/shipment_repository.dart';
import '../../../core/services/captain_action_queue.dart';
import '../providers/shipment_providers.dart';
import 'cancel_route_sheet.dart';
import 'shipment_feedback.dart';
import 'widgets/ship_map.dart';
import 'widgets/ship_status_badge.dart';
import '../../../core/format/numbers.dart';

/// `/ship/tracking/:id` — live shipment, checkpoints, carrier and proof.
///
/// The checkpoint list is tier-aware: an `intra` parcel shows three steps, a
/// freight shipment shows all six (`pending → … → delivered`).
class ShipTrackingScreen extends ConsumerStatefulWidget {
  const ShipTrackingScreen({super.key, required this.shipmentId});

  static const String screenKey = 'ship-tracking-screen';

  final String shipmentId;

  @override
  ConsumerState<ShipTrackingScreen> createState() => _ShipTrackingScreenState();
}

class _ShipTrackingScreenState extends ConsumerState<ShipTrackingScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    // Live: realtime stream when `realtime_enabled` is on, 3-second poll
    // otherwise or after a channel error (DEBT-013).
    final AsyncValue<Shipment?> async = ref.watch(shipmentLiveProvider(widget.shipmentId));

    return Scaffold(
      key: const ValueKey<String>(ShipTrackingScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('تتبع الشحنة'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: <Widget>[
          // The conversation on this shipment, for the sender and the carrier
          // alike: this one screen is both of theirs, and the database decides
          // which half each of them reads.
          IconButton(
            key: const ValueKey<String>('ship-tracking-chat'),
            tooltip: context.l10n.t('orderChatOpen'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => OrderChatScreen(
                  kind: OrderChatKind.shipment,
                  orderId: widget.shipmentId,
                ),
              ),
            ),
            icon: const Icon(Icons.forum_rounded, size: 21),
          ),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 4, height: 88),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل الشحنة.',
            onRetry: () => ref.invalidate(shipmentLiveProvider(widget.shipmentId)),
          ),
          data: (Shipment? shipment) {
            if (shipment == null) {
              return const EmptyState(
                title: 'لا توجد شحنة بهذا المعرّف',
                message: 'قد تكون أُلغيت أو تم تسليمها.',
                icon: Icons.local_shipping_outlined,
              );
            }
            return _body(shipment);
          },
        ),
      ),
    );
  }

  Widget _body(Shipment shipment) {
    final String? uid = ref.watch(currentUserProvider)?.id;
    final bool isCarrier = uid != null && shipment.carrierId.isNotEmpty && shipment.carrierId == uid;
    final bool isSender = uid != null && shipment.riderId.isNotEmpty && shipment.riderId == uid;
    return ListView(
      padding: AppSpacing.page,
      children: <Widget>[
        ShipMap(from: shipment.from, to: shipment.to, carrier: shipment.carrier, height: 240),
        AppSpacing.h16,
        // A delivered parcel is a closed order, and the screen says so instead of
        // leaving the last step to be inferred from the badge.
        if (shipment.status == ShipmentStatus.delivered) ...<Widget>[
          _ClosedCard(shipment: shipment),
          AppSpacing.h16,
        ],
        const _PendingActionsBanner(),
        AppSpacing.h16,
        _SettlementCard(shipment: shipment),
        // A parcel on its way back: the sender confirms he has it, and that is
        // what returns it to the pool and gives the courier his money.
        if (shipment.isReturning) ...<Widget>[
          AppSpacing.h16,
          _ReturnCard(
            shipment: shipment,
            canConfirm: isSender,
            busy: _busy,
            onConfirm: () => _confirmReturn(shipment),
          ),
        ],
        // The courier's cancel, wherever he is holding the parcel: before pickup
        // it returns it to the pool, after pickup it opens the return or closes
        // the order (RPC 20270164 decides which).
        if (isCarrier && shipment.status.isLive && !shipment.isReturning) ...<Widget>[
          AppSpacing.h8,
          SecondaryButton(
            key: const ValueKey<String>('ship-courier-cancel'),
            label: context.l10n.t('deliveryAgentCancelJob'),
            icon: Icons.undo_rounded,
            onPressed: _busy ? null : () => _cancelAsCourier(shipment),
          ),
        ],
        AppSpacing.h16,
        _ContactsCard(shipment: shipment, isCarrier: isCarrier),
        AppSpacing.h16,
        AppCard(
          semanticLabel: 'حالة الشحنة',
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      shipment.vehicleLabel.isEmpty ? 'شحنة' : shipment.vehicleLabel,
                      style: AppTextStyles.h4(AppColors.textPrimary),
                    ),
                    if (shipment.declaredValue > 0) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        'قيمة الشحنة: ${shipment.declaredValue.fmt(0)} ج',
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    ],
                    const SizedBox(height: 4),
                    ShipStatusBadge(
                      shipment.status,
                      key: const ValueKey<String>('ship-status'),
                    ),
                  ],
                ),
              ),
              Text(
                '${shipment.price.fmt(0)} ج',
                key: const ValueKey<String>('ship-price'),
                style: AppTextStyles.h2(AppColors.primaryDeep),
              ),
            ],
          ),
        ),
        if (shipment.isScheduled) ...<Widget>[
          AppSpacing.h12,
          AppCard(
            key: const ValueKey<String>('ship-scheduled'),
            semanticLabel: 'موعد الاستلام المجدول',
            child: Row(
              children: <Widget>[
                Icon(Icons.event_rounded, size: 18, color: AppColors.primary),
                AppSpacing.w12,
                Text(
                  'موعد الاستلام: ${_dateTime(shipment.scheduledAt)}',
                  style: AppTextStyles.body13(),
                ),
              ],
            ),
          ),
        ],
        if (shipment.carrier != null) ...<Widget>[
          AppSpacing.h16,
          _CarrierCard(shipment: shipment),
        ],
        AppSpacing.h16,
        AppCard(
          semanticLabel: 'مراحل الشحنة',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('مراحل الشحنة', style: AppTextStyles.h4(AppColors.textPrimary)),
              AppSpacing.h12,
              TripTimeline(
                key: const ValueKey<String>('ship-timeline'),
                steps: _steps(shipment),
              ),
            ],
          ),
        ),
        if (shipment.hasProof) ...<Widget>[
          AppSpacing.h16,
          _ProofCard(shipment: shipment),
        ],
        AppSpacing.h16,
        SecondaryButton(
          key: const ValueKey<String>('ship-support'),
          label: 'تواصل مع الدعم',
          icon: Icons.support_agent_rounded,
          onPressed: () => GoRouter.of(context)
              .push<void>(AppRoutes.support)
              .then<void>((void _) {}),
        ),
        if (shipment.canCancel) ...<Widget>[
          AppSpacing.h8,
          SecondaryButton(
            key: const ValueKey<String>('ship-cancel'),
            label: 'إلغاء الشحنة',
            icon: Icons.close_rounded,
            onPressed: _busy ? null : () => _cancel(shipment),
          ),
        ],
        const SizedBox(height: 40),
      ],
    );
  }

  List<TripTimelineStep> _steps(Shipment shipment) {
    final int index = shipment.stepIndex;
    return <TripTimelineStep>[
      for (int i = 0; i < shipment.timeline.length; i++)
        TripTimelineStep(
          label: shipment.timeline[i].label,
          subtitle: shipment.timeline[i].description,
          time: _time(shipment.timeOf(shipment.timeline[i])),
          done: index > i || shipment.status == ShipmentStatus.delivered,
          active: index == i && shipment.status != ShipmentStatus.delivered,
        ),
    ];
  }

  /// Through [Dates], not `toString().padLeft`: the clock obeys the same number
  /// setting as the price, so a screen cannot print ٥٥ beside 22:39.
  String? _time(DateTime? value) {
    if (value == null) return null;
    return Dates.clock24(value);
  }

  String _dateTime(DateTime? value) {
    if (value == null) return '—';
    return '${Dates.dateShort(value)} — ${_time(value)}';
  }

  Future<void> _cancel(Shipment shipment) async {
    final bool ok = await ConfirmationDialog.show(
      context,
      title: 'إلغاء الشحنة',
      message: 'هل تريد إلغاء الشحنة؟ قد تُحتسب رسوم إلغاء بعد استلام الناقل.',
      confirmLabel: context.l10n.t('rideCancelYes'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(shipmentRepositoryProvider)
          .cancelShipment(shipment.id, reason: 'ألغى العميل');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: ValueKey<String>('ship-cancel-done'),
          content: Text('تم إلغاء الشحنة'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The courier's cancel. His shape (أ): two buttons at the moment he taps —
  /// «رجّع الشحنة» or «ألغى وتحمّل القيمة» — and the function decides what each
  /// one does to the row and to the money.
  Future<void> _cancelAsCourier(Shipment shipment) async {
    final AppLocalizations l10n = context.l10n;
    final bool paidFromWallet =
        shipment.paymentStatus == ShipmentPaymentStatus.paidToPlatform &&
            shipment.paymentChannel == ShipmentPaymentChannel.wallet;
    final CancelChoice? choice = await showCancelRouteSheet(context, l10n);
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome = await ref
          .read(shipmentRepositoryProvider)
          .cancelAsCourier(shipment.id, route: choice.route, reason: choice.reason);
      if (!mounted) return;
      if (!outcome.ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            key: const ValueKey<String>('ship-cancel-result'),
            content: Text(shipmentRefusalMessage(l10n, outcome.error)),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }
      final String message = switch (outcome.mode) {
        'return' => l10n.t('deliveryAgentReturnOpened'),
        'charged' => l10n.t('deliveryAgentClosedCharged'),
        _ => paidFromWallet
            ? l10n.t('deliveryAgentCancelledRefunded')
            : l10n.t('deliveryAgentCancelled'),
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ship-cancel-result'),
          content: Text(message),
        ),
      );
      if (context.canPop()) context.pop(true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            key: const ValueKey<String>('ship-cancel-result'),
            content: Text(shipmentRefusalMessage(l10n, null)),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The sender confirms the returned parcel is in his hands.
  Future<void> _confirmReturn(Shipment shipment) async {
    final AppLocalizations l10n = context.l10n;
    final bool confirmed = await ConfirmationDialog.show(
      context,
      title: l10n.t('senderConfirmReturnTitle'),
      message: l10n.t('senderConfirmReturnBody'),
      confirmLabel: l10n.t('senderConfirmReturnConfirm'),
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome =
          await ref.read(shipmentRepositoryProvider).confirmReturn(shipment.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ship-return-result'),
          content: Text(
            outcome.ok
                ? l10n.t('senderReturnConfirmed')
                : shipmentRefusalMessage(l10n, outcome.error),
          ),
          backgroundColor: outcome.ok ? null : AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// A parcel on its way back to the sender: what it is waiting for, and the one
/// button that finishes it — the sender's confirmation.
class _ReturnCard extends StatelessWidget {
  const _ReturnCard({
    required this.shipment,
    required this.canConfirm,
    required this.busy,
    required this.onConfirm,
  });

  final Shipment shipment;
  final bool canConfirm;
  final bool busy;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey<String>('ship-return-card'),
      color: AppColors.warning.withValues(alpha: 0.08),
      borderColor: AppColors.warning.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.undo_rounded, size: 20, color: AppColors.warning),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  context.l10n.t('shipReturnTitle'),
                  style: AppTextStyles.label14Strong(AppColors.textPrimary),
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          Text(
            canConfirm
                ? context.l10n.t('shipReturnSenderHint')
                : context.l10n.t('shipReturnCourierHint'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          if (canConfirm) ...<Widget>[
            AppSpacing.h12,
            PrimaryButton(
              key: const ValueKey<String>('ship-return-confirm'),
              label: context.l10n.t('senderConfirmReturnConfirm'),
              icon: Icons.inventory_2_rounded,
              onPressed: busy ? null : onConfirm,
            ),
          ],
        ],
      ),
    );
  }
}

/// The end of the order, stated: delivered, closed, and out of every list.
///
/// The badge and the timeline already say «تم التسليم», but the screen used to
/// look exactly like a live one — the last thing a courier saw after delivering
/// was the same page he had before. This card is the close, and its button is
/// the way back to the board, where the parcel no longer appears.
class _ClosedCard extends StatelessWidget {
  const _ClosedCard({required this.shipment});

  final Shipment shipment;

  @override
  Widget build(BuildContext context) {
    final bool delivered = shipment.status == ShipmentStatus.delivered;
    final Color tone = delivered ? AppColors.success : AppColors.danger;
    return AppCard(
      key: const ValueKey<String>('ship-closed-card'),
      color: tone.withValues(alpha: 0.08),
      borderColor: tone.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                delivered ? Icons.task_alt_rounded : Icons.cancel_rounded,
                color: tone,
                size: 20,
              ),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  delivered ? context.l10n.t('shipClosedTitle') : shipment.status.label,
                  style: AppTextStyles.label14Strong(AppColors.textPrimary),
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          Text(
            context.l10n.t('shipClosedHint'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h12,
          SecondaryButton(
            key: const ValueKey<String>('ship-closed-back'),
            label: context.l10n.t('shipBackToJobs'),
            icon: Icons.arrow_back_rounded,
            onPressed: () {
              if (context.canPop()) context.pop(true);
            },
          ),
        ],
      ),
    );
  }
}

/// Settlement state (0054): the COD amount, the captain's payment grace or the
/// «paid to platform» confirmation.
///
/// The countdown is computed at build time instead of from a periodic timer: the
/// shipment stream already re-emits every few seconds (realtime or the 3-second
/// poll), so a timer would only add a leak and make widget tests never settle.
class _SettlementCard extends ConsumerStatefulWidget {
  const _SettlementCard({required this.shipment});

  final Shipment shipment;

  @override
  ConsumerState<_SettlementCard> createState() => _SettlementCardState();
}

class _SettlementCardState extends ConsumerState<_SettlementCard> {
  bool _busy = false;

  bool get _isCaptain =>
      ref.watch(currentUserProvider)?.id == widget.shipment.carrierId &&
      widget.shipment.carrierId.isNotEmpty;

  @override
  void initState() {
    super.initState();
    Connectivity().onConnectivityChanged.listen((_) => _flushQueue());
  }

  Future<bool> _isOnline() async {
    final List<ConnectivityResult> r = await Connectivity().checkConnectivity();
    return r.any((ConnectivityResult x) => x != ConnectivityResult.none);
  }

  /// Every list that carries this parcel is stale the moment it moves: the
  /// auction board, the courier's own jobs, and the rider's current shipment.
  /// Invalidating them here is what makes a delivered parcel leave the board
  /// instead of waiting for a rebuild that may never come.
  void _refreshLists() {
    ref.invalidate(availableShipmentsProvider);
    ref.invalidate(myShipmentsProvider);
    ref.invalidate(currentShipmentProvider);
  }

  Future<void> _flushQueue() async {
    if (!(await _isOnline())) return;
    final List<PendingCaptainAction> pending =
        await CaptainActionQueue.instance.all();
    if (pending.isEmpty) {
      return;
    }
    final repo = ref.read(shipmentRepositoryProvider);
    final SupabaseClient? client = ref.read(supabaseClientProvider);
    for (final PendingCaptainAction a in pending) {
      try {
        switch (a.op) {
          case 'pickup':
            await repo.pickupShipment(a.shipmentId);
            break;
          case 'collect_cod':
            await repo.collectCod(a.shipmentId);
            break;
          case 'deliver':
            String? proofPath = a.proofLocalPath;
            if (proofPath != null && client != null) {
              final bool isLocalFile = !proofPath.startsWith('http') &&
                  !proofPath.contains('://') &&
                  File(proofPath).existsSync();
              if (isLocalFile) {
                // proofLocalPath is a local file path; upload it now.
                final bytes = await _readFileBytes(proofPath);
                final ext = proofPath.split('.').last.toLowerCase();
                final mime = compressor.mimeTypeForExtension(ext);
                final uid = client.auth.currentUser?.id ?? '';
                final path =
                    '$uid/${a.shipmentId}-${DateTime.now().millisecondsSinceEpoch}.$ext';
                await client.storage.from('shipment-proofs').uploadBinary(
                      path,
                      bytes,
                      fileOptions: FileOptions(contentType: mime, upsert: true),
                    );
                proofPath = path;
              }
              // Otherwise proofLocalPath is already a storage path; use as-is.
            }
            await repo.deliverShipment(a.shipmentId, proofPhotoUrl: proofPath);
            break;
        }
        await CaptainActionQueue.instance.remove(a.id);
      } catch (_) {
        // Leave it queued for the next attempt.
      }
    }
  }

  Future<Uint8List> _readFileBytes(String path) async {
    final file = File(path);
    return file.readAsBytes();
  }

  @override
  Widget build(BuildContext context) {
    final Shipment shipment = widget.shipment;
    final ShipmentPaymentStatus status = shipment.paymentStatus;

    // Pickup comes first: a captain who has just paid for (or is about to
    // collect) a parcel confirms they have it in hand before delivery. The
    // accepted step (`assigned`) is still "not picked up yet", so the button has
    // to be here in both stages or it disappears the moment he accepts.
    if (_isCaptain &&
        shipment.carrierId.isNotEmpty &&
        shipment.awaitsPickup &&
        (status == ShipmentPaymentStatus.paidToPlatform ||
            status == ShipmentPaymentStatus.codToCarrier)) {
      return AppCard(
        key: const ValueKey<String>('ship-payment-banner'),
        semanticLabel: 'استلام الشحنة',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.inventory_2_rounded, size: 18, color: AppColors.info),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    'أكد استلامك للشحنة من نقطة الانطلاق.',
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            AppSpacing.h12,
            PrimaryButton(
              key: const ValueKey<String>('ship-pickup-now'),
              label: context.l10n.t('deliveryAgentNextPickup'),
              icon: Icons.inventory_2_rounded,
              onPressed: _busy ? null : () => _pickup(shipment),
            ),
          ],
        ),
      );
    }

    if (status == ShipmentPaymentStatus.codToCarrier) {
      return AppCard(
        key: const ValueKey<String>('ship-payment-banner'),
        semanticLabel: 'الدفع عند الاستلام',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.payments_rounded, size: 18, color: AppColors.success),
                AppSpacing.w8,
                Text(
                  'الدفع عند الاستلام: ${shipment.collectOnDelivery.fmt(0)} ج',
                  style: AppTextStyles.body13(),
                ),
              ],
            ),
            AppSpacing.h8,
            Text(
              _isCaptain
                  ? 'استلم المبلغ من المستلم ثم اضغط «تم التسليم واستلمت».'
                  : 'سيدفع المستلم ${shipment.collectOnDelivery.fmt(0)} ج للمندوب عند التسليم.',
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            if (_isCaptain && shipment.readyForHandover) ...<Widget>[
              AppSpacing.h12,
              PrimaryButton(
                key: const ValueKey<String>('ship-cod-collect'),
                label: 'تم التسليم واستلمت ${shipment.collectOnDelivery.fmt(0)} ج',
                onPressed: _busy ? null : () => _collect(shipment),
              ),
            ],
          ],
        ),
      );
    }

    if (status == ShipmentPaymentStatus.pending && shipment.paymentChannel == ShipmentPaymentChannel.wallet) {
      final DateTime? deadline = shipment.paymentDeadline;
      final Duration? remaining = deadline?.difference(DateTime.now());
      final String countdown = remaining == null
          ? ''
          : remaining.isNegative
              ? 'انتهت المهلة — ستعود الشحنة للمزاد'
              : 'متبقٍ ${remaining.inMinutes} دقيقة';
      if (!_isCaptain) {
        return AppCard(
          key: const ValueKey<String>('ship-payment-banner'),
          child: Row(
            children: <Widget>[
              Icon(Icons.schedule_rounded, size: 18, color: AppColors.warning),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  'بانتظار دفع الكابتن لقيمة الشحنة.',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ),
            ],
          ),
        );
      }
      return AppCard(
        key: const ValueKey<String>('ship-payment-banner'),
        semanticLabel: 'مهلة دفع الشحنة',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'مهلة الدفع: $countdown',
              key: const ValueKey<String>('ship-payment-countdown'),
              style: AppTextStyles.h4(AppColors.danger),
            ),
            AppSpacing.h8,
            // What is wrong, in his words, and the way out of it. A courier with
            // no balance used to meet a countdown and a dead end: the banner
            // named the deadline and never the problem, and there was no door to
            // the wallet from here.
            Text(
              '${context.l10n.t('shipPayWalletShort')} ${shipment.price.fmt(0)} ج. '
              '${context.l10n.t('shipPayWalletShortHint')}',
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h12,
            PrimaryButton(
              key: const ValueKey<String>('ship-pay-now'),
              label: 'ادفع الآن من المحفظة',
              onPressed: _busy ? null : () => _pay(shipment),
            ),
            AppSpacing.h8,
            TextButton.icon(
              key: const ValueKey<String>('ship-pay-topup'),
              onPressed: () => context.push(AppRoutes.walletTopUp),
              icon: const Icon(Icons.add_card_rounded, size: 18),
              label: Text(context.l10n.t('shipPayTopUp')),
            ),
          ],
        ),
      );
    }

    if (status == ShipmentPaymentStatus.paidToPlatform ||
        status == ShipmentPaymentStatus.codCollected) {
      return AppCard(
        key: const ValueKey<String>('ship-payment-banner'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.verified_rounded, size: 18, color: AppColors.success),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    status == ShipmentPaymentStatus.codCollected
                        ? 'تم تحصيل ${shipment.collectOnDelivery.fmt(0)} ج نقدًا وعمولة المنصة ${(shipment.platformFee ?? 0).fmt(0)} ج.'
                        : 'قيمة الشحنة مدفوعة للمنصة.',
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            if (_isCaptain &&
                status == ShipmentPaymentStatus.paidToPlatform &&
                shipment.readyForHandover) ...<Widget>[
              AppSpacing.h12,
              PrimaryButton(
                key: const ValueKey<String>('ship-deliver-now'),
                label: 'تم التسليم',
                icon: Icons.check_circle_rounded,
                onPressed: _busy ? null : () => _deliver(shipment),
              ),
            ],
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Future<void> _pay(Shipment shipment) async {
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome =
          await ref.read(shipmentRepositoryProvider).payShipment(shipment.id);
      if (!mounted) return;
      if (outcome.ok) _refreshLists();
      final String message = outcome.ok
          ? 'تم دفع قيمة الشحنة من محفظتك'
          : shipmentRefusalMessage(context.l10n, outcome.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), key: const ValueKey<String>('ship-pay-result')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _collect(Shipment shipment) async {
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome =
          await ref.read(shipmentRepositoryProvider).collectCod(shipment.id);
      if (!mounted) return;
      if (outcome.ok) {
        _refreshLists();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            key: ValueKey<String>('ship-cod-result'),
            content: Text('تم تسجيل التسليم والتحصيل'),
          ),
        );
        // The order is closed: hand the courier back to the board, which no
        // longer lists it, instead of leaving him on a finished page.
        if (context.canPop()) context.pop(true);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ship-cod-result'),
          content: Text(shipmentRefusalMessage(context.l10n, outcome.error)),
          backgroundColor: AppColors.danger,
        ),
      );
    } catch (error) {
      if (await _isOnline()) rethrow;
      await CaptainActionQueue.instance.enqueue(PendingCaptainAction(
        id: 'collect-${shipment.id}-${DateTime.now().millisecondsSinceEpoch}',
        op: 'collect_cod',
        shipmentId: shipment.id,
        createdAt: DateTime.now(),
      ));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الإجراء — سيُرسل عند عودة الاتصال')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickup(Shipment shipment) async {
    final bool confirmed = await ConfirmationDialog.show(
      context,
      title: 'تأكيد الاستلام',
      message: 'هل استلمت الشحنة من نقطة الانطلاق؟',
      confirmLabel: 'نعم، تم الاستلام',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome =
          await ref.read(shipmentRepositoryProvider).pickupShipment(shipment.id);
      if (!mounted) return;
      if (outcome.ok) _refreshLists();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ship-pickup-result'),
          content: Text(
            outcome.ok
                ? context.l10n.t('deliveryAgentPickupDone')
                : shipmentRefusalMessage(context.l10n, outcome.error),
          ),
          backgroundColor: outcome.ok ? null : AppColors.danger,
        ),
      );
    } catch (error) {
      if (await _isOnline()) rethrow;
      await CaptainActionQueue.instance.enqueue(PendingCaptainAction(
        id: 'pickup-${shipment.id}-${DateTime.now().millisecondsSinceEpoch}',
        op: 'pickup',
        shipmentId: shipment.id,
        createdAt: DateTime.now(),
      ));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الإجراء — سيُرسل عند عودة الاتصال')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deliver(Shipment shipment) async {
    final bool confirmed = await ConfirmationDialog.show(
      context,
      title: 'تأكيد التسليم',
      message: 'هل تم تسليم الشحنة للمستلم؟',
      confirmLabel: 'نعم، تم التسليم',
    );
    if (!confirmed || !mounted) return;

    // Proof of delivery: a photo is offered first because it is what settles a
    // dispute, but it is not a wall. `captain_deliver_shipment` accepts a null
    // proof, and the web build has no camera — a mandatory photo there is how a
    // parcel stays open forever. In demo mode (no Supabase client) the demo
    // proof path is used so tests and offline demos keep working.
    final SupabaseClient? client = ref.read(supabaseClientProvider);
    String? proofPath;
    if (client != null) {
      // Lock the button while the picker/upload is in flight so a second tap
      // cannot start a parallel upload.
      setState(() => _busy = true);
      final _ProofChoice? choice = await _pickProofChoice();
      if (choice == null || !mounted) {
        setState(() => _busy = false);
        return;
      }
      if (choice != _ProofChoice.none) {
        XFile? picked;
        try {
          picked = await ImagePicker().pickImage(
            source: choice == _ProofChoice.camera ? ImageSource.camera : ImageSource.gallery,
            imageQuality: 82,
            maxWidth: 1600,
          );
        } catch (_) {
          // No camera on this device (the web build): fall through to the
          // message below instead of dying on an unsupported source.
          picked = null;
        }
        if (picked == null) {
          if (mounted) {
            setState(() => _busy = false);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(context.l10n.t('shipProofPickFailed')),
                action: SnackBarAction(
                  label: context.l10n.t('retry'),
                  onPressed: () => _deliver(shipment),
                ),
              ),
            );
          }
          return;
        }
        final XFile file = picked;

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('جاري رفع صورة التسليم...')),
          );
        }
        try {
          final compressor.CompressedImage compressed = await compressor.compressForUpload(file);
          final Uint8List bytes = compressed.bytes;
          final String ext = compressed.extension;
          final String mime = compressed.mimeType;
          final String uid = client.auth.currentUser?.id ?? '';
          final String path =
              '$uid/${shipment.id}-${DateTime.now().millisecondsSinceEpoch}.$ext';
          await client.storage.from('shipment-proofs').uploadBinary(
                path,
                bytes,
                fileOptions: FileOptions(contentType: mime, upsert: true),
              );
          proofPath = path;
        } catch (error) {
          if (!(await _isOnline())) {
            await CaptainActionQueue.instance.enqueue(PendingCaptainAction(
              id: 'deliver-${shipment.id}-${DateTime.now().millisecondsSinceEpoch}',
              op: 'deliver',
              shipmentId: shipment.id,
              proofLocalPath: file.path,
              createdAt: DateTime.now(),
            ));
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('تم حفظ الإجراء — سيُرسل عند عودة الاتصال')),
              );
            }
            if (mounted) setState(() => _busy = false);
            return;
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('تعذّر رفع صورة التسليم. أعد المحاولة.'),
                action: SnackBarAction(
                  label: context.l10n.t('retry'),
                  onPressed: () => _deliver(shipment),
                ),
              ),
            );
          }
          if (mounted) setState(() => _busy = false);
          return;
        }
      }
    } else {
      proofPath = 'demo://proof/${shipment.id}.jpg';
    }

    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome = await ref
          .read(shipmentRepositoryProvider)
          .deliverShipment(shipment.id, proofPhotoUrl: proofPath);
      if (!mounted) return;
      if (outcome.ok) {
        _refreshLists();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            key: ValueKey<String>('ship-deliver-result'),
            content: Text('تم تسجيل التسليم'),
          ),
        );
        // The order is closed: back to the board, which no longer lists it.
        if (context.canPop()) context.pop(true);
        return;
      }
      // A refusal is a real answer from the database, not a network hiccup:
      // say which one it is («لم تُدفع»، «دفع عند الاستلام»، «لازم استلام أولًا»)
      // instead of a generic failure that hides the step he still owes.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('ship-deliver-result'),
          content: Text(shipmentRefusalMessage(context.l10n, outcome.error)),
          backgroundColor: AppColors.danger,
        ),
      );
    } catch (error) {
      if (!(await _isOnline())) {
        await CaptainActionQueue.instance.enqueue(PendingCaptainAction(
          id: 'deliver-${shipment.id}-${DateTime.now().millisecondsSinceEpoch}',
          op: 'deliver',
          shipmentId: shipment.id,
          proofLocalPath: proofPath,
          createdAt: DateTime.now(),
        ));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم حفظ الإجراء — سيُرسل عند عودة الاتصال')),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              key: const ValueKey<String>('ship-deliver-result'),
              content: Text(shipmentRefusalMessage(context.l10n, null)),
              backgroundColor: AppColors.danger,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<_ProofChoice?> _pickProofChoice() {
    return showModalBottomSheet<_ProofChoice>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('التقاط صورة'),
              onTap: () => Navigator.of(sheetContext).pop(_ProofChoice.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('اختيار من المعرض'),
              onTap: () => Navigator.of(sheetContext).pop(_ProofChoice.gallery),
            ),
            ListTile(
              key: const ValueKey<String>('ship-proof-skip'),
              leading: const Icon(Icons.check_circle_outline_rounded),
              title: Text(context.l10n.t('shipProofSkip')),
              onTap: () => Navigator.of(sheetContext).pop(_ProofChoice.none),
            ),
            AppSpacing.h16,
          ],
        ),
      ),
    );
  }
}

/// What the courier chose on the proof-of-delivery sheet.
enum _ProofChoice { camera, gallery, none }

class _ContactsCard extends StatelessWidget {
  const _ContactsCard({required this.shipment, required this.isCarrier});

  final Shipment shipment;

  /// Whether the person reading this is the one carrying the parcel. It decides
  /// which of the two rows has somebody to reach: the sender reaches the
  /// carrier, the carrier reaches the sender, and nobody needs a button that
  /// rings themselves.
  final bool isCarrier;

  @override
  Widget build(BuildContext context) {
    final bool hasSender = shipment.senderName.isNotEmpty || shipment.senderPhone.isNotEmpty;
    final bool hasRecipient =
        shipment.recipientName.isNotEmpty || shipment.recipientPhone.isNotEmpty;
    final bool hasAddress = shipment.building.isNotEmpty ||
        shipment.apartment.isNotEmpty ||
        shipment.floor.isNotEmpty ||
        shipment.deliveryNotes.isNotEmpty;
    if (!hasSender && !hasRecipient && !hasAddress) return const SizedBox.shrink();
    return AppCard(
      key: const ValueKey<String>('ship-contacts-card'),
      semanticLabel: 'بيانات التسليم للكابتن',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('بيانات التسليم', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          if (hasSender) ...<Widget>[
            Text('المرسل', style: AppTextStyles.h4(AppColors.textPrimary)),
            if (shipment.senderName.isNotEmpty)
              Text(shipment.senderName, style: AppTextStyles.body13(AppColors.textSecondary)),
            if (shipment.senderPhone.isNotEmpty)
              _PhoneRow(
                phone: shipment.senderPhone,
                id: 'sender',
                shipmentId: shipment.id,
                peerRole: OrderChatRole.customer,
                // The sender is reading their own row: no button to call
                // themselves.
                reachable: isCarrier,
              ),
            AppSpacing.h8,
          ],
          if (hasRecipient) ...<Widget>[
            Text('المستلم', style: AppTextStyles.h4(AppColors.textPrimary)),
            if (shipment.recipientName.isNotEmpty)
              Text(shipment.recipientName, style: AppTextStyles.body13(AppColors.textSecondary)),
            if (shipment.recipientPhone.isNotEmpty)
              _PhoneRow(
                phone: shipment.recipientPhone,
                id: 'recipient',
                shipmentId: shipment.id,
                peerRole: OrderChatRole.customer,
                // The recipient is not a party of the shipment: a name and a
                // number on the parcel and no account to call. This row keeps
                // the dialler, and it is the one place left in the app where a
                // number still reaches one.
                reachable: false,
                allowDialler: isCarrier,
              ),
            AppSpacing.h8,
          ],
          Text('عنوان التسليم', style: AppTextStyles.h4(AppColors.textPrimary)),
          Text(
            <String>[
              if (shipment.building.isNotEmpty) 'مبنى ${shipment.building}',
              if (shipment.floor.isNotEmpty) 'دور ${shipment.floor}',
              if (shipment.apartment.isNotEmpty) 'شقة ${shipment.apartment}',
            ].join(' • '),
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
          if (shipment.deliveryNotes.isNotEmpty) ...<Widget>[
            AppSpacing.h4,
            Text(shipment.deliveryNotes, style: AppTextStyles.caption11(AppColors.textTertiary)),
          ],
        ],
      ),
    );
  }
}

/// The captain's quick actions for a delivery contact: call or WhatsApp.
/// Shows queued offline captain actions and lets the user retry them.
class _PendingActionsBanner extends StatefulWidget {
  const _PendingActionsBanner();

  @override
  State<_PendingActionsBanner> createState() => _PendingActionsBannerState();
}

class _PendingActionsBannerState extends State<_PendingActionsBanner> {
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final int c = await CaptainActionQueue.instance.count();
    if (mounted) setState(() => _count = c);
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    return AppCard(
      color: AppColors.warning.withValues(alpha: 0.08),
      child: Row(
        children: <Widget>[
          Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.warning),
          AppSpacing.w8,
          Expanded(
            child: Text(
              '$_count إجراء بانتظار الاتصال',
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () async {
              // Trigger a flush by re-running count; the settlement card owns
              // the real flush, so here we just refresh the count.
              await _refresh();
            },
            child: const Text('تحديث'),
          ),
        ],
      ),
    );
  }
}

class _PhoneRow extends StatelessWidget {
  const _PhoneRow({
    required this.phone,
    required this.id,
    required this.shipmentId,
    required this.peerRole,
    this.reachable = true,
    this.allowDialler = false,
  });

  final String phone;
  final String id;
  final String shipmentId;

  /// Who the two actions reach: the carrier reaches the sender, the sender
  /// reaches the carrier. The recipient row reaches the sender, who is the
  /// party on this shipment.
  final OrderChatRole peerRole;

  /// Whether the other side of this row can be reached in the app.
  final bool reachable;

  /// Whether this row falls back to the dialler. Only true for a person who is
  /// not a party of the order and therefore has nothing to call in the app.
  final bool allowDialler;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: ValueKey<String>('ship-$id-actions'),
      children: <Widget>[
        // The number is not printed: it is the other party's, and a screen is
        // not a private place. The two actions beside it reach them without it.
        Expanded(
          child: Text(
            context.l10n.t('contactWithoutNumber'),
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
        ),
        if (reachable) ...<Widget>[
          OrderCallButton(
            key: ValueKey<String>('ship-$id-call'),
            kind: OrderChatKind.shipment,
            orderId: shipmentId,
            peerRole: peerRole,
            iconOnly: true,
          ),
          AppSpacing.w8,
          IconButton.filledTonal(
            key: ValueKey<String>('ship-$id-whatsapp'),
            tooltip: context.l10n.t('orderChatOpen'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => OrderChatScreen(
                  kind: OrderChatKind.shipment,
                  orderId: shipmentId,
                ),
              ),
            ),
            icon: const Icon(Icons.chat_rounded, size: 18),
          ),
        ] else if (allowDialler)
          IconButton.filledTonal(
            key: ValueKey<String>('ship-$id-call'),
            tooltip: context.l10n.t('callStart'),
            onPressed: () => launchUrl(Uri.parse('tel:$phone')),
            icon: const Icon(Icons.call_rounded, size: 18),
          ),
      ],
    );
  }
}

class _CarrierCard extends StatelessWidget {
  const _CarrierCard({required this.shipment});

  final Shipment shipment;

  @override
  Widget build(BuildContext context) {
    final ShipmentCarrier carrier = shipment.carrier!;
    final String carrierName = carrier.name.trim();
    return AppCard(
      key: const ValueKey<String>('ship-carrier-card'),
      semanticLabel: 'بيانات الناقل ${carrier.name}',
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 24,
                backgroundColor: AppColors.primarySoft,
                backgroundImage:
                    carrier.photoUrl == null ? null : NetworkImage(carrier.photoUrl!),
                child: carrier.photoUrl == null
                    ? Text(
                        carrierName.isEmpty ? 'ن' : carrierName.characters.first,
                        style: AppTextStyles.h3(AppColors.primaryDeep),
                      )
                    : null,
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      carrier.name,
                      style: AppTextStyles.h4(AppColors.textPrimary),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: <Widget>[
                        RatingStars(rating: carrier.rating, size: 14),
                        AppSpacing.w4,
                        Text(
                          carrier.rating.fmt(1),
                          style: AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                        AppSpacing.w8,
                        Text('ناقل معتمد', style: AppTextStyles.micro9(AppColors.textTertiary)),
                      ],
                    ),
                  ],
                ),
              ),
              if (carrier.phone.isNotEmpty)
                IconButton(
                  key: const ValueKey<String>('ship-call'),
                  tooltip: 'اتصال بالناقل',
                  onPressed: () => _call(carrier.phone),
                  icon: Icon(Icons.call_rounded, color: AppColors.primary),
                ),
            ],
          ),
          if (carrier.vehicleLine.isNotEmpty) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(Icons.local_shipping_rounded, size: 16, color: AppColors.textSecondary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    carrier.vehicleLine,
                    style: AppTextStyles.caption11(),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _call(String phone) async {
    final Uri uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }
}

class _ProofCard extends ConsumerStatefulWidget {
  const _ProofCard({required this.shipment});

  final Shipment shipment;

  @override
  ConsumerState<_ProofCard> createState() => _ProofCardState();
}

class _ProofCardState extends ConsumerState<_ProofCard> {
  String? _signedUrl;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    final String? photo = widget.shipment.proofPhotoUrl;
    if (photo == null || photo.isEmpty || photo.startsWith('http') || photo.startsWith('demo://')) {
      return;
    }
    final SupabaseClient? client = ref.read(supabaseClientProvider);
    if (client == null) return;
    setState(() {
      _loading = true;
    });
    try {
      final String url = await client.storage.from('shipment-proofs').createSignedUrl(photo, 3600);
      if (mounted) setState(() => _signedUrl = url);
    } catch (_) {
      // Keep placeholder on failure.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? photo = widget.shipment.proofPhotoUrl;
    final String? display = photo != null && photo.startsWith('http')
        ? photo
        : _signedUrl;
    return AppCard(
      key: const ValueKey<String>('ship-proof-card'),
      semanticLabel: 'إثبات التسليم',
      color: AppColors.success.withValues(alpha: 0.06),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.verified_rounded, size: 18, color: AppColors.success),
              AppSpacing.w8,
              Text('إثبات التسليم', style: AppTextStyles.h4(AppColors.textPrimary)),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 18),
                onPressed: _loading ? null : _resolve,
                tooltip: 'تحديث',
              ),
            ],
          ),
          AppSpacing.h12,
          Container(
            key: const ValueKey<String>('ship-proof-photo'),
            height: 120,
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: AppColors.border),
            ),
            child: display != null
                ? Image.network(
                    display,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => IconButton(
                      icon: const Icon(Icons.refresh_rounded),
                      onPressed: _resolve,
                    ),
                  )
                : _loading
                    ? const Center(child: CircularProgressIndicator())
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(Icons.photo_camera_rounded, size: 30, color: AppColors.textTertiary),
                          const SizedBox(height: 6),
                          Text(
                            'صورة الشحنة عند التسليم',
                            style: AppTextStyles.caption11(AppColors.textSecondary),
                          ),
                        ],
                      ),
          ),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: SecondaryButton(
                  key: const ValueKey<String>('ship-proof-share'),
                  label: 'مشاركة إثبات التسليم',
                  icon: Icons.share_rounded,
                  onPressed: display == null
                      ? null
                      : () async {
                          final Uri uri = Uri.parse(display);
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(uri, mode: LaunchMode.externalApplication);
                          }
                        },
                ),
              ),
            ],
          ),
          if (widget.shipment.requiresSignature) ...<Widget>[
            AppSpacing.h8,
            Container(
              key: const ValueKey<String>('ship-proof-signature'),
              height: 64,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
              alignment: AlignmentDirectional.centerStart,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: AppRadius.mdAll,
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.draw_rounded, size: 20, color: AppColors.textSecondary),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      widget.shipment.proofSignatureUrl == null
                          ? 'توقيع المستلم'
                          : 'توقيع المستلم محفوظ مع الشحنة',
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

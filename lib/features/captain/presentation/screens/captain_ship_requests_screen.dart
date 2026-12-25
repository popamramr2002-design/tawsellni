import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/di/app_providers.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/buttons.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/confirmation_dialog.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../shipping/data/shipment_repository.dart';
import '../../../shipping/domain/delivery_papers.dart';
import '../../../shipping/domain/entities/shipment_models.dart';
import '../../../auth/domain/entities/app_user.dart';
import '../../../auth/presentation/providers/auth_controller.dart';
import '../../../docs/domain/entities/captain_document.dart';
import '../../../shipping/providers/shipment_providers.dart';
import 'captain_ride_requests_screen.dart';
import '../../../../core/format/numbers.dart';
import '../../../order_call/presentation/order_call_button.dart';
import '../../../order_chat/domain/order_chat_models.dart';

/// `/captain/ship-requests` — the shipment auction (migration 0054).
///
/// Every captain sees the same feed: `pending` parcels with no carrier, newest
/// first. Accepting one calls `captain_accept_shipment`, which locks the row
/// (`for update skip locked`) so only the first tap wins; the loser gets
/// «تم إسنادها بالفعل». A wallet parcel whose value fits the captain's balance
/// is paid immediately, otherwise the RPC returns a grace deadline that the
/// tracking screen counts down.
///
/// COD parcels never touch the wallet on acceptance: the recipient pays the
/// captain on delivery, and the platform takes its commission when the captain
/// taps «تم التسليم واستلمت».
class CaptainShipRequestsScreen extends ConsumerStatefulWidget {
  const CaptainShipRequestsScreen({super.key});

  static const String screenKey = 'captain-ship-requests-screen';

  @override
  ConsumerState<CaptainShipRequestsScreen> createState() => _CaptainShipRequestsScreenState();
}

class _CaptainShipRequestsScreenState extends ConsumerState<CaptainShipRequestsScreen> {
  RideRequestFilter _filter = RideRequestFilter.pending;
  bool _busy = false;

  /// Parcels this captain has said «مش عايزها» to. There is no server-side
  /// decline for an unassigned parcel — it belongs to every captain until one
  /// takes it — so this takes it off his list for the session and says so.
  final Set<String> _dismissed = <String>{};

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<List<Shipment>> feed = ref.watch(availableShipmentsProvider);

    return ServiceScaffold(
      serviceId: 'ship_requests',
      isCaptain: true,
      title: l10n.t('captain_ship_requests_title'),
      screenKey: const ValueKey<String>(CaptainShipRequestsScreen.screenKey),
      body: Column(
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s12, AppSpacing.md, 0),
            child: Row(
              children: <Widget>[
                for (final RideRequestFilter value in RideRequestFilter.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                    child: ChoiceChip(
                      key: ValueKey<String>('captain-ship-filter-${value.id}'),
                      label: Text(value.label(l10n)),
                      selected: _filter == value,
                      onSelected: (_) => setState(() => _filter = value),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _filter == RideRequestFilter.pending
                ? feed.when(
                    loading: () => const LoadingSkeleton(itemCount: 3, height: 132),
                    error: (Object error, _) => ErrorState(
                      message: context.l10n.t('captainShipsLoadFailed'),
                      onRetry: () => ref.invalidate(availableShipmentsProvider),
                    ),
                    data: (List<Shipment> shipments) => shipments.isEmpty
                        ? EmptyState(
                            title: l10n.t('captain_ship_empty'),
                            message: l10n.t('captain_ship_empty_hint'),
                            icon: Icons.local_shipping_outlined,
                          )
                        : _feed(shipments),
                  )
                : EmptyState(
                    title: context.l10n.t('captainShipsEmpty'),
                    message: context.l10n.t('captainShipsEmptyHint'),
                    icon: Icons.assignment_turned_in_outlined,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _feed(List<Shipment> shipments) {
    final List<Shipment> visible = <Shipment>[
      for (final Shipment s in shipments)
        if (!_dismissed.contains(s.id)) s,
    ];
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.s12,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      itemCount: visible.length,
      separatorBuilder: (_, __) => AppSpacing.h12,
      itemBuilder: (BuildContext context, int index) {
        final Shipment shipment = visible[index];
        return _ShipmentOfferCard(
          shipment: shipment,
          busy: _busy,
          onAccept: () => _accept(shipment),
          onDismiss: () => _dismiss(shipment),
        );
      },
    );
  }

  /// Puts the parcel away for this captain and keeps it away: the record lives
  /// on the server (`shipment_dismissals`), so it is still gone tomorrow, and it
  /// lapses by itself if the sender changes the parcel.
  Future<void> _dismiss(Shipment shipment) async {
    setState(() => _busy = true);
    try {
      await ref.read(shipmentRepositoryProvider).dismissShipment(shipment.id);
      if (!mounted) return;
      setState(() => _dismissed.add(shipment.id));
      showAppSnack(context, context.l10n.t('captainShipHidden'));
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, context.l10n.t('captainShipHideFailed'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _accept(Shipment shipment) async {
    // A courier's papers are what stand between him and a parcel: the role opens
    // at pick, and `my_delivery_agent_verified()` asks the requirement table.
    // Saying «تعذّر قبول الشحنة» here would hide the one thing he can fix, so the
    // refusal names the paper before the confirmation sheet opens. A captain
    // accepting as a carrier is left to the captain's own gate.
    final AppUser? me = ref.read(currentUserProvider);
    final AppLocalizations l10n = context.l10n;
    if ((me?.hasRole(UserRole.deliveryAgent) ?? false) &&
        !(me?.hasRole(UserRole.captain) ?? false)) {
      try {
        final RoleActivationState state = await ref
            .read(documentsRepositoryProvider)
            .roleActivation(UserRole.deliveryAgent);
        final String? refusal = missingDeliveryPapers(l10n, state);
        if (refusal != null) {
          if (!mounted) return;
          showAppSnack(context, refusal, error: true);
          return;
        }
      } catch (_) {
        // A papers read that fails must not swallow the tap: the server still
        // refuses, and it says so in its own words.
      }
    }

    final bool cod = shipment.paymentChannel == ShipmentPaymentChannel.cod;
    final String price = shipment.price.fmt(0);

    String balanceLine = '';
    if (!cod) {
      try {
        final double balance = (await ref.read(walletRepositoryProvider).summary()).balance;
        balanceLine = ' رصيدك: ${balance.fmt(0)} ج.';
      } catch (_) {
        balanceLine = '';
      }
    }

    if (!mounted) return;
    final bool confirmed = await ConfirmationDialog.show(
      context,
      title: context.l10n.t('captainShipAccept'),
      message: cod
          ? 'ستستلم $price ج من المستلم عند التسليم. هل تقبل الشحنة؟'
          : 'ستُخصم $price ج من محفظتك عند القبول.$balanceLine هل تقبل الشحنة؟',
      confirmLabel: context.l10n.t('captainShipAcceptYes'),
    );
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      final ShipmentActionOutcome outcome =
          await ref.read(shipmentRepositoryProvider).acceptShipment(shipment.id);
      if (!mounted) return;

      if (!outcome.ok) {
        final String message = outcome.alreadyTaken
            ? context.l10n.t('captainShipTaken')
            : context.l10n.t('captainShipAcceptFailed');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), key: const ValueKey<String>('ship-accept-error')),
        );
        return;
      }

      final bool grace = outcome.paymentStatus == ShipmentPaymentStatus.pending;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: ValueKey<String>(grace ? 'ship-accept-grace' : 'ship-accept-success'),
          content: Text(
            grace
                ? 'تم القبول. رصيدك غير كافٍ: لديك حتى ${_deadlineLabel(outcome.graceUntil)} للدفع.'
                : outcome.paymentStatus == ShipmentPaymentStatus.codToCarrier
                    ? 'تم القبول. استلم $price ج من المستلم عند التسليم.'
                    : 'تم القبول وخصم $price ج من محفظتك.',
          ),
        ),
      );
      await context.pushShipTracking(shipment.id);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _deadlineLabel(DateTime? deadline) {
    if (deadline == null) return context.l10n.t('captainGraceEnded');
    final String hh = deadline.hour.toString().padLeft(2, '0');
    final String mm = deadline.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

class _ShipmentOfferCard extends StatelessWidget {
  const _ShipmentOfferCard({
    required this.shipment,
    required this.busy,
    required this.onAccept,
    required this.onDismiss,
  });

  final Shipment shipment;
  final bool busy;
  final VoidCallback onAccept;

  /// «مش عايزها» — the captain's own list, not the parcel's status.
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final bool cod = shipment.paymentChannel == ShipmentPaymentChannel.cod;
    final bool callable = shipment.recipientPhone.isNotEmpty;
    // The money, in the two halves he is actually handed: what the sender has
    // already paid the platform, and what he takes from the recipient at the
    // door. One number labelled "the price" is ambiguous where it costs him.
    final double collect = cod ? (shipment.codAmount ?? shipment.price) : 0;
    final String moneyLabel = cod ? context.l10n.t('captainCollectFromCustomerShort') : context.l10n.t('captainPaidToPlatform');
    final String moneyValue = cod ? '${collect.fmt(0)} ج' : '${shipment.price.fmt(0)} ج';
    // What the card was not given is said out loud. A bare «Drop» or a
    // recipient printed as «المستلم» is the same silent-nothing as a screen
    // that says «حصلت مشكلة»: the captain cannot tell data from a defect.
    final String pickupAddress =
        shipment.from.label.trim().isEmpty ? context.l10n.t('captainPickupMissing') : shipment.from.label;
    final String dropAddress =
        shipment.to.label.trim().isEmpty ? context.l10n.t('captainAddressMissing') : shipment.to.label;
    final String recipient =
        shipment.recipientName.isEmpty ? context.l10n.t('captainRecipientMissing') : shipment.recipientName;
    final String parcel = shipment.packageDescription.trim().isEmpty
        ? '${shipment.size.label} • وصف الشحنة مش متسجل'
        : '${shipment.size.label} • ${shipment.packageDescription}';
    // The price per kilometre is the two columns the row already holds,
    // divided. Where nobody measured the road the card says so instead of
    // inventing a rate from a zero.
    final String distanceLine = shipment.distanceKm > 0
        ? 'المسافة ${shipment.distanceKm.fmt(1)} كم • سعر الكيلو '
            '${(shipment.price / shipment.distanceKm).fmt(1)} ج'
        : context.l10n.t('captainDistanceUnknown');
    final String address = <String>[
      if (shipment.building.isNotEmpty) 'مبنى ${shipment.building}',
      if (shipment.floor.isNotEmpty) 'دور ${shipment.floor}',
      if (shipment.apartment.isNotEmpty) 'شقة ${shipment.apartment}',
    ].join(' • ');

    return AppCard(
      key: ValueKey<String>('ship-request-${shipment.id}'),
      semanticLabel: context.l10n.t('captainShipAvailable'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  pickupAddress,
                  style: AppTextStyles.h4(AppColors.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(Icons.arrow_back_rounded, size: 16, color: AppColors.textTertiary),
              Expanded(
                child: Text(
                  dropAddress,
                  textAlign: TextAlign.end,
                  style: AppTextStyles.h4(AppColors.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          Text(
            '${shipment.vehicleLabel.isEmpty ? 'شحنة' : shipment.vehicleLabel}'
            '${address.isEmpty ? '' : ' • $address'}',
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h4,
          Text(
            parcel,
            key: ValueKey<String>('ship-parcel-${shipment.id}'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h4,
          Text(
            distanceLine,
            key: ValueKey<String>('ship-distance-${shipment.id}'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          if (recipient.isNotEmpty) ...<Widget>[
            AppSpacing.h4,
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'المستلم: $recipient',
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
                // The number is not printed anywhere: the call happens in the
                // app, and neither side ever sees the other's line.
                OrderCallButton(
                  kind: OrderChatKind.shipment,
                  orderId: shipment.id,
                  peerRole: OrderChatRole.customer,
                  reference: shipment.id,
                  filled: false,
                  iconOnly: true,
                ),
              ],
            ),
            if (!callable) ...<Widget>[
              AppSpacing.h2,
              Text(
                context.l10n.t('captainCallAfterAccept'),
                key: ValueKey<String>('ship-not-callable-${shipment.id}'),
                style: AppTextStyles.caption11(AppColors.textTertiary),
              ),
            ],
          ],
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Container(
                key: ValueKey<String>('ship-request-payment-${shipment.id}'),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: 4),
                decoration: BoxDecoration(
                  color: (cod ? AppColors.success : AppColors.primary).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  cod ? context.l10n.t('captainPayOnDelivery') : context.l10n.t('captainCaptainWallet'),
                  style: AppTextStyles.caption11(
                    cod ? AppColors.success : AppColors.primary,
                  ),
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(moneyValue, style: AppTextStyles.h3(AppColors.primaryDeep)),
                  Text(
                    moneyLabel,
                    key: ValueKey<String>('ship-money-label-${shipment.id}'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ],
              ),
            ],
          ),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              OutlinedButton(
                key: ValueKey<String>('ship-dismiss-${shipment.id}'),
                onPressed: busy ? null : onDismiss,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 46),
                  foregroundColor: AppColors.danger,
                ),
                child: Text(context.l10n.t('captainNotInterested')),
              ),
              const SizedBox(width: AppSpacing.s12),
              Expanded(
                child: PrimaryButton(
                  key: ValueKey<String>('ship-accept-${shipment.id}'),
                  label: context.l10n.t('captainShipAccept'),
                  icon: Icons.check_circle_outline_rounded,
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

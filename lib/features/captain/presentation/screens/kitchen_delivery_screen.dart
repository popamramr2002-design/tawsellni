import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../order_call/presentation/order_call_button.dart';
import '../../../order_chat/domain/order_chat_models.dart';
import '../../../order_chat/presentation/order_chat_screen.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/page_bar.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../kitchens/domain/entities/kitchen_order_roles.dart';
import '../../../kitchens/presentation/widgets/kitchen_widgets.dart';
import '../../../kitchens/providers/kitchen_order_roles_providers.dart';
import '../../../kitchens/providers/kitchen_providers.dart';
import '../../../../core/widgets/app_widgets.dart';

/// The captain's half of a kitchen order: two doors and the money.
///
/// He is not handed a receipt. The dish names, the quantities and the price of
/// one are the kitchen's business and the customer's; what the man on the bike
/// needs is where to collect, where to deliver, who to ring at each end, and how
/// much cash changes hands. That is the whole screen, and the split is why it
/// exists as its own route instead of a second tab on the order.
///
/// The read behind it (`kitchen_delivery_view`, migration 20270161) answers only
/// the captain the delivery is assigned to. Nothing here is assembled on the
/// device: `kitchen_orders` has no policy for a captain and `kitchens.phone` is
/// outside every client role's grant, so the server is the only place these two
/// doors can be joined.
class KitchenDeliveryScreen extends ConsumerStatefulWidget {
  const KitchenDeliveryScreen({super.key, required this.requestId});

  static const String screenKey = 'kitchen-delivery-screen';

  /// The delivery request, not the order id: the captain is assigned to a
  /// `requests` row, and that is the id his own trip is keyed by.
  final String requestId;

  @override
  ConsumerState<KitchenDeliveryScreen> createState() =>
      _KitchenDeliveryScreenState();
}

class _KitchenDeliveryScreenState extends ConsumerState<KitchenDeliveryScreen> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 25), (_) {
      if (!mounted) return;
      ref.invalidate(kitchenDeliveryProvider(widget.requestId));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// His way out when the delivery goes wrong at a door.
  ///
  /// It only creates the hold — the money does not move until an admin names
  /// the cause (20270355) — and it sits where he already is, on the delivery
  /// itself, not in a complaints screen he would have to find afterwards.
  Future<void> _reportFailure(String orderId) async {
    try {
      await ref.read(kitchenRepositoryProvider).reportOrderFailure(orderId);
      if (!mounted) return;
      showAppSnack(context, context.l10n.t('kitchenReportSent'));
      ref.invalidate(kitchenDeliveryProvider(widget.requestId));
    } catch (_) {
      if (mounted) {
        showAppSnack(context, context.l10n.t('kitchenReportFailed'), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<KitchenDelivery?> async =
        ref.watch(kitchenDeliveryProvider(widget.requestId));
    // A separate read, because the view cannot answer it: the amount in his
    // hand is `due_amount`, and a deposit makes it different from the total.
    final AsyncValue<KitchenDeliveryDue?> due =
        ref.watch(kitchenDeliveryDueProvider(widget.requestId));

    return Scaffold(
      key: const ValueKey<String>(KitchenDeliveryScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppPageBar(
        title: context.l10n.t('kitchenDeliveryTitle'),
        actions: <Widget>[
          // The conversation on this order, from his side of it. He already has
          // the cook's number and the customer's; the chat is the half that
          // leaves a record and works when a number is wrong or changed.
          IconButton(
            key: const ValueKey<String>('kitchen-delivery-chat'),
            tooltip: context.l10n.t('orderChatOpen'),
            onPressed: () {
              final KitchenDelivery? loaded = async.valueOrNull;
              if (loaded == null) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OrderChatScreen(
                    kind: OrderChatKind.kitchen,
                    orderId: loaded.orderId,
                    reference: due.valueOrNull?.reference,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.forum_rounded, size: 21),
          ),
          IconButton(
            key: const ValueKey<String>('kitchen-delivery-report'),
            tooltip: context.l10n.t('kitchenReportProblem'),
            onPressed: () {
              final KitchenDelivery? loaded = async.valueOrNull;
              if (loaded == null) return;
              _reportFailure(loaded.orderId);
            },
            icon: const Icon(Icons.report_problem_outlined, size: 21),
          ),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 96),
          error: (Object error, StackTrace stack) => ErrorState(
            message: context.l10n.t('kitchenDeliveryLoadError'),
            onRetry: () =>
                ref.invalidate(kitchenDeliveryProvider(widget.requestId)),
          ),
          data: (KitchenDelivery? delivery) => delivery == null
              ? ErrorState(
                  message: context.l10n.t('kitchenDeliveryLoadError'),
                  onRetry: () =>
                      ref.invalidate(kitchenDeliveryProvider(widget.requestId)),
                )
              : KitchenDeliveryView(
                  delivery: delivery,
                  // `valueOrNull` and nothing cleverer: while it loads and when
                  // it fails, the answer is "not known yet", and the card says
                  // so instead of printing a total as if it were the due.
                  due: due.valueOrNull,
                  dueSettled: !due.isLoading,
                ),
        ),
      ),
    );
  }
}

/// The screen without a server behind it: one delivery in, four blocks out.
///
/// Separated from the loader so a golden and a widget test can render a real
/// delivery at 360 wide without a network, and so the layout can be read without
/// the provider in the way.
class KitchenDeliveryView extends StatelessWidget {
  const KitchenDeliveryView({
    super.key,
    required this.delivery,
    this.due,
    this.dueSettled = true,
  });

  final KitchenDelivery delivery;

  /// What he collects. Null means the read did not answer.
  final KitchenDeliveryDue? due;

  /// False while the due is still being read, so a loading state is not shown
  /// as a failure.
  final bool dueSettled;

  /// The order's own reference — `K-0008` — which is what a customer reads out
  /// and a captain quotes on the phone. A prefix of the uuid was a developer's
  /// identifier: with a real id it looked plausible, and with anything else it
  /// printed «طلب رقم order-».
  ///
  /// When the reference cannot be read the screen names the kitchen and the day
  /// instead. It never shows a fragment of an id as if it were an order number.
  String _title(BuildContext context) {
    final String? reference = due?.reference?.trim();
    if (reference != null && reference.isNotEmpty) {
      return context.l10n.t('kitchenDeliveryOrderNumber', <String, Object?>{
        'number': reference,
      });
    }
    final DateTime? placedAt = due?.placedAt;
    if (placedAt != null) {
      return context.l10n.t('kitchenDeliveryOrderDay', <String, Object?>{
        'kitchen': delivery.kitchenName,
        'date': Dates.dayShort(placedAt),
      });
    }
    return delivery.kitchenName;
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const ValueKey<String>('kitchen-delivery-view'),
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.s16,
        AppSpacing.s16,
        AppSpacing.s16,
        AppSpacing.s24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _title(context),
                  key: const ValueKey<String>('kitchen-delivery-number'),
                  style: AppTextStyles.h2(AppColors.textPrimary),
                ),
              ),
              _StageChip(stage: delivery.stage),
            ],
          ),
          AppSpacing.h16,
          _StopCard(
            id: 'pickup',
            orderId: delivery.orderId,
            peerRole: OrderChatRole.cook,
            icon: Icons.storefront_rounded,
            tint: AppColors.primary,
            titleKey: 'kitchenDeliveryPickup',
            name: delivery.kitchenName,
            address: delivery.pickup,
            addressMissingKey: 'kitchenDeliveryAddressMissing',
            phone: delivery.kitchenNumber,
            phoneMissingKey: 'kitchenDeliveryKitchenPhoneMissing',
          ),
          AppSpacing.h12,
          _StopCard(
            id: 'drop',
            orderId: delivery.orderId,
            peerRole: OrderChatRole.customer,
            icon: Icons.location_on_rounded,
            // Blue, not the brand green: two cards that look the same read as one
            // card, and the one thing this screen must never be is one address.
            tint: AppColors.info,
            titleKey: 'kitchenDeliveryDrop',
            name: delivery.customer,
            nameMissingKey: 'kitchenDeliveryCustomerNameMissing',
            address: delivery.drop,
            addressMissingKey: 'kitchenDeliveryAddressMissing',
            phone: delivery.customerNumber,
            phoneMissingKey: 'kitchenDeliveryCustomerPhoneMissing',
          ),
          AppSpacing.h12,
          _money(context),
        ],
      ),
    );
  }

  /// What he collects, and the part of it that is his fare.
  ///
  /// Three states, and only the first one has a number in it:
  ///
  /// * the due was read — «هتحصّل» shows `due_amount`, which is money in his
  ///   hand, with the total named once underneath as context;
  /// * the due is still being read — the card says nothing about money yet;
  /// * the due could not be read — the card says exactly that and shows **no
  ///   amount**. It does not fall back to the total: a captain told to collect
  ///   a price he has already half-collected is how money goes missing, and a
  ///   plausible default is worse than an empty card.
  Widget _money(BuildContext context) {
    final KitchenDeliveryDue? money = due;
    return AppCard(
      key: const ValueKey<String>('kitchen-delivery-money'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (money == null) ...<Widget>[
            Text(
              context.l10n.t(
                dueSettled
                    ? 'kitchenDeliveryDueUnreadable'
                    : 'kitchenDeliveryLoadError',
              ),
              key: const ValueKey<String>('kitchen-delivery-due-unreadable'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ] else ...<Widget>[
            Text(
              context.l10n.t('kitchenDeliveryCollect'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h4,
            Text(
              kitchenMoney(money.dueAmount),
              key: const ValueKey<String>('kitchen-delivery-collect'),
              // A fully paid order collects nothing: the number stays, greyed,
              // because «0.00» is an answer and a missing line is a question.
              style: AppTextStyles.h1(
                money.isFullyPaid
                    ? AppColors.textSecondary
                    : AppColors.primaryDark,
              ),
            ),
            if (money.isPartPaid) ...<Widget>[
              AppSpacing.h4,
              Text(
                context.l10n.t('kitchenDeliveryPaidPart', <String, Object?>{
                  'amount': kitchenMoney(money.paidAmount),
                }),
                key: const ValueKey<String>('kitchen-delivery-paid-part'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ],
            if (money.dueAmount > 0.005) ...<Widget>[
              AppSpacing.h4,
              Text(
                money.dueMethod.trim().toLowerCase() == 'wallet'
                    ? context.l10n.t('kitchenDeliveryPaidUpfront')
                    : context.l10n.t('kitchenDeliveryDueCash'),
                key: const ValueKey<String>('kitchen-delivery-due-method'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ],
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    // «منه» is right here and only here: his 15 is inside the
                    // total above it, not added to it.
                    context.l10n.t('kitchenDeliveryFeeIncluded'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
                Text(
                  kitchenMoney(delivery.deliveryFee),
                  key: const ValueKey<String>('kitchen-delivery-fee'),
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
              ],
            ),
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    context.l10n.t('kitchenDeliveryOrderTotal'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
                Text(
                  kitchenMoney(money.total),
                  key: const ValueKey<String>('kitchen-delivery-total'),
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One door: a heading, a name, the address in the words the person at that
/// door wrote, and a number that dials.
class _StopCard extends StatelessWidget {
  const _StopCard({
    required this.id,
    required this.orderId,
    required this.peerRole,
    required this.icon,
    required this.tint,
    required this.titleKey,
    required this.name,
    required this.address,
    required this.addressMissingKey,
    required this.phone,
    required this.phoneMissingKey,
    this.nameMissingKey,
  });

  /// `pickup` or `drop`. Every key on the card is built from it, so a test can
  /// name the half it is asking about without a second list of key strings.
  final String id;
  final String orderId;
  final OrderChatRole peerRole;
  final IconData icon;
  final Color tint;
  final String titleKey;
  final String? name;
  final String? nameMissingKey;
  final String? address;
  final String addressMissingKey;
  final String? phone;
  final String phoneMissingKey;

  Key get _nameKey => ValueKey<String>('kitchen-delivery-$id-name');
  Key get _addressKey => ValueKey<String>('kitchen-delivery-$id-address');
  Key get _phoneKey => ValueKey<String>('kitchen-delivery-$id-phone');

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>('kitchen-delivery-$id'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.12),
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(icon, size: 18, color: tint),
              ),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  context.l10n.t(titleKey),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ),
            ],
          ),
          AppSpacing.h12,
          if (name == null && nameMissingKey != null)
            Text(
              context.l10n.t(nameMissingKey!),
              key: _nameKey,
              style: AppTextStyles.body13(AppColors.textSecondary),
            )
          else if (name != null)
            Text(
              name!,
              key: _nameKey,
              style: AppTextStyles.h4(AppColors.textPrimary),
            ),
          AppSpacing.h4,
          Text(
            address ?? context.l10n.t(addressMissingKey),
            key: _addressKey,
            style: address == null
                ? AppTextStyles.body13(AppColors.textSecondary)
                : AppTextStyles.body13(),
          ),
          AppSpacing.h12,
          Divider(height: 1, color: AppColors.border),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  // No number, by design: at a door, in a street, on a phone
                  // that gets handed around, the other party's number is not
                  // this screen's to publish. The call reaches them without it.
                  phone == null
                      ? context.l10n.t(phoneMissingKey)
                      : context.l10n.t('contactWithoutNumber'),
                  key: _phoneKey,
                  style: phone == null
                      ? AppTextStyles.body13(AppColors.textSecondary)
                      : AppTextStyles.body13Strong(AppColors.textPrimary),
                ),
              ),
              if (phone != null)
                OrderCallButton(
                  key: ValueKey<String>('kitchen-delivery-$id-call'),
                  kind: OrderChatKind.kitchen,
                  orderId: orderId,
                  peerRole: peerRole,
                  filled: false,
                ),
            ],
          ),
        ],
      ),
    );
  }

}

class _StageChip extends StatelessWidget {
  const _StageChip({required this.stage});

  final KitchenDeliveryStage stage;

  @override
  Widget build(BuildContext context) {
    final (Color background, Color foreground) = switch (stage) {
      KitchenDeliveryStage.delivered => (
          AppColors.successBg,
          AppColors.success
        ),
      KitchenDeliveryStage.cancelled => (AppColors.dangerBg, AppColors.danger),
      KitchenDeliveryStage.toCustomer => (AppColors.infoBg, AppColors.info),
      _ => (AppColors.warningBg, AppColors.warning),
    };
    return Container(
      key: const ValueKey<String>('kitchen-delivery-stage'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s10,
        vertical: AppSpacing.s4,
      ),
      decoration:
          BoxDecoration(color: background, borderRadius: AppRadius.pillAll),
      child: Text(
        context.l10n.t(stage.labelKey),
        style: AppTextStyles.caption11Strong(foreground),
      ),
    );
  }
}

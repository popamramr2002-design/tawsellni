import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/state_views.dart';
import '../../grocery/presentation/widgets/grocery_widgets.dart';
import '../../../core/utils/formatters.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_receipt.dart';
import 'widgets/kitchen_widgets.dart';

/// `/kitchens/order/:id` — one live order.
///
/// The status is the kitchen's answer, streamed from `kitchen_orders` when
/// realtime is on and polled otherwise; the screen never invents a step.
Widget _headerLine(BuildContext context, String labelKey, String value) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t(labelKey),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.w8,
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppTextStyles.body13(),
            ),
          ),
        ],
      ),
    );

class KitchenOrderScreen extends ConsumerWidget {
  const KitchenOrderScreen({super.key, required this.orderId});

  final String orderId;

  static const String screenKey = 'kitchen-order-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<KitchenOrder?> async =
        ref.watch(kitchenOrderProvider(orderId));
    // The order carries the kitchen's id, not its name: the name lives on the
    // kitchen row and can change after the order, which is right — the receipt
    // names the kitchen the customer actually ordered from.
    final String kitchenName = ref
            .watch(kitchenProvider(async.valueOrNull?.kitchenId ?? ''))
            .valueOrNull
            ?.name ??
        '';

    return Scaffold(
      key: const ValueKey<String>(KitchenOrderScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.t('kitchenOrderTitle')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 90),
          error: (Object error, _) => Padding(
            padding: AppSpacing.page,
            child: ErrorState(
              message: kitchenErrorText(
                context,
                error is KitchenException ? error.code : 'generic',
              ),
              onRetry: () => ref.invalidate(kitchenOrderProvider(orderId)),
            ),
          ),
          data: (KitchenOrder? order) {
            if (order == null) {
              return Padding(
                padding: AppSpacing.page,
                child: EmptyState(
                  title: context.l10n.t('kitchenOrderNotFound'),
                  message: context.l10n.t('kitchenListEmptyHint'),
                  icon: Icons.receipt_long_outlined,
                  actionLabel: context.l10n.t('kitchenBackToKitchens'),
                  onAction: () => GoRouter.of(context).go(AppRoutes.kitchens),
                ),
              );
            }
            return ListView(
              padding: AppSpacing.page,
              children: <Widget>[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.l10n.t(order.status.labelKey),
                        key: const ValueKey<String>('kitchen-order-status'),
                        style: AppTextStyles.h2(AppColors.primary),
                      ),
                    ],
                  ),
                ),
                AppSpacing.h12,
                // The cause and the money, from the settlement's own row: the
                // sentence and the number can never come from two places.
                _FaultCard(order: order),
                AppSpacing.h12,
                // The conversation with the cook and the courier, on the order
                // the customer is already looking at. The button is always
                // here, not only while the order is live: a delivered order
                // keeps its conversation, and the chat screen says it is
                // read-only rather than the entry point disappearing.
                SecondaryButton(
                  key: const ValueKey<String>('kitchen-order-chat'),
                  label: context.l10n.t('orderChatOpen'),
                  icon: Icons.forum_rounded,
                  onPressed: () =>
                      context.push(AppRoutes.orderChat('kitchen', order.id)),
                ),
                AppSpacing.h12,
                // A receipt has to say which kitchen, when, and where. Without
                // those three it cannot settle an argument, which is the only
                // thing a receipt is for.
                //
                // The order number is deliberately absent: `kitchen_orders.id`
                // is a UUID and there is no readable `reference` in this
                // database yet. Printing the UUID's first segment looked like a
                // number and was not one; the slot stays empty until the column
                // is live.
                AppCard(
                  key: const ValueKey<String>('kitchen-receipt-header'),
                  child: Column(
                    children: <Widget>[
                      _headerLine(
                        context,
                        'kitchenReceiptWhen',
                        order.createdAt == null
                            ? '—'
                            : Dates.full(order.createdAt!),
                      ),
                      _headerLine(
                        context,
                        'kitchenReceiptKitchen',
                        kitchenName,
                      ),
                      _headerLine(
                        context,
                        'kitchenReceiptAddress',
                        order.address.details.trim().isEmpty
                            ? order.address.label
                            : '${order.address.label} — ${order.address.details}',
                      ),
                    ],
                  ),
                ),
                AppSpacing.h12,
                AppCard(
                  child: Column(
                    children: <Widget>[
                      // The receipt table replaces the name × qty rows: the
                      // unit and the price per line are on the order, frozen
                      // when it was placed, so the receipt can print what the
                      // kitchen said then rather than what the dish says now.
                      KitchenReceiptTable.fromOrder(order.items),
                      AppSpacing.h12,
                      const Divider(height: AppSpacing.s24),
                      GrocerySummaryRow(
                        label: context.l10n.t('kitchenSubtotal'),
                        value: kitchenMoney(order.subtotal),
                        valueKey: 'kitchen-order-subtotal',
                      ),
                      GrocerySummaryRow(
                        label: context.l10n.t('kitchenDeliveryFee'),
                        value: kitchenMoney(order.deliveryFee),
                        valueKey: 'kitchen-order-delivery',
                      ),
                      if (order.serviceFee > 0)
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenServiceFee'),
                          value: kitchenMoney(order.serviceFee),
                          valueKey: 'kitchen-order-service',
                        ),
                      if (order.discount > 0)
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenDiscount'),
                          value: '- ${kitchenMoney(order.discount)}',
                          valueKey: 'kitchen-order-discount',
                          negative: true,
                        ),
                      GrocerySummaryRow(
                        label: context.l10n.t('kitchenTotal'),
                        value: kitchenMoney(order.total),
                        valueKey: 'kitchen-order-total',
                        highlight: true,
                      ),
                    ],
                  ),
                ),
                AppSpacing.h12,
                // طريقة الدفع always; المدفوع and المتبقي when the order carries
                // them. A database without the partial-payment columns shows the
                // method alone rather than an invented paid amount.
                KitchenPaymentBlock(method: order.paymentMethod),
                // A transfer is a claim until an admin looks at it, so the
                // order carries the place to send the proof and the sentence
                // that says nothing is paid yet. The card disappears when the
                // deposit is confirmed or when the order is not a transfer.
                if (order.depositAwaitingConfirmation) ...<Widget>[
                  AppSpacing.h12,
                  _DepositProofCard(order: order),
                ],
                // The customer's own cancel (item 86). Offered until the
                // order is closed; after the kitchen has started cooking it
                // still works, and the server locks cash on this person and
                // records why. The screen says which of the two happened
                // instead of pretending they are the same.
                if (order.status.customerCanCancel) ...<Widget>[
                  AppSpacing.h16,
                  GhostButton(
                    key: const ValueKey<String>('kitchen-order-cancel'),
                    label: context.l10n.t('kitchenCancelOrder'),
                    onPressed: () async {
                      final bool? confirmed = await showDialog<bool>(
                        context: context,
                        builder: (BuildContext dialogContext) => AlertDialog(
                          title: Text(context.l10n.t('kitchenCancelOrder')),
                          content: Text(context.l10n.t('kitchenCancelOrderHint')),
                          actions: <Widget>[
                            GhostButton(
                              label: context.l10n.t('cancel'),
                              onPressed: () => Navigator.of(dialogContext).pop(false),
                            ),
                            GhostButton(
                              label: context.l10n.t('kitchenCancelOrder'),
                              onPressed: () => Navigator.of(dialogContext).pop(true),
                            ),
                          ],
                        ),
                      );
                      if (confirmed != true) return;
                      try {
                        final bool locked = await ref
                            .read(kitchenRepositoryProvider)
                            .cancelMyOrder(orderId);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(context.l10n.t(
                              locked ? 'kitchenCancelCashLocked' : 'kitchenCancelled',
                            )),
                          ),
                        );
                        ref.invalidate(kitchenOrderProvider(orderId));
                      } catch (error) {
                        if (!context.mounted) return;
                        // The server refuses a cancel once the captain is
                        // riding: the delivery has its own rule, so the screen
                        // points at it instead of showing the raw code.
                        final String text = '$error'.contains('cancel_too_late_delivery')
                            ? context.l10n.t('kitchenCancelTooLate')
                            : '$error';
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(text)),
                        );
                      }
                    },
                  ),
                ],
                AppSpacing.h24,
                PrimaryButton(
                  key: const ValueKey<String>('kitchen-order-back'),
                  label: context.l10n.t('kitchenBackToKitchens'),
                  icon: Icons.restaurant_menu_rounded,
                  onPressed: () => GoRouter.of(context).go(AppRoutes.kitchens),
                ),
                AppSpacing.h32,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The transfer screenshot, on the order that is waiting for it.
///
/// It uploads to the same private bucket the wallet's manual payments use and
/// calls one RPC that records the claim. It cannot make the deposit paid: only
/// an admin's confirmation does that, which is the owner's rule and the reason
/// the sentence on this card says so.
class _DepositProofCard extends ConsumerStatefulWidget {
  const _DepositProofCard({required this.order});

  final KitchenOrder order;

  @override
  ConsumerState<_DepositProofCard> createState() => _DepositProofCardState();
}

class _DepositProofCardState extends ConsumerState<_DepositProofCard> {
  bool _busy = false;
  bool _done = false;
  bool _failed = false;

  Future<void> _pick() async {
    final XFile? picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1600,
    );
    if (picked == null) return;
    final Uint8List bytes = await picked.readAsBytes();
    if (bytes.isEmpty) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final String raw = picked.name.contains('.')
        ? picked.name.split('.').last.toLowerCase()
        : 'jpg';
    try {
      await ref.read(kitchenRepositoryProvider).submitDepositProof(
            orderId: widget.order.id,
            bytes: bytes,
            extension: raw,
          );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _done = true;
      });
      ref.invalidate(kitchenOrderProvider(widget.order.id));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool hasProof =
        (widget.order.depositProofUrl ?? '').trim().isNotEmpty || _done;
    return Container(
      key: const ValueKey<String>('kitchen-deposit-proof'),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.inputBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            hasProof
                ? context.l10n.t('kitchenDepositProofDone')
                : context.l10n.t('kitchenDepositProofTitle'),
            key: const ValueKey<String>('kitchen-deposit-proof-title'),
            style: AppTextStyles.body13Strong(AppColors.textPrimary),
          ),
          AppSpacing.h4,
          Text(
            context.l10n.t('kitchenDepositProofBody'),
            key: const ValueKey<String>('kitchen-deposit-proof-body'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          if (_failed) ...<Widget>[
            AppSpacing.h4,
            Text(
              context.l10n.t('kitchenDepositProofFailed'),
              key: const ValueKey<String>('kitchen-deposit-proof-failed'),
              style: AppTextStyles.caption11(AppColors.danger),
            ),
          ],
          AppSpacing.h8,
          OutlinedButton.icon(
            key: const ValueKey<String>('kitchen-deposit-proof-upload'),
            onPressed: _busy ? null : _pick,
            icon: Icon(
                hasProof ? Icons.refresh_rounded : Icons.upload_file_rounded),
            label: Text(context.l10n.t(hasProof
                ? 'kitchenDepositProofReplace'
                : 'kitchenDepositProofUpload')),
          ),
        ],
      ),
    );
  }
}

/// Who pays, and how much — read from the row the admin's ruling wrote.
///
/// Nothing here computes a share or guesses a cause: the cause, the refund and
/// the charged party all come off the same `kitchen_order_faults` row, and the
/// report button only creates the hold.
class _FaultCard extends ConsumerStatefulWidget {
  const _FaultCard({required this.order});

  final KitchenOrder order;

  @override
  ConsumerState<_FaultCard> createState() => _FaultCardState();
}

class _FaultCardState extends ConsumerState<_FaultCard> {
  bool _busy = false;

  Future<void> _report() async {
    setState(() => _busy = true);
    try {
      await ref.read(kitchenRepositoryProvider).reportOrderFailure(widget.order.id);
      if (!mounted) return;
      showAppSnack(context, context.l10n.t('kitchenReportSent'));
    } catch (_) {
      if (mounted) {
        showAppSnack(context, context.l10n.t('kitchenReportFailed'), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final KitchenOrder order = widget.order;

    if (order.faultHeld) {
      return AppCard(
        key: const ValueKey<String>('kitchen-order-fault-held'),
        color: AppColors.warningBg,
        borderColor: AppColors.warning,
        child: Row(
          children: <Widget>[
            Icon(Icons.pause_circle_outline_rounded, color: AppColors.warning),
            AppSpacing.w8,
            Expanded(
              child: Text(l10n.t('kitchenFaultHeld'), style: AppTextStyles.body13()),
            ),
          ],
        ),
      );
    }

    final String? cause = order.faultCause;
    if (cause != null && cause != 'undecided') {
      final String sentence = switch (cause) {
        'courier' => l10n.t('kitchenFaultCourier'),
        'kitchen' => l10n.t('kitchenFaultKitchen'),
        'customer' => l10n.t('kitchenFaultCustomer'),
        _ => l10n.t('kitchenFaultNone'),
      };
      final String money = order.faultRefunded > 0
          ? '${l10n.t('kitchenFaultRefunded')} ${Numbers.money(order.faultRefunded)}'
          : l10n.t('kitchenFaultNothingBack');
      return AppCard(
        key: const ValueKey<String>('kitchen-order-fault-settled'),
        color: AppColors.surfaceMuted,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(sentence, style: AppTextStyles.label14(AppColors.textPrimary)),
            AppSpacing.h4,
            Text(money, style: AppTextStyles.caption11(AppColors.textSecondary)),
          ],
        ),
      );
    }

    if (order.status.isClosed) {
      return AppCard(
        key: const ValueKey<String>('kitchen-order-fault-report'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l10n.t('kitchenReportProblemHint'), style: AppTextStyles.body13()),
            AppSpacing.h8,
            AppButton(
              key: const ValueKey<String>('kitchen-report-problem'),
              label: l10n.t('kitchenReportProblem'),
              loading: _busy,
              onPressed: _busy ? null : _report,
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/l10n/app_ar_strings.dart';
import '../../../core/format/numbers.dart';
import '../../../core/router/routes.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/state_views.dart';
import '../../grocery/domain/entities/coupon_model.dart';
import '../../auth/presentation/providers/auth_controller.dart'
    show currentUserProvider;
import '../../grocery/presentation/widgets/grocery_widgets.dart';
import '../../profile/presentation/widgets/address_choice_sheet.dart';
import '../../profile/presentation/widgets/contact_phone_picker.dart';
import '../../rides/providers/ride_providers.dart' show appSettingsProvider;
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_receipt.dart';
import 'widgets/kitchen_widgets.dart';

/// Arabic copy from the generated map, so no new i18n literal is added.
String _copy(String key) => kArabicStrings[key] ?? key;

/// `/kitchens/checkout` — address, payment, a note for the cook, and the total.
///
/// The number on the button is the client's estimate; `place_kitchen_order`
/// recomputes it from the kitchen's own menu and its answer is what the order
/// carries. Nothing here decides a price.
class KitchenCheckoutScreen extends ConsumerStatefulWidget {
  const KitchenCheckoutScreen({super.key});

  static const String screenKey = 'kitchen-checkout-screen';

  @override
  ConsumerState<KitchenCheckoutScreen> createState() =>
      _KitchenCheckoutScreenState();
}

class _KitchenCheckoutScreenState extends ConsumerState<KitchenCheckoutScreen> {
  final TextEditingController _notes = TextEditingController();

  /// The receipt starts closed. The customer built this basket two taps ago and
  /// does not need to re-read four lines before paying; the closed line still
  /// carries the count and the total, so nobody pays a number they have not
  /// seen. What they must verify — the address and the payment method — is
  /// above it, unshortened.
  bool _receiptOpen = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final KitchenOrder? order =
        await ref.read(kitchenCheckoutProvider.notifier).placeOrder();
    if (!mounted || order == null) return;
    await context.pushKitchenOrder(order.id);
  }

  @override
  Widget build(BuildContext context) {
    final KitchenCart cart = ref.watch(kitchenCartProvider);
    final KitchenCheckoutState checkout = ref.watch(kitchenCheckoutProvider);
    final List<KitchenAddress> addresses = ref.watch(kitchenAddressesProvider);
    final bool signedIn = ref.watch(currentUserProvider) != null;
    final Coupon? coupon = ref.watch(kitchenCouponDiscountProvider);
    final Kitchen? kitchen = cart.kitchenId == null
        ? null
        : ref.watch(kitchenProvider(cart.kitchenId!)).valueOrNull;
    final KitchenTotals totals = kitchen == null
        ? KitchenTotals(subtotal: cart.subtotal)
        : KitchenTotals.of(kitchen, cart.subtotal,
            discount: coupon?.discountFor(cart.subtotal) ?? 0);
    // The عربون: what is paid now, and what is left for the door. The number
    // comes from the server (`kitchen_deposit_for`), because the amount the
    // customer plans around has to be the amount the order is charged. While it
    // is loading or unreadable there is no amount on the screen — a money
    // figure that cannot be read must say so, never fall back to a plausible
    // one.
    final AsyncValue<double?> depositRead =
        ref.watch(kitchenDepositProvider(totals.total));
    final double? deposit = depositRead.valueOrNull;
    final AppSettings settings =
        ref.watch(appSettingsProvider).valueOrNull ?? const AppSettings();
    // Zero (or a deposit the size of the whole order) is the owner switching it
    // off; nothing is prepaid and the payment step is what it always was.
    // Only a method that actually moves money now can prepay a deposit. A cash
    // order pays nothing at the tap: printing «هتدفع دلوقتي» over a cash order
    // would tell the customer she has paid when the captain is the one who will
    // collect, and would make the screen agree with an order row that says a
    // deposit was received.
    // The deposit is mandatory: `kitchen_deposit_for` clamps it to the order
    // total, so it is never more than the food. Zero means the owner has
    // switched it off, and only then is the whole total payable in cash.
    final bool depositOn =
        deposit != null && deposit > 0 && deposit < totals.total;
    final double dueAtDoor = depositOn ? totals.total - deposit : 0;

    return Scaffold(
      key: const ValueKey<String>(KitchenCheckoutScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.t('kitchenCheckoutTitle')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: AppSpacing.page,
                children: <Widget>[
                  if (!signedIn) ...<Widget>[
                    AppCard(
                      key: const ValueKey<String>('kitchen-sign-in-card'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            context.l10n.t('kitchenSignInNeeded'),
                            style: AppTextStyles.caption11(
                                AppColors.textSecondary),
                          ),
                          AppSpacing.h8,
                          OutlinedButton.icon(
                            key: const ValueKey<String>('kitchen-sign-in'),
                            onPressed: () => context.push(AppRoutes.login),
                            icon: const Icon(Icons.login_rounded, size: 18),
                            label: Text(context.l10n.t('authSignIn')),
                          ),
                        ],
                      ),
                    ),
                    AppSpacing.h12,
                  ],
                  Text(
                    context.l10n.t('kitchenAddressLabel'),
                    style: AppTextStyles.h4(AppColors.textPrimary),
                  ),
                  AppSpacing.h8,
                  if (addresses.isEmpty)
                    AppCard(
                      child: Text(
                        context.l10n.t('kitchenAddressEmpty'),
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    )
                  else
                    for (final KitchenAddress address in addresses) ...<Widget>[
                      AppCard(
                        key: ValueKey<String>('kitchen-address-${address.id}'),
                        onTap: () => ref
                            .read(kitchenCheckoutProvider.notifier)
                            .selectAddress(address),
                        borderColor: checkout.address?.id == address.id
                            ? AppColors.primary
                            : null,
                        child: Row(
                          children: <Widget>[
                            Icon(
                              checkout.address?.id == address.id
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: AppColors.primary,
                              size: 20,
                            ),
                            AppSpacing.w12,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    address.label,
                                    style: AppTextStyles.body13(),
                                  ),
                                  AppSpacing.h2,
                                  Text(
                                    address.details,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.caption11(
                                        AppColors.textSecondary),
                                  ),
                                  if (address.phone.isNotEmpty) ...<Widget>[
                                    AppSpacing.h2,
                                    Text(
                                      '${_copy('addressCallPrefix')}${address.phone}',
                                      style: AppTextStyles.micro9(
                                          AppColors.textSecondary),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppSpacing.h8,
                    ],
                  if (signedIn)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: const ValueKey<String>('kitchen-add-address'),
                        onPressed: () => showAddressChoiceSheet(context),
                        icon: const Icon(Icons.add_location_alt_outlined,
                            size: 18),
                        label: Text(_copy('addressAdd')),
                      ),
                    ),
                  AppSpacing.h12,
                  ContactPhonePicker(
                    selected: checkout.contactPhone,
                    onSelected: ref
                        .read(kitchenCheckoutProvider.notifier)
                        .selectContactPhone,
                  ),
                  AppSpacing.h12,
                  AppSpacing.h12,
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        InkWell(
                          key: const ValueKey<String>('kitchen-receipt-toggle'),
                          onTap: () =>
                              setState(() => _receiptOpen = !_receiptOpen),
                          borderRadius: AppRadius.smAll,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.s4),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        context.l10n.t('kitchenReceiptTitle'),
                                        style: AppTextStyles.h4(
                                            AppColors.textPrimary),
                                      ),
                                      AppSpacing.h2,
                                      Text(
                                        // The closed line: how many, and how
                                        // much. Both, so it is a summary and not
                                        // a door with the number behind it.
                                        context.l10n.t(
                                          'kitchenReceiptSummary',
                                          <String, Object?>{
                                            'items': Numbers.number(
                                                cart.items.length),
                                            'total': kitchenMoney(totals.total),
                                          },
                                        ),
                                        key: const ValueKey<String>(
                                            'kitchen-receipt-summary'),
                                        style: AppTextStyles.caption11(
                                            AppColors.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  _receiptOpen
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: AppControl.icon,
                                  color: AppColors.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_receiptOpen) ...<Widget>[
                          AppSpacing.h8,
                          KitchenReceiptTable.fromCart(cart.items),
                          AppSpacing.h8,
                          GrocerySummaryRow(
                            label: context.l10n.t('kitchenSubtotal'),
                            value: kitchenMoney(totals.subtotal),
                            valueKey: 'kitchen-checkout-subtotal',
                          ),
                          GrocerySummaryRow(
                            label: context.l10n.t('kitchenDeliveryFee'),
                            value: kitchenMoney(totals.deliveryFee),
                            valueKey: 'kitchen-checkout-delivery',
                          ),
                          if (totals.serviceFee > 0)
                            GrocerySummaryRow(
                              label: context.l10n.t('kitchenServiceFee'),
                              value: kitchenMoney(totals.serviceFee),
                              valueKey: 'kitchen-checkout-service',
                            ),
                          if (totals.discount > 0)
                            GrocerySummaryRow(
                              label: context.l10n.t('kitchenDiscount'),
                              value: '- ${kitchenMoney(totals.discount)}',
                              valueKey: 'kitchen-checkout-discount',
                              negative: true,
                            ),
                          const Divider(height: AppSpacing.s24),
                          GrocerySummaryRow(
                            label: context.l10n.t('kitchenTotal'),
                            value: kitchenMoney(totals.total),
                            valueKey: 'kitchen-checkout-total',
                            highlight: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                  AppSpacing.h12,
                  AppTextField(
                    controller: _notes,
                    hint: context.l10n.t('kitchenNotesHint'),
                    label: context.l10n.t('kitchenNotesLabel'),
                    fieldKey: const ValueKey<String>('kitchen-notes'),
                    maxLines: 2,
                    onChanged:
                        ref.read(kitchenCheckoutProvider.notifier).setNotes,
                  ),
                  if (checkout.error != null) ...<Widget>[
                    AppSpacing.h12,
                    ErrorState(
                        message: kitchenErrorText(context, checkout.error)),
                  ],
                  if (cart.isEmpty) ...<Widget>[
                    AppSpacing.h12,
                    EmptyState(
                      title: context.l10n.t('kitchenCartEmptyTitle'),
                      message: context.l10n.t('kitchenCartEmptyBody'),
                    ),
                  ],
                  const SizedBox(height: 80),
                ],
              ),
            ),
            // The payment block sits above the button: what is paid, what is
            // left and how, read before the order is placed rather than after.
            // The method chips live here, with the amounts, and not in the
            // scrolling list. They were in the list until the deposit notice
            // pushed the fold up and cut them in the InstaPay state: a control
            // the customer must be able to see and change at the moment of
            // paying cannot depend on how much text the notice above it happens
            // to carry.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    context.l10n.t('kitchenPaymentLabel'),
                    style: AppTextStyles.h4(AppColors.textPrimary),
                  ),
                  AppSpacing.h8,
                  Wrap(
                    spacing: AppSpacing.s8,
                    runSpacing: AppSpacing.s8,
                    children: <Widget>[
                      for (final MapEntry<String, String> method
                          in <String, String>{
                        // With the deposit on, the choice is how the deposit is
                        // paid, not whether anything is paid: wallet or a
                        // transfer, and the rest is cash at the door either
                        // way. Cash as a full method returns only when the
                        // owner has switched the deposit off.
                        if (!depositOn)
                          'cash': context.l10n.t('kitchenPaymentCash'),
                        'wallet': context.l10n.t('kitchenPaymentWallet'),
                        if (depositOn && settings.instaPayAvailable)
                          'instapay': context.l10n.t('kitchenPaymentInstapay'),
                      }.entries)
                        ChoiceChip(
                          key:
                              ValueKey<String>('kitchen-payment-${method.key}'),
                          label: Text(method.value),
                          selected: checkout.paymentMethod == method.key,
                          onSelected: (_) => ref
                              .read(kitchenCheckoutProvider.notifier)
                              .selectPayment(method.key),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            AppSpacing.h8,
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s16, 0, AppSpacing.s16, AppSpacing.s8),
              child: depositOn
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _DepositNotice(
                          paid: deposit!,
                          due: dueAtDoor,
                          claimed: checkout.paymentMethod == 'instapay',
                        ),
                        AppSpacing.h4,
                        // The refund rule is printed, not discovered: the owner
                        // splits a cancelled deposit once the kitchen has
                        // accepted, and a customer who learns that by
                        // cancelling has been misled by the screen that took
                        // her money.
                        Text(
                          context.l10n.t('kitchenDepositRefund'),
                          key: const ValueKey<String>('kitchen-deposit-refund'),
                          style:
                              AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                      ],
                    )
                  : (depositRead.hasError ||
                          (!depositRead.isLoading && deposit == null))
                      ? Text(
                          context.l10n.t('kitchenDepositUnpriced'),
                          key: const ValueKey<String>(
                              'kitchen-deposit-unpriced'),
                          style:
                              AppTextStyles.caption11(AppColors.textSecondary),
                        )
                      : const SizedBox.shrink(),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
              // The amounts live in the notice above when there is a deposit,
              // so the block shows the method alone. Repeating them here grew
              // the sticky area enough to push the method chips under it, and a
              // customer who cannot see the chips cannot change her mind.
              child: KitchenPaymentBlock(method: checkout.paymentMethod),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s8,
                AppSpacing.s16,
                AppSpacing.s16,
              ),
              child: PrimaryButton(
                key: const ValueKey<String>('kitchen-place-order'),
                label: checkout.submitting
                    ? context.l10n.t('kitchenPlacingOrder')
                    : '${context.l10n.t('kitchenPlaceOrder')} · ${kitchenMoney(totals.total)}',
                icon: Icons.check_circle_outline_rounded,
                loading: checkout.submitting,
                // A finished order clears the cart, and going back lands here
                // with a total of 0.00. Nothing at 0.00 is sendable: the guard is
                // the total, not only the cart, because the two can disagree.
                onPressed: signedIn &&
                        checkout.ready &&
                        cart.isNotEmpty &&
                        totals.total > 0 &&
                        !checkout.submitting
                    ? _submit
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «هتدفع دلوقتي 20 ج.م، والباقي 180 كاش عند الباب» — the one number the
/// customer is deciding on, and nothing else.
///
/// It is deliberately a single sentence with no method-dependent line: this
/// sits above the method chips in the sticky area, and every extra line here
/// takes its height out of the list above it. The InstaPay state grew by one
/// sentence and cut the chips it was meant to explain, so the rules that
/// explain the deposit live in the flow under the chips and this box can never
/// grow.
class _DepositNotice extends StatelessWidget {
  const _DepositNotice({
    required this.paid,
    required this.due,
    this.claimed = false,
  });

  final double paid;
  final double due;

  /// A transfer is not money until the kitchen confirms it, and the sentence
  /// says so rather than letting the customer believe the order is paid.
  final bool claimed;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('kitchen-deposit-notice'),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s12, vertical: AppSpacing.s8),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            context.l10n.t('kitchenDepositNow', <String, Object?>{
              'paid': kitchenMoney(paid),
              'due': kitchenMoney(due),
            }),
            key: const ValueKey<String>('kitchen-deposit-now'),
            style: AppTextStyles.body13Strong(AppColors.textPrimary),
          ),
          if (claimed) ...<Widget>[
            AppSpacing.h4,
            Text(
              context.l10n.t('kitchenDepositAwaiting'),
              key: const ValueKey<String>('kitchen-deposit-awaiting'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

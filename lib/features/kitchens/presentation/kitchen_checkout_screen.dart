import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/l10n/app_ar_strings.dart';
import '../../../core/format/numbers.dart';
import '../../../core/router/routes.dart';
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
                        'cash': context.l10n.t('kitchenPaymentCash'),
                        'wallet': context.l10n.t('kitchenPaymentWallet'),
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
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

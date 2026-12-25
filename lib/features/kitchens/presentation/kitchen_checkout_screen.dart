import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/l10n/app_ar_strings.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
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

  /// The note's ceiling, and the reason the counter exists: a cook who has to
  /// scroll a note before she can read it skips it, and a customer who cannot
  /// see where the end is writes past it.
  static const int _notesLimit = 500;

  /// The dishes he is buying — the editor, not the receipt.
  ///
  /// The receipt (the cook's sheet, the customer's order detail) is four columns
  /// because it is read-only and nothing on it is pressable. This row is where a
  /// person is still deciding, so the name gets the width, the photo says which
  /// dish, the stepper changes it, and the line total sits at the outer edge in
  /// the money style so it cannot be mistaken for the unit price.
  Widget _items(BuildContext context, KitchenCart cart) {
    final List<KitchenCartLine> lines = cart.items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          context.l10n.t('kitchenCheckoutItems'),
          style: AppTextStyles.h4(AppColors.textPrimary),
        ),
        AppSpacing.h8,
        AppCard(
          child: Column(
            children: <Widget>[
              for (int i = 0; i < lines.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: AppSpacing.s24),
                _line(context, lines[i]),
              ],
            ],
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey<String>('kitchen-checkout-add-more'),
            // Back to the kitchen page he came from, not to a search: the cart
            // belongs to one kitchen, so "more dishes" has exactly one address.
            onPressed: () => context.pop(),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(context.l10n.t('kitchenCheckoutAddMore')),
          ),
        ),
      ],
    );
  }

  Widget _line(BuildContext context, KitchenCartLine line) {
    final String id = line.dish.id;
    return Row(
      key: ValueKey<String>('kitchen-checkout-line-$id'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        KitchenImage(
          key: ValueKey<String>('kitchen-checkout-thumb-$id'),
          url: line.dish.photoUrl,
          height: 44,
          width: 44,
          radius: 10,
        ),
        AppSpacing.w8,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                line.dish.name,
                key: ValueKey<String>('kitchen-checkout-name-$id'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body13Strong(AppColors.textPrimary),
              ),
              AppSpacing.h2,
              // The unit price under the name, small and grey: it is the number
              // he is not buying, and it must not compete with the line total.
              Text(
                kitchenMoney(line.dish.price),
                key: ValueKey<String>('kitchen-checkout-unit-$id'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ],
          ),
        ),
        AppSpacing.w8,
        _stepper(context, line),
        AppSpacing.w12,
        Text(
          kitchenMoney(line.total),
          key: ValueKey<String>('kitchen-checkout-line-total-$id'),
          textAlign: TextAlign.end,
          style: AppTextStyles.body13Strong(AppColors.primaryDark).copyWith(
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _stepper(BuildContext context, KitchenCartLine line) {
    final KitchenCartController notifier =
        ref.read(kitchenCartProvider.notifier);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _stepButton(
          key: ValueKey<String>('kitchen-checkout-minus-${line.dish.id}'),
          icon: Icons.remove_rounded,
          onTap: () => notifier.decrement(line.signature),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '${line.qty}',
            key: ValueKey<String>('kitchen-checkout-qty-${line.dish.id}'),
            textAlign: TextAlign.center,
            style: AppTextStyles.body13Strong(AppColors.textPrimary),
          ),
        ),
        _stepButton(
          key: ValueKey<String>('kitchen-checkout-plus-${line.dish.id}'),
          icon: Icons.add_rounded,
          onTap: () => notifier.increment(line.signature),
        ),
      ],
    );
  }

  Widget _stepButton({
    required Key key,
    required IconData icon,
    required VoidCallback onTap,
  }) =>
      InkResponse(
        key: key,
        onTap: onTap,
        radius: 20,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: AppRadius.smAll,
          ),
          child: Icon(icon, size: 16, color: AppColors.primaryDark),
        ),
      );

  /// Where the food comes from, said plainly: a customer ordering «أكل بيتي»
  /// should know it is collected from a home kitchen, and that the fee below is
  /// the whole of what delivery costs him.
  Widget _pickup(BuildContext context, Kitchen? kitchen) {
    if (kitchen == null) return const SizedBox.shrink();
    return AppCard(
      key: const ValueKey<String>('kitchen-checkout-pickup'),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: AppRadius.smAll,
            ),
            child: Icon(Icons.storefront_rounded,
                size: 18, color: AppColors.primary),
          ),
          AppSpacing.w8,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  context.l10n.t('kitchenCheckoutPickup'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h2,
                Text(
                  kitchen.name,
                  key: const ValueKey<String>('kitchen-checkout-pickup-name'),
                  style: AppTextStyles.body13Strong(AppColors.textPrimary),
                ),
                AppSpacing.h2,
                Text(
                  // Her area and city, never her street: the customer does not
                  // go to the door, and the captain gets the street from the
                  // order. `kitchens` has no finer address to give anyway.
                  '${kitchen.area}، ${kitchen.city}',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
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
                  _items(context, cart),
                  AppSpacing.h16,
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
                  // There is no cash in this product. The customer pays food,
                  // service fee and delivery in the app before the order exists,
                  // and the captain collects nothing at the door — so a chip
                  // offering «كاش عند التسليم» was offering a payment that the
                  // rest of the app is built not to take.
                  AppCard(
                    key: const ValueKey<String>('kitchen-payment-wallet'),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: AppRadius.smAll,
                          ),
                          child: Icon(Icons.account_balance_wallet_rounded,
                              size: 18, color: AppColors.primary),
                        ),
                        AppSpacing.w8,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                context.l10n.t('kitchenCheckoutWalletOnly'),
                                style: AppTextStyles.body13Strong(
                                    AppColors.textPrimary),
                              ),
                              AppSpacing.h2,
                              Text(
                                context.l10n.t('kitchenCheckoutNoCash'),
                                key: const ValueKey<String>(
                                    'kitchen-payment-no-cash'),
                                style: AppTextStyles.caption11(
                                    AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // The deposit, before the button (20270218). A charge that
                  // appears after he commits is a charge he did not agree to, so
                  // the two numbers are here: what he pays now, and what is left
                  // for the door. When the panel sets the percent to 0 the whole
                  // block disappears — no zero-value payment step, no «عربون
                  // 0.00» line.
                  KitchenDepositLine(total: totals.total),
                  AppSpacing.h16,
                  _pickup(context, kitchen),
                  AppSpacing.h12,
                  AppTextField(
                    controller: _notes,
                    hint: context.l10n.t('kitchenNotesHint'),
                    label: context.l10n.t('kitchenNotesLabel'),
                    fieldKey: const ValueKey<String>('kitchen-notes'),
                    maxLines: 2,
                    // The limit is the counter's reason to exist: a note the
                    // cook cannot read before it scrolls is a note she skips.
                    maxLength: _notesLimit,
                    onChanged:
                        ref.read(kitchenCheckoutProvider.notifier).setNotes,
                  ),
                  // `AppTextField` hides Flutter's own counter, so the count is
                  // drawn here, live, from the controller itself.
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _notes,
                    builder: (BuildContext context, TextEditingValue value, _) =>
                        Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        '${value.text.characters.length}/$_notesLimit',
                        key: const ValueKey<String>('kitchen-notes-counter'),
                        style: AppTextStyles.micro9(AppColors.textSecondary),
                      ),
                    ),
                  ),
                  AppSpacing.h12,
                  AppCard(
                    child: Column(
                      children: <Widget>[
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenSubtotal'),
                          value: kitchenMoney(totals.subtotal),
                          valueKey: 'kitchen-checkout-subtotal',
                        ),
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenDeliveryFee'),
                          value: kitchenMoney(totals.deliveryFee),
                          valueKey: 'kitchen-checkout-delivery',
                          infoKey: 'kitchen-checkout-delivery-info',
                          infoText:
                              context.l10n.t('kitchenCheckoutDeliveryInfo'),
                        ),
                        // Always printed, even at zero: the model is food +
                        // service + delivery, and a block that skips a line
                        // leaves the customer unable to check the total. A zero
                        // is a number he can verify.
                        GrocerySummaryRow(
                          label: context.l10n.t('kitchenServiceFee'),
                          value: kitchenMoney(totals.serviceFee),
                          valueKey: 'kitchen-checkout-service',
                          infoKey: 'kitchen-checkout-service-info',
                          infoText: context.l10n.t('kitchenCheckoutServiceInfo'),
                        ),
                        if (totals.discount > 0)
                          GrocerySummaryRow(
                            label: context.l10n.t('kitchenDiscount'),
                            value: '- ${kitchenMoney(totals.discount)}',
                            valueKey: 'kitchen-checkout-discount',
                            negative: true,
                          ),
                        const Divider(height: AppSpacing.s24),
                        // «التقديري» is not modesty: `place_kitchen_order`
                        // recomputes the total from the kitchen's own menu, and
                        // this screen's number is the client's arithmetic. It is
                        // set as two lines on purpose — the caveat is the point,
                        // and it is a caption under the figure, not a second
                        // clause of the label.
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    context.l10n.t('kitchenTotalEstimated'),
                                    style: AppTextStyles.h4(AppColors.textPrimary),
                                  ),
                                  AppSpacing.h2,
                                  Text(
                                    context.l10n.t('kitchenTotalEstimatedIncluding'),
                                    key: const ValueKey<String>(
                                        'kitchen-checkout-total-caption'),
                                    style: AppTextStyles.caption11(
                                        AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              kitchenMoney(totals.total),
                              key: const ValueKey<String>('kitchen-checkout-total'),
                              style: AppTextStyles.h3(AppColors.textPrimary),
                            ),
                          ],
                        ),
                      ],
                    ),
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


/// «عربون 40 ج.م دلوقتى، والباقى 160 عند التسليم», or nothing at all.
///
/// Nothing is the important half: a zero deposit means the owner switched the
/// feature off, and a shop that says «عربون 0.00» is a shop arguing with itself.
/// The numbers come from `kitchen_deposit_for`, the same function the order uses,
/// so the preview and the charge cannot disagree.
class KitchenDepositLine extends ConsumerWidget {
  const KitchenDepositLine({super.key, required this.total});

  final double total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double? deposit = ref.watch(kitchenDepositProvider(total)).valueOrNull;
    if (deposit == null || deposit <= 0) return const SizedBox.shrink();

    final double rest = total - deposit;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s16),
      child: Container(
        key: const ValueKey<String>('kitchen-deposit-line'),
        padding: const EdgeInsets.all(AppSpacing.s12),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: AppRadius.mdAll,
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.payments_rounded, size: 18, color: AppColors.primaryDark),
            AppSpacing.w8,
            Expanded(
              child: Text(
                context.l10n.t('kitchenDepositLine', <String, Object?>{
                  'deposit': kitchenMoney(deposit),
                  'rest': kitchenMoney(rest),
                }),
                style: AppTextStyles.body13Strong(AppColors.primaryDark),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

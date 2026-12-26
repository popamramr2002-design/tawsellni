import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/format/numbers.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/buttons.dart';
import '../../auth/presentation/providers/auth_controller.dart'
    show currentUserProvider;
import '../../profile/domain/entities/delivery_address.dart';
import '../../profile/presentation/widgets/address_choice_sheet.dart';
import '../../profile/presentation/widgets/contact_phone_picker.dart';
import '../../wallet/presentation/widgets/payment_method_selector.dart';
import '../domain/entities/cart_model.dart';
import '../domain/entities/grocery_order_model.dart';
import '../providers/grocery_providers.dart';
import 'widgets/grocery_widgets.dart';
import '../../../core/l10n/app_ar_strings.dart';

/// Arabic copy for the address book, read from the generated string map so no
/// new literal enters the i18n baseline.
String _copy(String key) => kArabicStrings[key] ?? key;

/// Methods offered when `payment_selector_enabled` is off: the four the Step 8
/// checkout can accept without reading the admin's payment settings.
const List<String> _fallbackPaymentCodes = <String>[
  'cash',
  'wallet',
  'visa',
  'instapay'
];

/// `/checkout` — address, delivery slot, notes, payment and the final CTA.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  static const String screenKey = 'grocery-checkout-screen';

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  /// Delivery windows. The hours come from [Numbers] like every other digit in
  /// the app — the strings used to carry ٩/١٢/٤/٨ as literals, so they could not
  /// follow the numeral system the admin published.
  static List<String> get _slots => <String>[
        '${Numbers.number(9)} ص — ${Numbers.number(12)} م',
        '${Numbers.number(12)} م — ${Numbers.number(4)} م',
        '${Numbers.number(4)} م — ${Numbers.number(8)} م',
      ];

  final TextEditingController _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  /// Opens the rider's address book. Adding an address from inside the sheet
  /// returns the saved row, so the cart is untouched and the new address is
  /// selected straight away.
  Future<void> _pickAddress() async {
    final DeliveryAddress? picked = await showAddressChoiceSheet(context);
    if (picked == null || !mounted) return;
    ref.read(checkoutProvider.notifier).selectAddress(groceryAddressOf(picked));
  }

  /// The chosen day lives only in [CheckoutState.scheduledAt]; the screen keeps
  /// no copy of it, so the picker, the label and the draft cannot disagree.
  Future<void> _pickDate() async {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime initial = ref.read(checkoutProvider).scheduledAt ??
        today.add(const Duration(days: 1));
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: today,
      lastDate: today.add(const Duration(days: 14)),
      helpText: 'اختر يوم التوصيل',
    );
    if (picked != null && mounted) {
      ref.read(checkoutProvider.notifier).scheduleDate(picked);
    }
  }

  Future<void> _submit() async {
    final GroceryOrder? order =
        await ref.read(checkoutProvider.notifier).placeOrder();
    if (!mounted) return;
    if (order == null) {
      final String? message = ref.read(checkoutProvider).error;
      if (message != null) AppToast.error(context, message);
      return;
    }
    _notes.clear();
    AppToast.success(context, 'تم استلام طلبك، سنبدأ التجهيز الآن');
    // Phase 12 (D4): the order now has a tracking screen. Phones with
    // `grocery_tracking_enabled` off land on the storefront placeholder route
    // exactly as before, because the screen itself is flag-gated there.
    if (FeatureFlags.groceryTrackingEnabled) {
      context.go(AppRoutes.groceryOrder(order.id));
      return;
    }
    context.go(AppRoutes.grocery);
  }

  @override
  Widget build(BuildContext context) {
    final CheckoutState state = ref.watch(checkoutProvider);
    final GroceryTotals totals = ref.watch(cartTotalsProvider);
    final GroceryCart cart = ref.watch(groceryCartProvider);
    final bool signedIn = ref.watch(currentUserProvider) != null;
    // A guest reaches the reason, not a button that fails: the CTA stays off
    // until there is a session to attach the order to.
    final bool canPay =
        signedIn && state.ready && cart.isNotEmpty && !state.submitting;

    return Scaffold(
      key: const ValueKey<String>(CheckoutScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('إتمام الطلب'),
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
                    _SignInCard(onSignIn: () => context.push(AppRoutes.login)),
                    AppSpacing.h12,
                  ],
                  _AddressCard(address: state.address, onChange: _pickAddress),
                  AppSpacing.h12,
                  ContactPhonePicker(
                    selected: state.contactPhone,
                    onSelected:
                        ref.read(checkoutProvider.notifier).selectContactPhone,
                  ),
                  AppSpacing.h12,
                  _SlotCard(
                    state: state,
                    slots: _slots,
                    onNow: () => ref.read(checkoutProvider.notifier).useNow(),
                    onPickDate: _pickDate,
                    onSlot: (String slot) =>
                        ref.read(checkoutProvider.notifier).selectSlot(slot),
                  ),
                  AppSpacing.h12,
                  AppCard(
                    child: AppTextField(
                      controller: _notes,
                      label: 'ملاحظات للطلب (اختياري)',
                      hint: 'مثال: اتصل عند الوصول',
                      maxLines: 3,
                      fieldKey: const ValueKey<String>('checkout-notes'),
                      onChanged: (String value) =>
                          ref.read(checkoutProvider.notifier).setNotes(value),
                    ),
                  ),
                  AppSpacing.h12,
                  _PaymentSection(state: state),
                  AppSpacing.h12,
                  AppCard(
                    key: const ValueKey<String>('checkout-summary'),
                    child: Column(
                      children: <Widget>[
                        GrocerySummaryRow(
                          label: 'المنتجات',
                          value: groceryMoney(totals.subtotal),
                          valueKey: 'checkout-subtotal',
                        ),
                        GrocerySummaryRow(
                          label: 'التوصيل',
                          value: groceryMoney(totals.deliveryFee),
                        ),
                        if (totals.pricingFailed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: Text(
                              context.l10n.t('groceryDeliveryPricingFailed'),
                              key: const ValueKey<String>('checkout-pricing-failed'),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: Theme.of(context).colorScheme.error),
                            ),
                          ),
                        GrocerySummaryRow(
                          label: 'خدمة التطبيق',
                          value: groceryMoney(totals.serviceFee),
                        ),
                        if (totals.discount > 0)
                          GrocerySummaryRow(
                            label: context.l10n.t('receiptSumDiscount'),
                            value: '- ${groceryMoney(totals.discount)}',
                            negative: true,
                          ),
                        const Divider(height: AppSpacing.s24),
                        GrocerySummaryRow(
                          label: context.l10n.t('receiptTotal'),
                          value: groceryMoney(totals.total),
                          valueKey: 'checkout-total',
                          highlight: true,
                        ),
                      ],
                    ),
                  ),
                  if (state.error != null) ...<Widget>[
                    AppSpacing.h8,
                    Text(
                      state.error!,
                      key: const ValueKey<String>('checkout-error'),
                      style: AppTextStyles.caption11(AppColors.danger),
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (!signedIn ||
                      state.address == null ||
                      state.contactPhone.isEmpty) ...<Widget>[
                    Text(
                      !signedIn
                          ? _copy('checkoutSignInToOrder')
                          : state.address == null
                              ? _copy('checkoutAddAddressToOrder')
                              : _copy('checkoutPickPhoneToOrder'),
                      key: const ValueKey<String>('checkout-blocked-reason'),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption11(AppColors.danger),
                    ),
                    AppSpacing.h8,
                  ],
                  PrimaryButton(
                    key: const ValueKey<String>('checkout-pay-cta'),
                    label: 'ادفع ${groceryMoney(totals.total)}',
                    icon: Icons.lock_rounded,
                    loading: state.submitting,
                    enabled: canPay,
                    onPressed: canPay ? _submit : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.address, required this.onChange});

  final GroceryAddress? address;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey<String>('checkout-address-card'),
      child: Row(
        children: <Widget>[
          Icon(Icons.location_on_rounded, color: AppColors.primary),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  address?.label ?? 'لا يوجد عنوان',
                  style: AppTextStyles.h4(AppColors.textPrimary),
                ),
                AppSpacing.h4,
                Text(
                  address?.details ?? 'أضف عنوان التوصيل لإكمال الطلب.',
                  key: const ValueKey<String>('checkout-address-details'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                if (address != null && address!.phone.isNotEmpty) ...<Widget>[
                  AppSpacing.h4,
                  Text(
                    'للاتصال: ${address!.phone}',
                    key: const ValueKey<String>('checkout-address-phone'),
                    style: AppTextStyles.micro9(AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          TextButton(
            key: const ValueKey<String>('checkout-change-address'),
            onPressed: onChange,
            child: Text(address == null ? 'إضافة' : 'تغيير'),
          ),
        ],
      ),
    );
  }
}

class _SlotCard extends StatelessWidget {
  const _SlotCard({
    required this.state,
    required this.slots,
    required this.onNow,
    required this.onPickDate,
    required this.onSlot,
  });

  final CheckoutState state;
  final List<String> slots;
  final VoidCallback onNow;
  final VoidCallback onPickDate;
  final ValueChanged<String> onSlot;

  @override
  Widget build(BuildContext context) {
    final bool scheduled = state.slotMode == GrocerySlotMode.scheduled;
    final DateTime? day = state.scheduledAt;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('موعد التوصيل', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s8,
            children: <Widget>[
              ChoiceChip(
                key: const ValueKey<String>('checkout-slot-now'),
                label: Text(GrocerySlotMode.now.label),
                selected: !scheduled,
                onSelected: (_) => onNow(),
              ),
              ChoiceChip(
                key: const ValueKey<String>('checkout-slot-later'),
                label: Text(GrocerySlotMode.scheduled.label),
                selected: scheduled,
                onSelected: (_) => onPickDate(),
              ),
            ],
          ),
          if (scheduled && day != null) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'يوم ${Numbers.number(day.day)}/${Numbers.number(day.month)}',
                    key: const ValueKey<String>('checkout-slot-date'),
                    style: AppTextStyles.body13(),
                  ),
                ),
                TextButton(
                  key: const ValueKey<String>('checkout-pick-date'),
                  onPressed: onPickDate,
                  child: const Text('تغيير اليوم'),
                ),
              ],
            ),
            Wrap(
              spacing: AppSpacing.s8,
              runSpacing: AppSpacing.s8,
              children: <Widget>[
                for (int i = 0; i < slots.length; i++)
                  ChoiceChip(
                    key: ValueKey<String>('checkout-slot-${i + 1}'),
                    label: Text(slots[i]),
                    selected: state.slotLabel == slots[i],
                    onSelected: (_) => onSlot(slots[i]),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentSection extends ConsumerWidget {
  const _PaymentSection({required this.state});

  final CheckoutState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (FeatureFlags.paymentSelectorEnabled) {
      return AppCard(
        child: PaymentMethodSelector(
          selected: state.paymentMethod,
          onSelected: (String code) =>
              ref.read(checkoutProvider.notifier).selectPayment(code),
        ),
      );
    }
    return AppCard(
      key: const ValueKey<String>('checkout-payment-fallback'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('طريقة الدفع', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s8,
            children: <Widget>[
              for (final String code in _fallbackPaymentCodes)
                if (PaymentMethodCatalog.forCode(code)
                    case final PaymentMethodOption option)
                  ChoiceChip(
                    key: ValueKey<String>('checkout-payment-$code'),
                    avatar: Icon(option.icon, size: 16),
                    label: Text(option.label),
                    selected: state.paymentMethod == code,
                    onSelected: (_) =>
                        ref.read(checkoutProvider.notifier).selectPayment(code),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Says plainly that a guest cannot place an order, and offers the way in,
/// instead of letting him fill a checkout and be refused at the button.
class _SignInCard extends StatelessWidget {
  const _SignInCard({required this.onSignIn});

  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey<String>('checkout-sign-in-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(_copy('checkoutSignInTitle'),
              style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h4,
          Text(
            _copy('checkoutSignInBody'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h8,
          OutlinedButton.icon(
            key: const ValueKey<String>('checkout-sign-in'),
            onPressed: onSignIn,
            icon: const Icon(Icons.login_rounded, size: 18),
            label: Text(_copy('authSignIn')),
          ),
        ],
      ),
    );
  }
}

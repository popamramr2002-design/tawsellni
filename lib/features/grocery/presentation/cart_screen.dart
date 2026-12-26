import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/quantity_stepper.dart';
import '../../../core/widgets/state_views.dart';
import '../data/grocery_repository.dart';
import '../domain/entities/cart_model.dart';
import '../domain/entities/coupon_model.dart';
import '../../../core/format/numbers.dart';
import '../../market/data/delivery_quote.dart';
import '../providers/grocery_providers.dart';
import 'widgets/grocery_widgets.dart';

/// `/cart` — lines, promo code and the money summary.
class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  static const String screenKey = 'grocery-cart-screen';

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  final TextEditingController _couponField = TextEditingController();
  String? _message;
  bool _messageIsError = false;
  bool _checking = false;

  @override
  void dispose() {
    _couponField.dispose();
    super.dispose();
  }

  void _showMessage(String message, {required bool error}) => setState(() {
        _message = message;
        _messageIsError = error;
      });

  Future<void> _applyCoupon() async {
    final String code = _couponField.text.trim();
    if (code.isEmpty) {
      _showMessage('أدخل كود الخصم أولًا.', error: true);
      return;
    }
    setState(() {
      _checking = true;
      _message = null;
    });
    try {
      // The backend judges the code (expiry, minimum, applies-to, usage limit);
      // the app only shows its answer (DEBT-017).
      final Coupon coupon = await ref
          .read(groceryRepositoryProvider)
          .validateCoupon(code,
              subtotal: ref.read(groceryCartProvider).subtotal);
      if (!mounted) return;
      ref.read(appliedCouponProvider.notifier).apply(coupon);
      _couponField.clear();
      _showMessage('تم تطبيق ${coupon.code}.', error: false);
    } on GroceryException catch (error) {
      if (mounted) _showMessage(error.message, error: true);
    } catch (_) {
      if (mounted)
        _showMessage('تعذّر التحقق من الكود، حاول مرة أخرى.', error: true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final GroceryCart cart = ref.watch(groceryCartProvider);
    final GroceryTotals totals = ref.watch(cartTotalsProvider);
    // The same quote the totals were priced from: the fee is explained by the
    // distance and the minutes it was measured over, and a point past the
    // ceiling is refused here rather than at the server after a tap.
    final DeliveryQuote? quote = ref.watch(deliveryQuoteProvider).valueOrNull;
    final bool beyondMax = quote?.beyondMax ?? false;
    final Coupon? coupon = ref.watch(appliedCouponProvider);

    return Scaffold(
      key: const ValueKey<String>(CartScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('سلة المشتريات'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: <Widget>[
          if (cart.isNotEmpty)
            TextButton(
              key: const ValueKey<String>('cart-clear'),
              onPressed: () {
                ref.read(groceryCartProvider.notifier).clear();
                ref.read(appliedCouponProvider.notifier).clear();
                setState(() {
                  _message = null;
                  _messageIsError = false;
                });
              },
              child: Text(context.l10n.t('clear')),
            ),
        ],
      ),
      body: SafeArea(
        child: cart.isEmpty
            ? EmptyState(
                title: context.l10n.t('cartEmptyTitle'),
                message: context.l10n.t('cartEmptyBody'),
                icon: Icons.shopping_cart_outlined,
                actionLabel: context.l10n.t('shopNow'),
                onAction: () => context.pushGrocery(),
              )
            : Column(
                children: <Widget>[
                  Expanded(
                    child: ListView(
                      padding: AppSpacing.page,
                      children: <Widget>[
                        for (final GroceryCartLine line
                            in cart.items) ...<Widget>[
                          _CartLineTile(line: line),
                          AppSpacing.h8,
                        ],
                        AppSpacing.h8,
                        _CouponCard(
                          controller: _couponField,
                          message: _message,
                          messageIsError: _messageIsError,
                          checking: _checking,
                          applied: coupon,
                          onApply: _applyCoupon,
                          onRemove: () {
                            ref.read(appliedCouponProvider.notifier).clear();
                            setState(() {
                              _message = null;
                              _messageIsError = false;
                            });
                          },
                        ),
                        AppSpacing.h12,
                        AppCard(
                          child: Column(
                            children: <Widget>[
                              GrocerySummaryRow(
                                label: 'إجمالي المنتجات',
                                value: groceryMoney(totals.subtotal),
                                valueKey: 'cart-subtotal',
                              ),
                              GrocerySummaryRow(
                                label: quote?.byDistance == true
                                    ? context.l10n.t(
                                        'groceryDeliveryByDistance',
                                        <String, Object?>{
                                            'km': Numbers.number(
                                                quote!.distanceKm!,
                                                decimals: 2),
                                          })
                                    : 'التوصيل',
                                value: groceryMoney(totals.deliveryFee),
                                valueKey: 'cart-delivery',
                              ),
                              if (quote?.byDistance == true &&
                                  quote?.minutes != null)
                                Padding(
                                  padding: const EdgeInsets.only(
                                      bottom: AppSpacing.sm),
                                  child: Text(
                                    context.l10n.t(
                                        'groceryDeliveryMinutes',
                                        <String, Object?>{
                                          'minutes': quote!.minutes
                                        }),
                                    key: const ValueKey<String>(
                                        'cart-delivery-minutes'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .outline),
                                  ),
                                ),
                              if (beyondMax)
                                Padding(
                                  padding: const EdgeInsets.only(
                                      bottom: AppSpacing.sm),
                                  child: Text(
                                    context.l10n.t(
                                        'marketBeyondMaxFee', <String, Object?>{
                                      'max': quote?.maxKm == null
                                          ? ''
                                          : Numbers.number(quote!.maxKm!,
                                              decimals: 0),
                                      'distance': quote?.distanceKm == null
                                          ? ''
                                          : Numbers.number(quote!.distanceKm!,
                                              decimals: 2),
                                    }),
                                    key: const ValueKey<String>(
                                        'cart-beyond-max'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error),
                                  ),
                                ),
                              // A fee nobody could price is not a quote. The
                              // number stays (it is the region's) and the line
                              // says so, rather than presenting it as the price.
                              if (totals.pricingFailed)
                                Padding(
                                  padding: const EdgeInsets.only(
                                      bottom: AppSpacing.sm),
                                  child: Text(
                                    context.l10n
                                        .t('groceryDeliveryPricingFailed'),
                                    key: const ValueKey<String>(
                                        'cart-pricing-failed'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error),
                                  ),
                                ),
                              GrocerySummaryRow(
                                label: 'خدمة التطبيق',
                                value: groceryMoney(totals.serviceFee),
                                valueKey: 'cart-service',
                              ),
                              if (totals.discount > 0)
                                GrocerySummaryRow(
                                  label: context.l10n.t('receiptSumDiscount'),
                                  value: '- ${groceryMoney(totals.discount)}',
                                  valueKey: 'cart-discount',
                                  negative: true,
                                ),
                              const Divider(height: AppSpacing.s24),
                              GrocerySummaryRow(
                                label: context.l10n.t('receiptTotal'),
                                value: groceryMoney(totals.total),
                                valueKey: 'cart-total',
                                highlight: true,
                              ),
                            ],
                          ),
                        ),
                        AppSpacing.h16,
                        TextButton.icon(
                          key: const ValueKey<String>('cart-continue'),
                          onPressed: () => context.pushGrocery(),
                          icon:
                              const Icon(Icons.arrow_forward_rounded, size: 18),
                          label: const Text('متابعة التسوق'),
                        ),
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
                      key: const ValueKey<String>('cart-checkout'),
                      label: 'اذهب للدفع ${groceryMoney(totals.total)}',
                      icon: Icons.payments_rounded,
                      onPressed:
                          beyondMax ? null : () => context.pushCheckout(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _CartLineTile extends ConsumerWidget {
  const _CartLineTile({required this.line});

  final GroceryCartLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int max =
        line.product.maxQuantity <= 0 ? 99 : line.product.maxQuantity;
    return AppCard(
      key: ValueKey<String>('cart-line-${line.product.id}'),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 56,
            child: GroceryImage(
                url: line.product.imageUrl,
                height: 56,
                icon: Icons.eco_rounded),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  line.product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13(),
                ),
                AppSpacing.h4,
                Text(
                  '${groceryMoney(line.product.price)} / ${line.product.unit}',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h8,
                // Wrap, not Row: a long product name or a wide price must move
                // to a second line instead of overflowing the card.
                Wrap(
                  spacing: AppSpacing.s8,
                  runSpacing: AppSpacing.s4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: <Widget>[
                    QuantityStepper(
                      value: line.qty,
                      min: 1,
                      max: max,
                      compact: true,
                      onChanged: (int next) {
                        if (next >= line.qty) {
                          ref
                              .read(groceryCartProvider.notifier)
                              .increment(line.product.id);
                        } else {
                          ref
                              .read(groceryCartProvider.notifier)
                              .decrement(line.product.id);
                        }
                      },
                    ),
                    // The unit price already sits under the name. At quantity
                    // one the line total is the same number, so printing it
                    // twice reads as a bug; from two up it is new information
                    // and belongs beside the stepper.
                    if (line.qty > 1)
                      Text(
                        groceryMoney(line.total),
                        key: ValueKey<String>(
                            'cart-line-total-${line.product.id}'),
                        style: AppTextStyles.h4(AppColors.textPrimary),
                      ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey<String>('cart-remove-${line.product.id}'),
            tooltip: 'حذف ${line.product.name}',
            onPressed: () {
              ref.read(groceryCartProvider.notifier).remove(line.product.id);
              AppToast.show(context, 'حُذف ${line.product.name} من السلة');
            },
            icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
          ),
        ],
      ),
    );
  }
}

class _CouponCard extends StatelessWidget {
  const _CouponCard({
    required this.controller,
    required this.message,
    required this.messageIsError,
    required this.checking,
    required this.applied,
    required this.onApply,
    required this.onRemove,
  });

  final TextEditingController controller;
  final String? message;
  final bool messageIsError;
  final bool checking;
  final Coupon? applied;
  final VoidCallback onApply;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('كود الخصم', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          if (applied != null)
            Chip(
              key: const ValueKey<String>('cart-coupon-chip'),
              avatar: const Icon(Icons.local_offer_rounded, size: 16),
              label: Text(applied!.code),
              onDeleted: onRemove,
              deleteIcon: const Icon(Icons.close_rounded, size: 16),
            )
          else
            Row(
              children: <Widget>[
                Expanded(
                  child: AppTextField(
                    controller: controller,
                    hint: context.l10n.t('couponHintOptional'),
                    fieldKey: const ValueKey<String>('cart-coupon-field'),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => onApply(),
                  ),
                ),
                AppSpacing.w8,
                SizedBox(
                  width: 92,
                  height: 48,
                  child: FilledButton(
                    key: const ValueKey<String>('cart-coupon-apply'),
                    onPressed: checking ? null : onApply,
                    child: checking
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('تطبيق'),
                  ),
                ),
              ],
            ),
          if (message != null) ...<Widget>[
            AppSpacing.h8,
            Text(
              message!,
              key: const ValueKey<String>('cart-coupon-message'),
              style: AppTextStyles.caption11(
                messageIsError ? AppColors.danger : AppColors.success,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

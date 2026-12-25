import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/format/numbers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/quantity_stepper.dart';
import '../../../core/widgets/state_views.dart';
import '../../grocery/data/grocery_repository.dart';
import '../../grocery/domain/entities/coupon_model.dart';
import '../../grocery/providers/grocery_providers.dart';
import '../../grocery/presentation/widgets/grocery_widgets.dart';
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_widgets.dart';

/// `/kitchens/cart` — the lines, the promo code and the money.
///
/// The cart is a kitchen's cart: one cook, one receipt. The minimum order is
/// shown as a line rather than a dead button, and the same minimum is enforced
/// again by `place_kitchen_order` on the server.
class KitchenCartScreen extends ConsumerStatefulWidget {
  const KitchenCartScreen({super.key});

  static const String screenKey = 'kitchen-cart-screen';

  @override
  ConsumerState<KitchenCartScreen> createState() => _KitchenCartScreenState();
}

class _KitchenCartScreenState extends ConsumerState<KitchenCartScreen> {
  final TextEditingController _couponField = TextEditingController();
  String? _message;
  bool _messageIsError = false;
  bool _checking = false;

  /// A long basket collapses to one line, so the coupon field, the totals and
  /// the button all stay on screen. Tapping it opens the lines in place.
  bool _showAllLines = false;

  @override
  void dispose() {
    _couponField.dispose();
    super.dispose();
  }

  Future<void> _applyCoupon(double subtotal) async {
    final String code = _couponField.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _checking = true;
      _message = null;
    });
    try {
      // The same `validate_promo` function the grocery cart calls: one promo
      // system, one set of rules, judged by the database — and asked for the
      // kitchen, because a promo scoped to grocery must not pay for a home
      // kitchen's food. It used to say 'grocery' here, and the function had no
      // parameter to hear it.
      final Coupon coupon = await ref
          .read(groceryRepositoryProvider)
          .validateCoupon(code, subtotal: subtotal, service: 'kitchen');
      if (!mounted) return;
      ref.read(kitchenCouponProvider.notifier).apply(coupon.code);
      ref.read(kitchenCouponDiscountProvider.notifier).state = coupon;
      _couponField.clear();
      setState(() {
        _message = context.l10n.t('kitchenCouponApplied');
        _messageIsError = false;
      });
    } on GroceryException catch (error) {
      if (mounted) {
        setState(() {
          _message = error.message;
          _messageIsError = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = context.l10n.t('kitchenError_invalid_code');
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  /// Empties the basket, after asking.
  ///
  /// There is no undo, and this sits in the app bar where a thumb rests. The
  /// question names what goes, and the coupon goes with it because a discount
  /// with nothing to discount is a number that lies.
  Future<void> _confirmClear(BuildContext context) async {
    final bool go = await confirmAction(
      context,
      title: context.l10n.t('kitchenCartClearTitle'),
      body: context.l10n.t('kitchenCartClearBody'),
      confirmLabel: context.l10n.t('kitchenClearCart'),
      confirmKey: 'kitchen-cart-clear-confirm',
    );
    if (!go || !mounted) return;
    ref.read(kitchenCartProvider.notifier).clear();
    _clearCoupon();
  }

  /// Removes one line, after asking. The dish is named in the question, so the
  /// wrong row cannot be confirmed by reflex.
  Future<void> _confirmRemove(
      BuildContext context, String dishId, String dishName) async {
    final bool go = await confirmAction(
      context,
      title: context.l10n.t('kitchenCartRemoveTitle'),
      body: '$dishName\n${context.l10n.t('kitchenCartRemoveBody')}',
      confirmLabel: context.l10n.t('delete'),
      confirmKey: 'kitchen-cart-remove-confirm-$dishId',
    );
    if (!go || !mounted) return;
    ref.read(kitchenCartProvider.notifier).remove(dishId);
  }

  void _clearCoupon() {
    ref.read(kitchenCouponProvider.notifier).clear();
    ref.read(kitchenCouponDiscountProvider.notifier).state = null;
    setState(() => _message = null);
  }

  @override
  Widget build(BuildContext context) {
    final KitchenCart cart = ref.watch(kitchenCartProvider);
    final AsyncValue<Kitchen?> kitchen = cart.kitchenId == null
        ? const AsyncValue<Kitchen?>.data(null)
        : ref.watch(kitchenProvider(cart.kitchenId!));
    final Coupon? coupon = ref.watch(kitchenCouponDiscountProvider);
    final Kitchen? loaded = kitchen.valueOrNull;
    final KitchenTotals totals = loaded == null
        ? KitchenTotals(subtotal: cart.subtotal)
        : KitchenTotals.of(loaded, cart.subtotal,
            discount: coupon?.discountFor(cart.subtotal) ?? 0);

    return Scaffold(
      key: const ValueKey<String>(KitchenCartScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.t('kitchenCartTitle')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('kitchen-cart-add-more'),
            // Back to where the food is. The basket is one screen deep, and the
            // system back button is not where anyone looks mid-order. In the app
            // bar rather than the body: the body's fold is already tight, and a
            // row there pushed the coupon card further under the totals.
            tooltip: context.l10n.t('kitchenCartAddMore'),
            onPressed: () => context.pop(),
            icon: const Icon(Icons.add_rounded),
          ),
          if (cart.isNotEmpty)
            TextButton(
              key: const ValueKey<String>('kitchen-cart-clear'),
              onPressed: () => _confirmClear(context),
              child: Text(context.l10n.t('kitchenClearCart')),
            ),
        ],
      ),
      body: SafeArea(
        child: cart.isEmpty
            ? EmptyState(
                title: context.l10n.t('kitchenCartEmptyTitle'),
                message: context.l10n.t('kitchenCartEmptyBody'),
                icon: Icons.shopping_basket_outlined,
                actionLabel: context.l10n.t('kitchenBrowseKitchens'),
                onAction: () => context.pushKitchens(),
              )
            : Column(
                children: <Widget>[
                  Expanded(
                    child: ListView(
                      padding: AppSpacing.page,
                      children: <Widget>[
                        if (cart.kitchenName.isNotEmpty) ...<Widget>[
                          Text(
                            cart.kitchenName,
                            key: const ValueKey<String>(
                                'kitchen-cart-kitchen-name'),
                            style: AppTextStyles.h3(AppColors.textPrimary),
                          ),
                          AppSpacing.h8,
                        ],
                        if (cart.items.length > 8 && !_showAllLines)
                          AppCard(
                            key: const ValueKey<String>(
                                'kitchen-cart-collapsed'),
                            onTap: () => setState(() => _showAllLines = true),
                            child: Row(
                              children: <Widget>[
                                const Icon(Icons.receipt_long_rounded,
                                    size: 18),
                                AppSpacing.w8,
                                Expanded(
                                  child: Text(
                                    context.l10n.t(
                                        'kitchenCartShowDetails',
                                        <String, Object?>{
                                          'count': cart.items.length,
                                        }),
                                    style: AppTextStyles.body13(),
                                  ),
                                ),
                                Text(
                                  kitchenMoney(cart.subtotal),
                                  style:
                                      AppTextStyles.h4(AppColors.textPrimary),
                                ),
                              ],
                            ),
                          ),
                        if (cart.items.length > 8 && _showAllLines)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton(
                              key: const ValueKey<String>(
                                  'kitchen-cart-collapse'),
                              onPressed: () =>
                                  setState(() => _showAllLines = false),
                              child: Text(
                                  context.l10n.t('kitchenCartHideDetails')),
                            ),
                          ),
                        if (!(cart.items.length > 8 && !_showAllLines))
                          AppCard(
                            child: Column(
                              children: <Widget>[
                                for (int i = 0;
                                    i < cart.items.length;
                                    i++) ...<Widget>[
                                  if (i > 0)
                                    Divider(
                                        height: 1,
                                        color: Theme.of(context).dividerColor),
                                  Padding(
                                    key: ValueKey<String>(
                                      'kitchen-cart-line-${cart.items[i].dish.id}',
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: AppSpacing.s6),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        // The name gets the full width: a dish cut
                                        // to «محشي ورق عنب …» is a row the
                                        // customer has to guess at.
                                        Row(
                                          children: <Widget>[
                                            Expanded(
                                              child: Text(
                                                cart.items[i].dish.displayName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTextStyles.body13(),
                                              ),
                                            ),
                                            IconButton(
                                              key: ValueKey<String>(
                                                'kitchen-cart-remove-${cart.items[i].dish.id}',
                                              ),
                                              tooltip: cart
                                                  .items[i].dish.displayName,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(
                                                minWidth: 28,
                                                minHeight: 28,
                                              ),
                                              // A basket is the one place people
                                              // tap while walking. No undo, so
                                              // the tap asks first.
                                              onPressed: () => _confirmRemove(
                                                  context,
                                                  cart.items[i].dish.id,
                                                  cart.items[i].dish
                                                      .displayName),
                                              icon: Icon(
                                                Icons.delete_outline_rounded,
                                                color: AppColors.danger,
                                                size: 18,
                                              ),
                                            ),
                                          ],
                                        ),
                                        Row(
                                          children: <Widget>[
                                            Expanded(
                                              // The unit is already on the name
                                              // («ملوخية — كيلو»); printing it
                                              // twice made the money column the
                                              // noisiest line in the row.
                                              child: Text(
                                                kitchenMoney(
                                                    cart.items[i].dish.price),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTextStyles.caption11(
                                                  AppColors.textSecondary,
                                                ),
                                              ),
                                            ),
                                            QuantityStepper(
                                              value: cart.items[i].qty,
                                              min: 1,
                                              max: 20,
                                              compact: true,
                                              onChanged: (int next) {
                                                if (next >= cart.items[i].qty) {
                                                  ref
                                                      .read(kitchenCartProvider
                                                          .notifier)
                                                      .increment(cart
                                                          .items[i].dish.id);
                                                } else {
                                                  ref
                                                      .read(kitchenCartProvider
                                                          .notifier)
                                                      .decrement(cart
                                                          .items[i].dish.id);
                                                }
                                              },
                                            ),
                                            AppSpacing.w8,
                                            // What the total is a multiple of.
                                            // A money column that leaves the
                                            // multiplication to the customer is
                                            // a column that gets argued with.
                                            if (cart.items[i].qty >
                                                1) ...<Widget>[
                                              Text(
                                                '×${Numbers.number(cart.items[i].qty)}',
                                                key: ValueKey<String>(
                                                  'kitchen-cart-multiplier-${cart.items[i].dish.id}',
                                                ),
                                                style: AppTextStyles.caption11(
                                                  AppColors.textSecondary,
                                                ),
                                              ),
                                              AppSpacing.w4,
                                            ],
                                            Text(
                                              kitchenMoney(cart.items[i].total),
                                              key: ValueKey<String>(
                                                'kitchen-cart-line-total-${cart.items[i].dish.id}',
                                              ),
                                              style: AppTextStyles.h4(
                                                  AppColors.textPrimary),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        AppSpacing.h8,
                        _CouponCard(
                          controller: _couponField,
                          applied: coupon,
                          message: _message,
                          messageIsError: _messageIsError,
                          checking: _checking,
                          onApply: () => _applyCoupon(cart.subtotal),
                          onRemove: _clearCoupon,
                        ),
                        const SizedBox(height: AppSpacing.s16),
                      ],
                    ),
                  ),
                  // The totals are pinned above the button, not inside the
                  // scroll. With four lines in the basket the card sat below
                  // the fold: the customer could reach «إتمام الطلب» without
                  // ever seeing what he would pay, which is the same failure as
                  // a total that does not exist.
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
                    child: AppCard(
                      child: Column(
                        children: <Widget>[
                          GrocerySummaryRow(
                            label: context.l10n.t('kitchenSubtotal'),
                            value: kitchenMoney(totals.subtotal),
                            valueKey: 'kitchen-cart-subtotal',
                          ),
                          GrocerySummaryRow(
                            label: context.l10n.t('kitchenDeliveryFee'),
                            value: kitchenMoney(totals.deliveryFee),
                            valueKey: 'kitchen-cart-delivery',
                          ),
                          if (totals.serviceFee > 0)
                            GrocerySummaryRow(
                              label: context.l10n.t('kitchenServiceFee'),
                              value: kitchenMoney(totals.serviceFee),
                              valueKey: 'kitchen-cart-service',
                            ),
                          if (totals.discount > 0)
                            GrocerySummaryRow(
                              label: context.l10n.t('kitchenDiscount'),
                              value: '- ${kitchenMoney(totals.discount)}',
                              valueKey: 'kitchen-cart-discount',
                              negative: true,
                            ),
                          const Divider(height: AppSpacing.s24),
                          GrocerySummaryRow(
                            label: context.l10n.t('kitchenTotal'),
                            value: kitchenMoney(totals.total),
                            valueKey: 'kitchen-cart-total',
                            highlight: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!totals.meetsMinimum)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.s16,
                        AppSpacing.s8,
                        AppSpacing.s16,
                        0,
                      ),
                      child: Text(
                        context.l10n.t(
                          'kitchenMissingForMinimum',
                          <String, Object?>{
                            'amount': kitchenMoney(totals.missingForMinimum),
                          },
                        ),
                        key: const ValueKey<String>(
                            'kitchen-cart-minimum-warning'),
                        style: AppTextStyles.caption11(AppColors.danger),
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
                      key: const ValueKey<String>('kitchen-cart-checkout'),
                      label: context.l10n.t('kitchenCheckout'),
                      icon: Icons.arrow_forward_rounded,
                      onPressed: totals.meetsMinimum && loaded != null
                          ? () => context.pushKitchenCheckout()
                          : null,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _CouponCard extends StatelessWidget {
  const _CouponCard({
    required this.controller,
    required this.applied,
    required this.message,
    required this.messageIsError,
    required this.checking,
    required this.onApply,
    required this.onRemove,
  });

  final TextEditingController controller;
  final Coupon? applied;
  final String? message;
  final bool messageIsError;
  final bool checking;
  final VoidCallback onApply;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('kitchenCouponLabel'),
            style: AppTextStyles.h4(AppColors.textPrimary),
          ),
          AppSpacing.h8,
          if (applied != null)
            Chip(
              key: const ValueKey<String>('kitchen-coupon-chip'),
              avatar: const Icon(Icons.local_offer_rounded, size: 16),
              label: Text(applied!.code),
              onDeleted: onRemove,
              deleteIcon: const Icon(Icons.close_rounded, size: 16),
            )
          else
            Row(
              children: <Widget>[
                Expanded(
                  // The height is explicit: inside a ListView the Row has no
                  // bounded height, and a bare field fills the whole card.
                  // 56, not 48: at 390 the field's own column overflows a 48
                  // box by a few pixels, and the button beside it has to match
                  // the field it sits next to.
                  child: SizedBox(
                    height: 56,
                    child: AppTextField(
                      controller: controller,
                      hint: context.l10n.t('kitchenCouponHint'),
                      fieldKey: const ValueKey<String>('kitchen-coupon-field'),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => onApply(),
                    ),
                  ),
                ),
                AppSpacing.w8,
                SizedBox(
                  width: 92,
                  height: 56,
                  // Outlined, not filled: applying a coupon is a secondary
                  // action and a filled button at the primary's height read as
                  // a second way to pay. Same height as the field it sits
                  // beside, body-size label.
                  child: OutlinedButton(
                    key: const ValueKey<String>('kitchen-coupon-apply'),
                    onPressed: checking ? null : onApply,
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      textStyle: AppTextStyles.body13(),
                    ),
                    child: checking
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(context.l10n.t('kitchenCouponApply')),
                  ),
                ),
              ],
            ),
          if (message != null) ...<Widget>[
            AppSpacing.h8,
            Text(
              message!,
              key: const ValueKey<String>('kitchen-coupon-message'),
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

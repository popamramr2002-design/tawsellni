import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';
import '../../rider_orders/presentation/widgets/address_picker_sheet.dart';
import '../../rider_orders/presentation/widgets/order_widgets.dart';
import '../data/delivery_quote.dart';
import '../data/market_zones.dart';
import '../domain/entities/market_models.dart';
import 'providers/market_providers.dart';
import '../../../core/format/numbers.dart';

/// Cart: quantity controls, promo code, delivery fee and checkout → delivery request.
class CartSheet extends ConsumerStatefulWidget {
  const CartSheet({
    super.key,
    required this.zone,
    required this.fee,
    this.outsideRegion = false,
    this.quote,
  });

  /// The region whose minimum basket applies. Outside every region this is the
  /// nearest one, because the server prices the delivery from its centre.
  final MarketZone zone;

  /// The delivery fee `delivery_quote` returned for the current point.
  final double fee;

  /// The point is outside every طازة region: the fee is measured by distance.
  final bool outsideRegion;

  /// The quote the screen already holds for this point, so the sheet opens
  /// showing the distance and the minutes instead of a bare number.
  final DeliveryQuote? quote;

  @override
  ConsumerState<CartSheet> createState() => _CartSheetState();
}

class _CartSheetState extends ConsumerState<CartSheet> {
  final TextEditingController _promo = TextEditingController();
  late final TextEditingController _address;
  late GeoPoint _point;
  double _discount = 0;
  String? _promoError;

  /// Shown inline: a bottom sheet has no ScaffoldMessenger of its own, so a
  /// snackbar would silently disappear when a delivery point is refused.
  String? _zoneError;

  /// The server's answer for [_point]; null until it has been asked.
  DeliveryQuote? _quote;
  bool _pricing = false;
  bool _applying = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _quote = widget.quote;
    final OrderDraft draft = ref.read(orderDraftProvider);
    _point = draft.dropoff ?? draft.pickup;
    _address = TextEditingController(text: _point.address);
  }

  @override
  void dispose() {
    _promo.dispose();
    _address.dispose();
    super.dispose();
  }

  /// Delivery is restricted to the region the market tab was opened from, so a
  /// point outside it is refused before an order is created.
  Future<void> _pickPoint() async {
    final GeoPoint? picked = await showAddressPicker(
      context,
      title: widget.outsideRegion
          ? context.l10n.t('marketDeliveryAddress')
          : context.l10n.t('marketDeliveryAddressInside', <String, Object?>{
              'zone': widget.zone.name,
            }),
      initial: _point,
    );
    if (picked == null || !mounted) return;
    // The point is accepted anywhere; the server says what it costs and whether
    // it is past the ceiling the panel set. The client refuses only that.
    setState(() => _pricing = true);
    try {
      final DeliveryQuote? quote = await DeliveryQuotes.fetch(picked);
      if (!mounted) return;
      if (quote != null && quote.beyondMax) {
        setState(() {
          _zoneError = context.l10n.t('marketBeyondMaxFee', <String, Object?>{
            'max': quote.maxKm?.fmt(0) ?? '',
            'distance': quote.distanceKm?.fmt(2) ?? '',
          });
        });
        return;
      }
      setState(() {
        _quote = quote;
        _point = picked;
        _address.text = picked.address;
        _zoneError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _zoneError = context.l10n.t('marketPricingFailed'));
      }
    } finally {
      if (mounted) setState(() => _pricing = false);
    }
  }

  Future<void> _applyPromo(double subtotal) async {
    setState(() {
      _applying = true;
      _promoError = null;
    });
    try {
      final double discount = await ref
          .read(marketRepositoryProvider)
          .validatePromo(_promo.text, subtotal);
      setState(() => _discount = discount);
      if (mounted) showAppSnack(context, 'تم تطبيق خصم ${discount.fmt(0)} ج.م');
    } catch (error) {
      setState(() {
        _discount = 0;
        _promoError = AppErrors.message(error);
      });
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  Future<void> _checkout(MarketCart cart) async {
    final DeliveryQuote? quote = _quote;
    if (quote?.beyondMax ?? false) {
      setState(() => _zoneError = context.l10n.t('marketBeyondMaxFee', <String, Object?>{
            'max': quote!.maxKm?.fmt(0) ?? '',
            'distance': quote.distanceKm?.fmt(2) ?? '',
          }));
      return;
    }
    if (cart.subtotal < widget.zone.minOrder) {
      showAppSnack(
        context,
        'الحد الأدنى للطلب ${widget.zone.minOrder.fmt(0)} ج.م في ${widget.zone.name}',
        error: true,
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final MarketOrder order = await ref.read(marketRepositoryProvider).placeOrder(
            cart: cart,
            address: _address.text.trim().isEmpty ? _point.address : _address.text.trim(),
            point: _point,
            deliveryFee: _fee,
            promoCode: _discount > 0 ? _promo.text.trim() : null,
            discount: _discount,
          );
      ref.read(cartProvider.notifier).clear();
      if (!mounted) return;
      Navigator.of(context).pop();
      if (order.requestId != null) {
        await context.push(AppRoutes.offers(order.requestId!));
      }
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// The fee the sheet shows and sends: the server's answer for the chosen
  /// point, and the screen's fee only until that answer exists.
  double get _fee => _quote?.fee ?? widget.fee;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final MarketCart cart = ref.watch(cartProvider);
    final double subtotal = cart.subtotal;
    final double total = subtotal + _fee - _discount;
    final bool meetsMinimum = subtotal >= widget.zone.minOrder;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.82),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Row(
                  children: <Widget>[
                    Text('سلة الماركت', style: theme.textTheme.titleLarge),
                    const Spacer(),
                    if (!cart.isEmpty)
                      TextButton(
                        onPressed: () => ref.read(cartProvider.notifier).clear(),
                        child: Text('تفريغ', style: TextStyle(color: AppColors.danger)),
                      ),
                  ],
                ),
              ),
              if (cart.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: AppSpacing.lg),
                  child: EmptyView(
                    title: 'سلتك فاضية',
                    message: 'أضف أصناف من الأقسام وهتظهر هنا مع الإجمالي.',
                    icon: Icons.shopping_basket_outlined,
                  ),
                )
              else ...<Widget>[
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    children: <Widget>[
                      ...cart.items.map(
                        (CartLine line) => CartLineTile(
                          line: line,
                          onIncrement: () =>
                              ref.read(cartProvider.notifier).increment(line.product.id),
                          onDecrement: () =>
                              ref.read(cartProvider.notifier).decrement(line.product.id),
                        ),
                      ),
                      Divider(height: 20, color: theme.dividerColor),
                      InfoRow(label: context.l10n.t('receiptSubtotal'), value: '${subtotal.fmt(2)} ج.م'),
                      InfoRow(
                        label: widget.outsideRegion
                            ? (_quote?.distanceKm == null
                                ? context.l10n.t('marketFeeByDistance')
                                : context.l10n.t('marketFeeByDistanceDetail',
                                    <String, Object?>{
                                      'km': _quote!.distanceKm!.fmt(2),
                                      'minutes': _quote?.minutes ?? '',
                                    }))
                            : context.l10n.t('marketFeeInsideZone',
                                <String, Object?>{'zone': widget.zone.name}),
                        value: '${_fee.fmt(2)} ج.م',
                      ),
                      if (_discount > 0)
                        InfoRow(
                          label: context.l10n.t('receiptSumDiscount'),
                          value: '- ${_discount.fmt(2)} ج.م',
                          valueColor: AppColors.accent,
                        ),
                      Divider(height: 20, color: theme.dividerColor),
                      Row(
                        children: <Widget>[
                          Text(context.l10n.t('receiptTotal'), style: theme.textTheme.titleSmall),
                          // A total that carries a delivery the app will not
                          // make is still real information — the fee is what
                          // that distance costs — but it must not read as a
                          // price, so it is greyed and named.
                          if (_quote?.beyondMax ?? false) ...<Widget>[
                            AppSpacing.w8,
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.errorContainer
                                    .withValues(alpha: 0.6),
                                borderRadius: AppRadius.smAll,
                              ),
                              child: Text(
                                context.l10n.t('marketTotalNotOrderable'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          Text(
                            '${total.fmt(2)} ج.م',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: (_quote?.beyondMax ?? false)
                                  ? theme.disabledColor
                                  : AppColors.primaryDark,
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.h12,
                      // A value with a way to change it, not an input that
                      // refuses: the field was read-only but painted as a text
                      // box, so it invited a tap that could not type. The row
                      // says what the address is and the button below changes it.
                      InkWell(
                        onTap: _pricing ? null : _pickPoint,
                        borderRadius: AppRadius.mdAll,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s12,
                            vertical: AppSpacing.s12,
                          ),
                          child: Row(
                            children: <Widget>[
                              const Icon(Icons.home_rounded, size: 20),
                              AppSpacing.w8,
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      context.l10n.t('marketDeliveryAddress'),
                                      style: theme.textTheme.labelSmall,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _address.text.isEmpty
                                          ? context.l10n.t('marketOutsideAddressHint')
                                          : _address.text,
                                      style: theme.textTheme.bodyMedium,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.edit_location_alt_outlined, size: 18),
                            ],
                          ),
                        ),
                      ),
                      AppSpacing.h8,
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _pricing ? null : _pickPoint,
                          icon: const Icon(Icons.edit_location_alt_outlined, size: 18),
                          label: Text(widget.outsideRegion
                              ? context.l10n.t('marketOutsideChangePoint')
                              : 'تغيير موقع التوصيل داخل ${widget.zone.name}'),
                        ),
                      ),
                      if (_zoneError != null || (_quote?.beyondMax ?? false))
                        ...<Widget>[
                        AppSpacing.h8,
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: AppColors.danger.withValues(alpha: 0.1),
                            borderRadius: AppRadius.smAll,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Icon(Icons.error_outline_rounded,
                                  size: 16, color: AppColors.danger),
                              AppSpacing.w8,
                              Expanded(
                                child: Text(
                                  _zoneError ??
                                      context.l10n.t('marketBeyondMaxFee', <String, Object?>{
                                        'max': _quote?.maxKm?.fmt(0) ?? '',
                                        'distance': _quote?.distanceKm?.fmt(2) ?? '',
                                      }),
                                  style: theme.textTheme.labelSmall
                                      ?.copyWith(color: AppColors.danger),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      AppSpacing.h12,
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _promo,
                              textCapitalization: TextCapitalization.characters,
                              decoration: InputDecoration(
                                labelText: 'كود الخصم (اختياري)',
                                prefixIcon: const Icon(Icons.local_offer_outlined),
                                errorText: _promoError,
                                isDense: true,
                              ),
                            ),
                          ),
                          AppSpacing.w8,
                          SizedBox(
                            width: 92,
                            child: OutlinedButton(
                              onPressed: _applying ? null : () => _applyPromo(subtotal),
                              child: Text(_applying ? '...' : 'تطبيق'),
                            ),
                          ),
                        ],
                      ),
                      if (!meetsMinimum) ...<Widget>[
                        AppSpacing.h8,
                        Text(
                          'الحد الأدنى للطلب ${widget.zone.minOrder.fmt(0)} ج.م — '
                          'أضف ${(widget.zone.minOrder - subtotal).fmt(0)} ج.م',
                          style: theme.textTheme.labelSmall?.copyWith(color: AppColors.danger),
                        ),
                      ],
                      AppSpacing.h16,
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.md),
                  child: AppButton(
                    label: 'إتمام الطلب',
                    icon: Icons.check_rounded,
                    loading: _submitting,
                    onPressed: meetsMinimum && !(_quote?.beyondMax ?? false)
                        ? () => _checkout(cart)
                        : null,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/page_bar.dart';
import 'widgets/kitchen_widgets.dart';
import '../../kitchens/domain/entities/kitchen_models.dart';

/// The order as a piece of paper the cook can hand over, send or print.
///
/// Everything on it is the row the order was placed with — the dish names, the
/// unit each line was sold in, its price and quantity, the four sums, and the
/// money that has and has not been paid. Nothing is read from the dish as it is
/// today: changing a price tomorrow must not rewrite yesterday's receipt.
///
/// The share button is the point of the screen. A receipt nobody can send is a
/// screen, not a receipt, so the page is drawn inside a `RepaintBoundary`, the
/// boundary is rendered to a PNG, and the PNG goes to the system share sheet —
/// WhatsApp, print, or a file.
class KitchenReceiptScreen extends ConsumerStatefulWidget {
  const KitchenReceiptScreen({
    super.key,
    required this.order,
    this.kitchenName = '',
  });

  static const String screenKey = 'kitchen-receipt-screen';

  final KitchenOrder order;
  final String kitchenName;

  @override
  ConsumerState<KitchenReceiptScreen> createState() => _KitchenReceiptScreenState();
}

class _KitchenReceiptScreenState extends ConsumerState<KitchenReceiptScreen> {
  final GlobalKey _paper = GlobalKey();
  bool _sharing = false;

  /// Renders the paper at 3× so the picture survives WhatsApp's re-compression
  /// and a home printer.
  Future<void> _share() async {
    setState(() => _sharing = true);
    try {
      final RenderRepaintBoundary? boundary =
          _paper.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('no paper');
      final ui.Image image = await boundary.toImage(pixelRatio: 3);
      final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('no bytes');
      final String name =
          'receipt-${widget.order.reference?.trim().isNotEmpty == true ? widget.order.reference : widget.order.id}.png';
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile.fromData(data.buffer.asUint8List(), name: name, mimeType: 'image/png')],
          fileNameOverrides: <String>[name],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر تجهيز صورة الإيصال. جرّب تاني.')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final KitchenOrder order = widget.order;
    return Scaffold(
      appBar: const AppPageBar(title: 'الإيصال'),
      backgroundColor: AppColors.background,
      body: Column(
        children: <Widget>[
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.s16),
              child: RepaintBoundary(
                key: _paper,
                child: KitchenReceiptPaper(order: order, kitchenName: widget.kitchenName),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.s16, 0, AppSpacing.s16, AppSpacing.s12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey<String>('receipt-share'),
                  onPressed: _sharing ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: Text(_sharing ? 'بنجهّز الصورة…' : 'ابعت الإيصال صورة'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The paper itself, separate from the screen so a test or a render can show it
/// without a share button over it.
class KitchenReceiptPaper extends StatelessWidget {
  const KitchenReceiptPaper({super.key, required this.order, this.kitchenName = ''});

  final KitchenOrder order;
  final String kitchenName;

  @override
  Widget build(BuildContext context) {
    final String reference =
        (order.reference ?? '').trim().isEmpty ? order.id : order.reference!.trim();
    final double paid = (order.total - _due).clamp(0, order.total).toDouble();
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  kitchenName.trim().isEmpty ? 'الإيصال' : kitchenName.trim(),
                  key: const ValueKey<String>('receipt-kitchen'),
                  style: AppTextStyles.h3(AppColors.textPrimary),
                ),
              ),
              Text(
                reference,
                key: const ValueKey<String>('receipt-reference'),
                style: AppTextStyles.h3(AppColors.primaryDark),
              ),
            ],
          ),
          AppSpacing.h4,
          Text(
            // `Dates.full` is «d MMM yyyy، h:mm a» — the date *and* the time.
            // Appending anything else printed the time twice.
            order.createdAt == null ? '—' : Dates.full(order.createdAt!),
            key: const ValueKey<String>('receipt-when'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h12,
          const Divider(height: 1),
          AppSpacing.h12,
          _itemsTable(context),
          AppSpacing.h12,
          const Divider(height: 1),
          AppSpacing.h12,
          _sums(context),
          AppSpacing.h12,
          _payment(context, paid),
        ],
      ),
    );
  }

  /// What is still owed at the door. The order stores the two halves; when the
  /// row predates them, the deposit status is the only evidence and the receipt
  /// says «غير معروف» rather than inventing a number.
  double get _due {
    if (order.dueAmount != null) return order.dueAmount!;
    if (order.paidAmount != null) return (order.total - order.paidAmount!).clamp(0, order.total);
    return 0;
  }

  double? get _paid => order.paidAmount;

  Widget _itemsTable(BuildContext context) {
    final TextStyle head = AppTextStyles.caption11(AppColors.textSecondary);
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(flex: 3, child: Text('الصنف', style: head)),
            Expanded(flex: 2, child: Text('الوحدة', style: head, textAlign: TextAlign.center)),
            Expanded(flex: 2, child: Text('السعر', style: head, textAlign: TextAlign.center)),
            Expanded(flex: 2, child: Text('الكمية', style: head, textAlign: TextAlign.center)),
            Expanded(flex: 3, child: Text('إجمالي الصنف', style: head, textAlign: TextAlign.end)),
          ],
        ),
        AppSpacing.h8,
        for (final KitchenOrderItem item in order.items) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s8),
            child: Row(
              children: <Widget>[
                Expanded(
                  flex: 3,
                  child: Text(item.name, style: AppTextStyles.body13(AppColors.textPrimary)),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    // A blank unit cell reads as a missing feature. The unit is
                    // the thing that stops the argument about whether a plate of
                    // كشرى costs 60 or a kilo does, so it always says something.
                    item.unit.trim().isEmpty ? 'وحدة غير محددة' : item.unit,
                    key: ValueKey<String>('receipt-unit-${item.dishId}'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    kitchenMoney(item.unitPrice),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    '${item.qty}',
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    kitchenMoney(item.unitPrice * item.qty),
                    style: AppTextStyles.body13(AppColors.textPrimary),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _sums(BuildContext context) => Column(
        children: <Widget>[
          _row('الأكل', order.subtotal),
          if (order.deliveryFee > 0) _row('التوصيل', order.deliveryFee),
          if (order.serviceFee > 0) _row('خدمة المنصة', order.serviceFee),
          if (order.discount > 0) _row('خصم', -order.discount),
          AppSpacing.h8,
          const Divider(height: 1),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(child: Text('الإجمالي', style: AppTextStyles.h4(AppColors.textPrimary))),
              Text(
                kitchenMoney(order.total),
                key: const ValueKey<String>('receipt-total'),
                style: AppTextStyles.h2(AppColors.primaryDark),
              ),
            ],
          ),
        ],
      );

  Widget _payment(BuildContext context, double paid) {
    final bool inFull = _due <= 0;
    final String method = switch (order.paymentMethod) {
      'cash' => 'كاش عند التسليم',
      'wallet' => 'محفظة',
      'instapay' => 'إنستا باي',
      'visa' => 'بطاقة',
      final String other => other,
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: AppRadius.mdAll,
      ),
      child: Column(
        children: <Widget>[
          _row('المدفوع', _paid),
          AppSpacing.h4,
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  inFull ? 'الباقي' : 'الباقي عند التسليم',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ),
              Text(
                inFull ? 'مدفوع بالكامل' : kitchenMoney(_due),
                key: const ValueKey<String>('receipt-due'),
                style: AppTextStyles.body13Strong(
                  inFull ? AppColors.success : AppColors.primaryDeep,
                ),
              ),
            ],
          ),
          AppSpacing.h4,
          Row(
            children: <Widget>[
              Expanded(
                child: Text('طريقة الدفع', style: AppTextStyles.caption11(AppColors.textSecondary)),
              ),
              Text(
                method,
                key: const ValueKey<String>('receipt-method'),
                style: AppTextStyles.body13(AppColors.textPrimary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, double? value) => Row(
        children: <Widget>[
          Expanded(
            child: Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
          ),
          Text(
            value == null ? 'غير معروف' : kitchenMoney(value.abs()),
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
        ],
      );
}

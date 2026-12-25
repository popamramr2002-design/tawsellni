import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/page_bar.dart';
import '../../kitchens/domain/entities/kitchen_models.dart';
import 'widgets/kitchen_widgets.dart';

/// The order as a piece of paper the cook can hand over, send or print.
///
/// Every value is the row the order was placed with — the dish names, the unit
/// each line was sold in, its price and quantity, the four sums, and the money
/// that has and has not been paid. Nothing is read from the dish as it is today
/// and nothing is computed here: changing a price tomorrow must not rewrite
/// yesterday's receipt.
///
/// Two rules shape the design. **Colour never carries meaning**: the status, the
/// total and the remaining line all read in black on white, because a receipt
/// ends up on a thermal printer sooner or later. And **the share button is the
/// point of the screen**: the paper is drawn inside a `RepaintBoundary`, rendered
/// at 3× and handed to the system share sheet, because a receipt nobody can send
/// is a screen, not a receipt.
class KitchenReceiptScreen extends ConsumerStatefulWidget {
  const KitchenReceiptScreen({
    super.key,
    required this.order,
    this.kitchenName = '',
    this.kitchenArea = '',
  });

  static const String screenKey = 'kitchen-receipt-screen';

  final KitchenOrder order;
  final String kitchenName;
  final String kitchenArea;

  @override
  ConsumerState<KitchenReceiptScreen> createState() => _KitchenReceiptScreenState();
}

class _KitchenReceiptScreenState extends ConsumerState<KitchenReceiptScreen> {
  final GlobalKey _paper = GlobalKey();
  bool _sharing = false;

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
                child: KitchenReceiptPaper(
                  order: widget.order,
                  kitchenName: widget.kitchenName,
                  kitchenArea: widget.kitchenArea,
                ),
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
  const KitchenReceiptPaper({
    super.key,
    required this.order,
    this.kitchenName = '',
    this.kitchenArea = '',
  });

  final KitchenOrder order;
  final String kitchenName;
  final String kitchenArea;

  String get reference =>
      (order.reference ?? '').trim().isEmpty ? order.id : order.reference!.trim();

  /// What is still owed at the door. The order stores the two halves; on a row
  /// that predates them the receipt says «غير معروف» rather than inventing one.
  double? get due => order.dueAmount;

  double? get paid => order.paidAmount;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(4),
      ),
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _header(context),
          _rule(),
          _items(context),
          _rule(),
          _sums(context),
          _rule(),
          _payment(context),
          _rule(),
          _footer(context),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- sections

  Widget _header(BuildContext context) {
    final String name = kitchenName.trim().isEmpty ? 'عمهم' : kitchenName.trim();
    final String initial = name.characters.first;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // An outlined initial, not a filled disc: the same mark prints on paper.
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.textPrimary, width: 1.5),
          ),
          child: Text(initial, style: AppTextStyles.h3(AppColors.textPrimary)),
        ),
        AppSpacing.w8,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                name,
                key: const ValueKey<String>('receipt-kitchen'),
                style: AppTextStyles.h4(AppColors.textPrimary),
              ),
              if (kitchenArea.trim().isNotEmpty)
                Text(kitchenArea.trim(), style: AppTextStyles.caption11(AppColors.textSecondary)),
              AppSpacing.h4,
              Text(
                order.createdAt == null ? '—' : Dates.full(order.createdAt!),
                key: const ValueKey<String>('receipt-when'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
              AppSpacing.h4,
              // Under the kitchen's name, not under the reference: a chip
              // attached to the badge reads as if it described the badge, and on
              // a printed page nobody can hover to find out.
              Align(alignment: AlignmentDirectional.centerStart, child: _statusChip(context)),
            ],
          ),
        ),
        AppSpacing.w8,
        _pill(reference, key: 'receipt-reference', strong: true),
      ],
    );
  }

  /// The payment state belongs at the top, where someone looks first.
  Widget _statusChip(BuildContext context) {
    final (String label, bool filled) = switch ((paid, due)) {
      (null, _) => ('غير معروف', false),
      (_, final double d) when d <= 0 => ('مدفوع بالكامل', true),
      (final double p, _) when p <= 0 => ('غير مدفوع', false),
      _ => ('مدفوع جزئياً', false),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        // Filled for paid, outlined for everything else — and both carry the
        // word, so black on white still says the same thing.
        color: filled ? AppColors.textPrimary : null,
        border: Border.all(color: AppColors.textPrimary),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        key: const ValueKey<String>('receipt-status'),
        style: AppTextStyles.caption11(filled ? AppColors.surface : AppColors.textPrimary),
      ),
    );
  }

  Widget _items(BuildContext context) {
    final TextStyle head = AppTextStyles.caption11(AppColors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text('الصنف', style: head)),
            SizedBox(
              width: 96,
              // No currency in this heading: every money row below prints it,
              // and «(ج.م)» wrapped the heading to two lines at 320.
              child: Text('الكمية × السعر', style: head, textAlign: TextAlign.end),
            ),
            SizedBox(
              width: 78,
              child: Text('الإجمالي', style: head, textAlign: TextAlign.end),
            ),
          ],
        ),
        AppSpacing.h8,
        for (final KitchenOrderItem item in order.items) ...<Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(item.name, style: AppTextStyles.body13Strong(AppColors.textPrimary)),
                    AppSpacing.h2,
                    _unitChip(item),
                  ],
                ),
              ),
              SizedBox(
                width: 96,
                child: Text(
                  // The currency is in the heading, once, the way a printed
                  // table does it; «2 × ج.م 60.00» reads awkwardly.
                  '${item.qty} × ${item.unitPrice.toStringAsFixed(2)}',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                  textAlign: TextAlign.end,
                ),
              ),
              SizedBox(
                width: 78,
                child: Text(
                  kitchenMoney(item.unitPrice * item.qty),
                  style: AppTextStyles.body13(AppColors.textPrimary),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          if (item != order.items.last) _dotted(),
        ],
      ],
    );
  }

  /// The unit is the star of this receipt: it settles whether a plate of كشرى
  /// costs 60 or a kilo does. It rides beside the dish as a chip rather than
  /// taking a column from the name, and it never prints blank.
  Widget _unitChip(KitchenOrderItem item) => Container(
        key: ValueKey<String>('receipt-unit-${item.dishId}'),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          item.unit.trim().isEmpty ? 'وحدة غير محددة' : item.unit,
          style: AppTextStyles.caption11(AppColors.textSecondary),
        ),
      );

  Widget _sums(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _sumRow('الأكل', order.subtotal),
          if (order.deliveryFee > 0) _sumRow('التوصيل', order.deliveryFee),
          if (order.serviceFee > 0) _sumRow('خدمة المنصة', order.serviceFee),
          if (order.discount > 0) _sumRow('خصم', -order.discount),
          AppSpacing.h8,
          Container(
            padding: const EdgeInsets.only(top: AppSpacing.s8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.textPrimary, width: 1.5)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(child: Text('الإجمالي', style: AppTextStyles.h4(AppColors.textPrimary))),
                Text(
                  kitchenMoney(order.total),
                  key: const ValueKey<String>('receipt-total'),
                  style: AppTextStyles.h2(AppColors.textPrimary),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _payment(BuildContext context) {
    final bool inFull = (due ?? 1) <= 0;
    final (IconData icon, String method) = switch (order.paymentMethod) {
      'cash' => (Icons.payments_outlined, 'كاش عند التسليم'),
      'wallet' => (Icons.account_balance_wallet_outlined, 'محفظة'),
      'instapay' => (Icons.bolt_outlined, 'إنستا باي'),
      'visa' => (Icons.credit_card_outlined, 'بطاقة'),
      (final String other) => (Icons.payments_outlined, other),
    };
    return Container(
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.textPrimary),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 16, color: AppColors.textPrimary),
              AppSpacing.w8,
              Expanded(child: Text(method, style: AppTextStyles.body13(AppColors.textPrimary))),
            ],
          ),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: Text('المدفوع', style: AppTextStyles.caption11(AppColors.textSecondary)),
              ),
              Text(
                paid == null ? 'غير معروف' : kitchenMoney(paid!),
                key: const ValueKey<String>('receipt-paid'),
                style: AppTextStyles.body13(AppColors.textSecondary),
              ),
            ],
          ),
          AppSpacing.h4,
          // The loudest number in this block: it is what the captain collects.
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  inFull ? 'الباقي' : 'الباقي عند التسليم',
                  style: AppTextStyles.body13Strong(AppColors.textPrimary),
                ),
              ),
              Text(
                inFull ? 'مدفوع بالكامل' : (due == null ? 'غير معروف' : kitchenMoney(due!)),
                key: const ValueKey<String>('receipt-due'),
                style: AppTextStyles.h3(AppColors.textPrimary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'شكراً لطلبك من عمهم',
            key: const ValueKey<String>('receipt-thanks'),
            style: AppTextStyles.body13(AppColors.textPrimary),
            textAlign: TextAlign.center,
          ),
          AppSpacing.h4,
          Text(
            'عمهم · أكل بيتي · إيصال $reference',
            style: AppTextStyles.caption11(AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
          AppSpacing.h8,
          // The captain scans this at the door: the payload is the reference
          // itself, not a link that means nothing to anyone standing there.
          Center(
            child: QrImageView(
              key: const ValueKey<String>('receipt-qr'),
              data: reference,
              size: 64,
              padding: EdgeInsets.zero,
              backgroundColor: AppColors.surface,
              eyeStyle: const QrEyeStyle(
                eyeShape: QrEyeShape.square,
                color: Color(0xFF000000),
              ),
              dataModuleStyle: const QrDataModuleStyle(
                dataModuleShape: QrDataModuleShape.square,
                color: Color(0xFF000000),
              ),
            ),
          ),
        ],
      );

  // ------------------------------------------------------------------ pieces

  Widget _pill(String text, {required String key, bool strong = false}) => Container(
        key: ValueKey<String>(key),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.textPrimary),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          text,
          style: strong
              ? AppTextStyles.body13Strong(AppColors.textPrimary)
              : AppTextStyles.caption11(AppColors.textPrimary),
        ),
      );

  Widget _rule() => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
        child: Container(height: 1, color: AppColors.textPrimary),
      );

  Widget _dotted() => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final int dashes = (constraints.maxWidth / 6).floor();
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List<Widget>.generate(
                dashes,
                (_) => Container(width: 3, height: 1, color: AppColors.border),
              ),
            );
          },
        ),
      );

  Widget _sumRow(String label, double value) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.s4),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(label, style: AppTextStyles.caption11(AppColors.textSecondary))),
            Text(
              kitchenMoney(value.abs()),
              style: AppTextStyles.body13(AppColors.textSecondary),
            ),
          ],
        ),
      );
}

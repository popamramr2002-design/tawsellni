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
/// Three rules shape the design.
///
/// **Structure first, colour on top.** An earlier pass removed the colour and
/// kept only rules, on the argument that a receipt ends up on a thermal printer.
/// That was wrong, and it is written down here so the next person does not repeat
/// it: a receipt gets printed black and white *and* sent on WhatsApp, and the
/// image on WhatsApp is the copy most customers actually see. The answer is
/// borders **plus** colour, and the borders have to carry the whole meaning on
/// their own so that a mono print still reads. Colour is a bonus laid on top,
/// never the only thing that says "paid".
///
/// **A table, not a list.** Every item row is separated from the next by a line,
/// and the columns are separated by lines too, so the price can be read across
/// from the dish without following a dotted trail with your eye.
///
/// **The share button is the point of the screen**: the paper is drawn inside a
/// `RepaintBoundary`, rendered at 3× and handed to the system share sheet,
/// because a receipt nobody can send is a screen, not a receipt.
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

  /// Which ink the paper on screen is drawn in right now.
  ///
  /// The paper is one widget with one palette swapped, never two layouts: two
  /// layouts drift the first time either changes. The mono copy is drawn by
  /// flipping this, waiting for the frame, capturing, and flipping back, so the
  /// thing that is exported is the thing that was on screen and not a parallel
  /// rendering path that could disagree with it.
  bool _mono = false;

  Future<void> _export({required bool mono}) async {
    setState(() {
      _sharing = true;
      _mono = mono;
    });
    try {
      // The frame with the swapped palette has to be painted before it can be
      // captured: `endOfFrame` is the boundary between the two.
      await WidgetsBinding.instance.endOfFrame;
      final RenderRepaintBoundary? boundary =
          _paper.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('no paper');
      final ui.Image image = await boundary.toImage(pixelRatio: 3);
      final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('no bytes');
      final String reference = widget.order.reference?.trim().isNotEmpty == true
          ? widget.order.reference!.trim()
          : widget.order.id;
      final String name = 'receipt-$reference${mono ? '-print' : ''}.png';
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
      if (mounted) {
        setState(() {
          _sharing = false;
          _mono = false;
        });
      }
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
                  mono: _mono,
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.s16, 0, AppSpacing.s16, AppSpacing.s12),
              child: Row(
                children: <Widget>[
                  // The colour copy is the one that goes on WhatsApp.
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      key: const ValueKey<String>('receipt-share'),
                      onPressed: _sharing ? null : () => _export(mono: false),
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: Text(_sharing ? 'بنجهّز…' : 'مشاركة'),
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    ),
                  ),
                  AppSpacing.w8,
                  // And the mono copy is the one that comes out of a printer,
                  // so it is a button of its own and not a setting somewhere.
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('receipt-print'),
                      onPressed: _sharing ? null : () => _export(mono: true),
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: const Text('طباعة'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    ),
                  ),
                ],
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
    this.mono = false,
  });

  final KitchenOrder order;
  final String kitchenName;
  final String kitchenArea;

  /// Black and white, for the printer.
  ///
  /// The owner's answer was better than either of ours: «ممكن نعملة الوان وعند
  /// الطباعة تكون ابيض واسود» — one layout, two palettes, chosen by the action.
  /// So this is not a second receipt: it is the same widget with its ink swapped.
  /// Nothing here changes what is printed, only how it is inked, and the words
  /// that carry the meaning are in both versions.
  final bool mono;

  /// Money that is in.
  Color get _paidInk => mono ? AppColors.textPrimary : AppColors.success;

  /// Money still owed: amber on screen, and on paper it is the heavier weight
  /// plus the label «الباقي عند التسليم» that says so.
  Color get _dueInk => mono
      ? AppColors.textPrimary
      : (due == null ? AppColors.textSecondary : ((due ?? 0) <= 0 ? AppColors.success : AppColors.warning));

  /// The order's worth, in the brand colour on screen.
  Color get _totalInk => mono ? AppColors.textPrimary : AppColors.primary;

  /// The header row's tint prints as a light grey, which is still a band.
  Color get _headerFill => mono ? AppColors.surfaceMuted : AppColors.tint;

  /// The rules between the cells: dark enough to survive a thermal print.
  Color get _cellRule => mono ? AppColors.textSecondary : AppColors.border;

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
                style: AppTextStyles.h3(AppColors.textPrimary),
              ),
              if (kitchenArea.trim().isNotEmpty)
                Text(kitchenArea.trim(), style: AppTextStyles.body13(AppColors.textSecondary)),
              AppSpacing.h4,
              Text(
                order.createdAt == null ? '—' : Dates.full(order.createdAt!),
                key: const ValueKey<String>('receipt-when'),
                style: AppTextStyles.body13(AppColors.textSecondary),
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
  ///
  /// Filled, in the design system's status colours: green when nothing is owed,
  /// amber when part of it is, red when none of it is. The word is on the chip in
  /// every case, so a black-and-white print of this page still says which state
  /// the order is in.
  Widget _statusChip(BuildContext context) {
    // In mono the chip keeps the same box and loses the fill: an outlined box
    // with the words in it, which is what a black-and-white print can carry.
    final (String label, Color fill, Color ink) = mono
        ? switch ((paid, due)) {
            (null, _) => ('غير معروف', AppColors.surface, AppColors.textSecondary),
            (_, final double d) when d <= 0 => ('مدفوع بالكامل', AppColors.surface, AppColors.textPrimary),
            (final double p, _) when p <= 0 => ('غير مدفوع', AppColors.surface, AppColors.textPrimary),
            _ => ('مدفوع جزئياً', AppColors.surface, AppColors.textPrimary),
          }
        : switch ((paid, due)) {
            (null, _) => ('غير معروف', AppColors.tint, AppColors.textSecondary),
            (_, final double d) when d <= 0 => ('مدفوع بالكامل', AppColors.successBg, AppColors.success),
            (final double p, _) when p <= 0 => ('غير مدفوع', AppColors.dangerBg, AppColors.danger),
            _ => ('مدفوع جزئياً', AppColors.warningBg, AppColors.warning),
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: 3),
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: ink, width: mono ? 1.2 : 1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        key: const ValueKey<String>('receipt-status'),
        style: AppTextStyles.body13Strong(ink),
      ),
    );
  }

  /// A table with lines between the rows **and** between the columns.
  ///
  /// It was a list with a dotted line under each row, which made the reader
  /// follow a trail with their eye to find which price belonged to which dish.
  /// The columns are the same three as before, the header row is tinted and bold,
  /// and the rules are the design system's border colour so the table sits in the
  /// page rather than on top of it.
  Widget _items(BuildContext context) {
    final TextStyle head = AppTextStyles.body13Strong(AppColors.textPrimary);
    // Not const: the border colour is a theme token, and a token is read at
    // build time so the table repaints when the theme does.
    final TableBorder border = TableBorder(
      top: BorderSide(color: AppColors.textPrimary, width: 1.4),
      bottom: BorderSide(color: AppColors.textPrimary, width: 1.4),
      horizontalInside: BorderSide(color: _cellRule),
      verticalInside: BorderSide(color: _cellRule),
    );
    const EdgeInsets cell = EdgeInsets.symmetric(
      horizontal: AppSpacing.s8,
      vertical: AppSpacing.s8,
    );
    return Table(
      key: const ValueKey<String>('receipt-table'),
      border: border,
      columnWidths: const <int, TableColumnWidth>{
        0: FlexColumnWidth(),
        1: FixedColumnWidth(88),
        2: FixedColumnWidth(86),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: <TableRow>[
        TableRow(
          decoration: BoxDecoration(color: _headerFill),
          children: <Widget>[
            Padding(
              padding: cell,
              child: Text('الصنف', style: head, textAlign: TextAlign.start),
            ),
            Padding(
              padding: cell,
              child: Text('الكمية × السعر', style: head, textAlign: TextAlign.end),
            ),
            Padding(
              padding: cell,
              child: Text('الإجمالي', style: head, textAlign: TextAlign.end),
            ),
          ],
        ),
        for (final KitchenOrderItem item in order.items)
          TableRow(
            children: <Widget>[
              Padding(
                padding: cell,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.name,
                      style: AppTextStyles.label14Strong(AppColors.textPrimary),
                    ),
                    AppSpacing.h2,
                    _unitChip(item),
                  ],
                ),
              ),
              Padding(
                padding: cell,
                child: Text(
                  // The currency is on the line total, once per row: the unit
                  // price column is a multiplication, not a price on its own.
                  '${item.qty} × ${item.unitPrice.toStringAsFixed(2)}',
                  style: AppTextStyles.body13(AppColors.textSecondary),
                  textAlign: TextAlign.end,
                ),
              ),
              Padding(
                padding: cell,
                child: Text(
                  kitchenMoney(item.unitPrice * item.qty),
                  style: AppTextStyles.label14Strong(AppColors.textPrimary),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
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
          color: AppColors.surface,
          border: Border.all(color: AppColors.textSecondary),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          item.unit.trim().isEmpty ? 'وحدة غير محددة' : item.unit,
          style: AppTextStyles.caption11Strong(AppColors.textPrimary),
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
                Expanded(
                  child: Text('الإجمالي', style: AppTextStyles.h3(AppColors.textPrimary)),
                ),
                Text(
                  kitchenMoney(order.total),
                  key: const ValueKey<String>('receipt-total'),
                  // The brand colour: the palette already has one colour that
                  // means "this is the number that matters". Not a second palette.
                  style: AppTextStyles.h2(_totalInk),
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
                child: Text('المدفوع', style: AppTextStyles.body13(AppColors.textSecondary)),
              ),
              Text(
                paid == null ? 'غير معروف' : kitchenMoney(paid!),
                key: const ValueKey<String>('receipt-paid'),
                // Green: money that is in. The word «المدفوع» is on the left, so
                // a mono print loses nothing.
                // Regular weight in mono: the remaining line is the heavy one,
                // so the pair still reads as "this is in, that is still owed"
                // when the colour is gone.
                style: mono
                    ? AppTextStyles.label14(AppColors.textPrimary)
                    : AppTextStyles.label14Strong(
                        paid == null ? AppColors.textSecondary : _paidInk,
                      ),
              ),
            ],
          ),
          AppSpacing.h4,
          // The loudest number in this block: it is what the captain collects.
          // Amber while any of it is still owed, green when it is all in, and the
          // label always names which of the two it is.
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
                style: AppTextStyles.h2(_dueInk),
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
            style: AppTextStyles.label14Strong(AppColors.textPrimary),
            textAlign: TextAlign.center,
          ),
          AppSpacing.h4,
          Text(
            'عمهم · أكل بيتي · إيصال $reference',
            style: AppTextStyles.body13(AppColors.textSecondary),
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
              ? AppTextStyles.label14Strong(AppColors.textPrimary)
              : AppTextStyles.body13(AppColors.textPrimary),
        ),
      );

  Widget _rule() => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
        child: Container(height: 1, color: AppColors.textPrimary),
      );

  Widget _sumRow(String label, double value) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.s4),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(label, style: AppTextStyles.body13(AppColors.textSecondary))),
            Text(
              kitchenMoney(value.abs()),
              style: AppTextStyles.label14(AppColors.textPrimary),
            ),
          ],
        ),
      );
}

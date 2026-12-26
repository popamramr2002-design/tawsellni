import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/receipt/receipt_qr.dart';
import '../../../core/receipts/receipt_block.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../rider_orders/domain/entities/offer_and_trip.dart';

/// The customer's receipt for a finished ride.
///
/// Item 119 of the agreement list, and the owner's answer on what it carries:
/// the reference, the date and time, the captain and the plate, the two ends of
/// the trip, the distance, then the money as lines, then how it was paid.
///
/// Two rules from him, both visible in this file: the total is the last line and
/// the biggest, and a line appears only when it was actually charged — no
/// «انتظار ٠» and no empty promo. The amounts are the trip's own recorded
/// numbers; nothing here recomputes a fare, because a receipt that can disagree
/// with the wallet by one pound is worse than no receipt.
///
/// The captain's commission is deliberately absent: what the platform took is
/// between the platform and the captain, and printing it on the customer's copy
/// invites an argument about a number he was never charged.
class TripReceiptScreen extends StatelessWidget {
  const TripReceiptScreen({super.key, required this.trip});

  final Trip trip;

  static const String screenKey = 'trip-receipt-screen';

  String _paymentWords(BuildContext context) => switch (trip.paymentMethod) {
        'wallet' => context.l10n.t('kitchenPaymentWallet'),
        'visa' => context.l10n.t('kitchenPaymentVisa'),
        'instapay' => context.l10n.t('kitchenPaymentInstapay'),
        _ => context.l10n.t('kitchenPaymentCash'),
      };

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final DateTime? at = trip.completedAt ?? trip.startedAt ?? trip.acceptedAt;

    return Scaffold(
      key: const ValueKey<String>(TripReceiptScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.t('tripReceiptTitle'))),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: <Widget>[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        l10n.t('tripReceiptTitle'),
                        style: AppTextStyles.h2(AppColors.textPrimary),
                      ),
                    ),
                    ReceiptQr(data: trip.id, size: 56),
                  ],
                ),
                AppSpacing.h8,
                if (at != null)
                  Text(
                    Dates.dayShort(at),
                    key: const ValueKey<String>('trip-receipt-date'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                AppSpacing.h16,
                _fact(context, 'tripReceiptCaptain',
                    (trip.captain.name ?? '').trim().isEmpty ? '—' : trip.captain.name!),
                if ((trip.captain.plate ?? '').trim().isNotEmpty)
                  _fact(context, 'tripReceiptPlate', trip.captain.plate!),
                _fact(context, 'tripReceiptFrom', trip.pickupAddress ?? '—'),
                _fact(context, 'tripReceiptTo', trip.dropAddress ?? '—'),
                if (trip.distanceKm > 0)
                  _fact(context, 'tripReceiptDistance',
                      '${trip.distanceKm.toStringAsFixed(1)} ${context.l10n.t('km')}'),
              ],
            ),
          ),
          AppSpacing.h12,
          // The money, in the one arrangement every receipt uses.
          ReceiptBlock(
            semanticKey: 'trip-receipt-money',
            lines: <ReceiptLine>[
              ReceiptLine(
                l10n.t('tripReceiptFare'),
                Numbers.money(trip.finalPrice),
                kind: ReceiptLineKind.plain,
              ),
              ReceiptLine(
                l10n.t('tripReceiptPayment'),
                _paymentWords(context),
                kind: ReceiptLineKind.plain,
              ),
              // The fare is the component and this is what was paid. On a trip
              // with one component they are the same number, and the labels are
              // what keep that from reading as a duplicate — the receipt never
              // invents a line to fill the gap.
              ReceiptLine(
                l10n.t('tripReceiptPaid'),
                Numbers.money(trip.finalPrice),
                kind: ReceiptLineKind.total,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fact(BuildContext context, String labelKey, String value) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.s8),
        child: Row(
          children: <Widget>[
            Text(context.l10n.t(labelKey),
                style: AppTextStyles.caption11(AppColors.textSecondary)),
            AppSpacing.w8,
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: AppTextStyles.body13(AppColors.textPrimary),
              ),
            ),
          ],
        ),
      );
}

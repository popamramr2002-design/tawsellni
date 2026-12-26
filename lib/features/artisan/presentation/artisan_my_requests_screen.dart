import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/artisan_models.dart';
import '../providers/artisan_providers.dart';

/// What came back on the customer's jobs, with his own number beside every
/// answer so a 400 against a 200 reads as a choice, not a number.
class ArtisanMyRequestsScreen extends ConsumerWidget {
  const ArtisanMyRequestsScreen({super.key});

  static const String screenKey = 'artisan-my-requests-screen';

  Future<void> _accept(BuildContext context, WidgetRef ref, ArtisanQuote quote) async {
    final AppLocalizations l10n = context.l10n;
    try {
      await ref.read(artisanRepositoryProvider).acceptQuote(quote.id);
      if (!context.mounted) return;
      showAppSnack(context, l10n.t('artisanQuoteAccepted'));
    } catch (_) {
      if (context.mounted) {
        showAppSnack(context, l10n.t('artisanAcceptFailed'), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<List<ArtisanRequest>> requests = ref.watch(myArtisanRequestsProvider);

    return ServiceScaffold(
      serviceId: 'artisan',
      title: l10n.t('artisanMyRequests'),
      screenKey: const ValueKey<String>(ArtisanMyRequestsScreen.screenKey),
      body: requests.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => EmptyState(
          key: const ValueKey<String>('artisan-requests-error'),
          title: l10n.t('artisanRequestsFailed'),
          message: '',
          icon: Icons.error_outline_rounded,
        ),
        data: (List<ArtisanRequest> rows) {
          if (rows.isEmpty) {
            return EmptyState(
              key: const ValueKey<String>('artisan-requests-empty'),
              title: l10n.t('artisanNoRequests'),
              message: l10n.t('artisanNoRequestsHint'),
              icon: Icons.handyman_outlined,
            );
          }
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: <Widget>[
              for (final ArtisanRequest request in rows) ...<Widget>[
                _RequestCard(
                  request: request,
                  onAccept: (ArtisanQuote quote) => _accept(context, ref, quote),
                ),
                AppSpacing.h12,
              ],
            ],
          );
        },
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request, required this.onAccept});

  final ArtisanRequest request;
  final ValueChanged<ArtisanQuote> onAccept;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return AppCard(
      key: ValueKey<String>('artisan-request-${request.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(request.title, style: AppTextStyles.label14(AppColors.textPrimary)),
              ),
              Text(
                Numbers.money(request.expectedPrice),
                key: ValueKey<String>('artisan-expected-${request.id}'),
                style: AppTextStyles.h3(),
              ),
            ],
          ),
          AppSpacing.h4,
          Text(
            '${l10n.t('artisanYourNumber')} • ${request.address}',
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h12,
          if (request.quotes.isEmpty)
            Text(l10n.t('artisanNoQuotes'), style: AppTextStyles.caption11(AppColors.textSecondary))
          else
            for (final ArtisanQuote quote in request.quotes) ...<Widget>[
              _QuoteRow(
                quote: quote,
                expectedPrice: request.expectedPrice,
                onAccept: request.isOpen && quote.isPending ? () => onAccept(quote) : null,
              ),
              AppSpacing.h8,
            ],
        ],
      ),
    );
  }
}

class _QuoteRow extends StatelessWidget {
  const _QuoteRow({
    required this.quote,
    required this.expectedPrice,
    required this.onAccept,
  });

  final ArtisanQuote quote;
  final double expectedPrice;
  final VoidCallback? onAccept;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final double gap = quote.gapAgainst(expectedPrice);
    final String gapText = quote.isPlainAcceptance(expectedPrice)
        ? l10n.t('artisanQuoteSame')
        : gap > 0
            ? '${l10n.t('artisanQuoteHigher')} ${Numbers.money(gap)}'
            : '${l10n.t('artisanQuoteLower')} ${Numbers.money(-gap)}';

    return Container(
      key: ValueKey<String>('artisan-quote-${quote.id}'),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: AppRadius.lgAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(Numbers.money(quote.amount), style: AppTextStyles.h3(AppColors.success)),
              AppSpacing.w8,
              Expanded(
                child: Text(gapText, style: AppTextStyles.caption11(AppColors.textSecondary)),
              ),
              if (onAccept != null)
                AppButton(
                  key: ValueKey<String>('artisan-accept-${quote.id}'),
                  label: l10n.t('artisanAccept'),
                  onPressed: onAccept,
                ),
            ],
          ),
          if (quote.note.isNotEmpty) ...<Widget>[
            AppSpacing.h4,
            Text(quote.note, style: AppTextStyles.body13()),
          ],
        ],
      ),
    );
  }
}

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
import '../../auth/presentation/providers/auth_controller.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/artisan_models.dart';
import '../providers/artisan_providers.dart';

/// The craftsman's board: the jobs customers posted, with the price each one
/// had in mind, and his own answer on the card once he has sent it.
///
/// His model is a negotiation, so the customer's number is on the card before
/// the artisan types anything: he is answering an offer, not pricing blind.
class ArtisanBoardScreen extends ConsumerWidget {
  const ArtisanBoardScreen({super.key});

  static const String screenKey = 'artisan-board-screen';

  Future<void> _openPriceSheet(
    BuildContext context,
    WidgetRef ref,
    ArtisanRequest request,
  ) async {
    final String? userId = ref.read(currentUserProvider)?.id;
    ArtisanQuote? mine;
    for (final ArtisanQuote quote in request.quotes) {
      if (quote.artisanId == userId) mine = quote;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.md,
          right: AppSpacing.md,
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom + AppSpacing.md,
        ),
        child: _PriceSheet(request: request, mine: mine),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<List<ArtisanRequest>> open = ref.watch(openArtisanRequestsProvider);
    final String? userId = ref.watch(currentUserProvider)?.id;

    return ServiceScaffold(
      serviceId: 'artisan',
      title: l10n.t('artisanBoard'),
      screenKey: const ValueKey<String>(ArtisanBoardScreen.screenKey),
      body: open.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => EmptyState(
          key: const ValueKey<String>('artisan-board-error'),
          title: l10n.t('artisanBoardFailed'),
          message: '',
          icon: Icons.error_outline_rounded,
        ),
        data: (List<ArtisanRequest> rows) {
          if (rows.isEmpty) {
            return EmptyState(
              key: const ValueKey<String>('artisan-board-empty'),
              title: l10n.t('artisanBoardEmpty'),
              message: l10n.t('artisanBoardEmptyHint'),
              icon: Icons.work_outline_rounded,
            );
          }
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: <Widget>[
              for (final ArtisanRequest request in rows) ...<Widget>[
                AppCard(
                  key: ValueKey<String>('artisan-board-${request.id}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              request.title,
                              style: AppTextStyles.label14(AppColors.textPrimary),
                            ),
                          ),
                          Text(
                            Numbers.money(request.expectedPrice),
                            key: ValueKey<String>('artisan-board-expected-${request.id}'),
                            style: AppTextStyles.h3(AppColors.success),
                          ),
                        ],
                      ),
                      AppSpacing.h4,
                      Text(
                        l10n.t('artisanCustomerNumber'),
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                      AppSpacing.h8,
                      Text(request.description, style: AppTextStyles.body13()),
                      AppSpacing.h4,
                      Text(request.address, style: AppTextStyles.caption11(AppColors.textSecondary)),
                      AppSpacing.h12,
                      if (_myQuote(request, userId) != null)
                        Text(
                          '${l10n.t('artisanYourPrice')}: '
                          '${Numbers.money(_myQuote(request, userId)!.amount)}',
                          key: ValueKey<String>('artisan-board-mine-${request.id}'),
                          style: AppTextStyles.label14(AppColors.success),
                        )
                      else
                        AppButton(
                          key: ValueKey<String>('artisan-board-send-${request.id}'),
                          label: l10n.t('artisanSendPrice'),
                          onPressed: () => _openPriceSheet(context, ref, request),
                        ),
                    ],
                  ),
                ),
                AppSpacing.h12,
              ],
            ],
          );
        },
      ),
    );
  }

  ArtisanQuote? _myQuote(ArtisanRequest request, String? userId) {
    if (userId == null) return null;
    for (final ArtisanQuote quote in request.quotes) {
      if (quote.artisanId == userId) return quote;
    }
    return null;
  }
}

/// His price and his message. Re-opening it shows what he already sent, so a
/// second look is an edit of his own number, not a second offer.
class _PriceSheet extends ConsumerStatefulWidget {
  const _PriceSheet({required this.request, required this.mine});

  final ArtisanRequest request;
  final ArtisanQuote? mine;

  @override
  ConsumerState<_PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends ConsumerState<_PriceSheet> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.mine == null ? '' : Numbers.number(widget.mine!.amount, decimals: 0),
  );
  late final TextEditingController _note = TextEditingController(
    text: widget.mine?.note ?? '',
  );
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final AppLocalizations l10n = context.l10n;
    final double amount = double.tryParse(_amount.text.trim().replaceAll(',', '.')) ?? 0;
    if (amount <= 0) {
      showAppSnack(context, l10n.t('artisanPriceInvalid'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(artisanRepositoryProvider).sendQuote(
            widget.request.id,
            amount: amount,
            note: _note.text,
          );
      if (!mounted) return;
      // The sheet's own context dies with the pop, so the messenger is taken
      // before it: a snackbar fired through a disposed context is a snackbar
      // nobody sees.
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.t('artisanPriceSent'))),
      );
    } catch (error) {
      // The refusal is the database talking, and each one has its own way out:
      // an unapproved role, incomplete papers, or a job that closed while he was
      // typing.
      if (mounted) {
        final String raw = '$error';
        final String message = raw.contains('ROLE_NOT_APPROVED')
            ? l10n.t('artisanRoleNotApproved')
            : raw.contains('DOCUMENTS_INCOMPLETE')
                ? l10n.t('artisanDocsIncomplete')
                : raw.contains('REQUEST_NOT_OPEN')
                    ? l10n.t('artisanRequestClosed')
                    : l10n.t('artisanPriceFailed');
        showAppSnack(context, message, error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(l10n.t('artisanPriceSheetTitle'), style: AppTextStyles.h3()),
        AppSpacing.h4,
        Text(
          '${l10n.t('artisanCustomerNumber')} ${Numbers.money(widget.request.expectedPrice)}',
          style: AppTextStyles.caption11(AppColors.textSecondary),
        ),
        AppSpacing.h16,
        Text(l10n.t('artisanPriceAmount'), style: AppTextStyles.label14(AppColors.textPrimary)),
        AppSpacing.h8,
        TextField(
          key: const ValueKey<String>('artisan-quote-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        AppSpacing.h16,
        Text(l10n.t('artisanPriceNote'), style: AppTextStyles.label14(AppColors.textPrimary)),
        AppSpacing.h8,
        TextField(
          key: const ValueKey<String>('artisan-quote-note'),
          controller: _note,
          minLines: 2,
          maxLines: 4,
        ),
        AppSpacing.h16,
        AppButton(
          key: const ValueKey<String>('artisan-quote-send'),
          label: l10n.t('artisanPriceSend'),
          loading: _busy,
          onPressed: _busy ? null : _send,
        ),
      ],
    );
  }
}

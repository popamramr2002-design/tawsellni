import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/handyman_models.dart';
import '../providers/handyman_providers.dart';
import 'widgets/handyman_widgets.dart';
import '../../../core/format/numbers.dart';

/// `/handyman/provider` — the handyman's own profile.
///
/// A handyman who can only be seen is half a shop, so this screen is where he
/// answers the two questions his day turns on: does he take work today, and at
/// what price. It also lists the requests waiting for him, because a request a
/// handyman cannot see is a request the customer thinks was ignored.
class HandymanProviderScreen extends ConsumerStatefulWidget {
  const HandymanProviderScreen({super.key});

  static const String screenKey = 'handyman-provider-screen';

  @override
  ConsumerState<HandymanProviderScreen> createState() => _HandymanProviderScreenState();
}

class _HandymanProviderScreenState extends ConsumerState<HandymanProviderScreen> {
  final TextEditingController _min = TextEditingController();
  final TextEditingController _max = TextEditingController();
  String? _filledFor;

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _setAvailable(bool value) async {
    await ref.read(handymanRepositoryProvider).updateProfile(available: value);
    if (!mounted) return;
    ref.invalidate(handymanProfileProvider);
    ref.invalidate(handymenProvider(null));
  }

  Future<void> _savePrices() async {
    final AppLocalizations l10n = context.l10n;
    final double? min = double.tryParse(_min.text.trim());
    final double? max = double.tryParse(_max.text.trim());
    if (min == null || max == null || min <= 0 || max < min) {
      AppToast.error(context, l10n.t('handymanPricesInvalid'));
      return;
    }
    await ref.read(handymanRepositoryProvider).updateProfile(minPrice: min, maxPrice: max);
    if (!mounted) return;
    ref.invalidate(handymanProfileProvider);
    AppToast.success(context, l10n.t('handymanSaved'));
  }

  Future<void> _respond(String id, bool accept) async {
    await ref.read(handymanRepositoryProvider).respondToRequest(id, accept: accept);
    if (!mounted) return;
    ref.invalidate(handymanRequestsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<Handyman?> profile = ref.watch(handymanProfileProvider);
    final AsyncValue<List<HandymanJobRequest>> requests =
        ref.watch(handymanRequestsProvider);

    return ServiceScaffold(
      serviceId: 'handyman',
      title: l10n.t('handymanProviderTitle'),
      screenKey: const ValueKey<String>(HandymanProviderScreen.screenKey),
      body: SafeArea(
        child: profile.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 90),
          error: (Object error, _) => ErrorState(
            message: l10n.t('handymanLoadFailed'),
            onRetry: () => ref.invalidate(handymanProfileProvider),
          ),
          data: (Handyman? me) {
            if (me == null) {
              return EmptyState(
                title: l10n.t('handymanNotFound'),
                message: l10n.t('handymanNotFoundHint'),
                icon: Icons.person_off_rounded,
              );
            }
            if (_filledFor != me.id) {
              _min.text = me.minPrice.fmt(0);
              _max.text = me.maxPrice.fmt(0);
              _filledFor = me.id;
            }
            return ServicePageBody(
              onRefresh: () async {
                ref.invalidate(handymanProfileProvider);
                ref.invalidate(handymanRequestsProvider);
                await ref.read(handymanProfileProvider.future);
              },
              children: <Widget>[
                _Header(handyman: me),
                AppSpacing.h16,
                AppCard(
                  padding: EdgeInsets.zero,
                  child: SwitchListTile(
                    key: const ValueKey<String>('handyman-availability'),
                    value: me.available,
                    onChanged: (bool value) => _setAvailable(value),
                    title: Text(
                      l10n.t('handymanProviderAvailability'),
                      style: AppTextStyles.body13(AppColors.textPrimary),
                    ),
                    subtitle: Text(
                      me.available ? l10n.t('handymanAvailable') : l10n.t('handymanBusy'),
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                    secondary: Icon(
                      me.available ? Icons.bolt_rounded : Icons.bedtime_rounded,
                      color: me.available ? AppColors.success : AppColors.textSecondary,
                    ),
                  ),
                ),
                AppSpacing.h20,
                Text(l10n.t('handymanProviderPrices'), style: AppTextStyles.h3(AppColors.textPrimary)),
                AppSpacing.h12,
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppTextField(
                        controller: _min,
                        label: l10n.t('handymanProviderMin'),
                        fieldKey: const ValueKey<String>('handyman-price-min'),
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                      ),
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: AppTextField(
                        controller: _max,
                        label: l10n.t('handymanProviderMax'),
                        fieldKey: const ValueKey<String>('handyman-price-max'),
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                      ),
                    ),
                  ],
                ),
                AppSpacing.h12,
                SecondaryButton(
                  label: l10n.t('handymanProviderSave'),
                  icon: Icons.save_rounded,
                  onPressed: () => _savePrices(),
                ),
                AppSpacing.h20,
                Text(l10n.t('handymanProviderRequests'), style: AppTextStyles.h3(AppColors.textPrimary)),
                AppSpacing.h12,
                requests.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (Object error, _) => Text(
                    l10n.t('handymanLoadFailed'),
                    style: AppTextStyles.body13(AppColors.textSecondary),
                  ),
                  data: (List<HandymanJobRequest> list) => list.isEmpty
                      ? Text(
                          l10n.t('handymanProviderNoRequests'),
                          style: AppTextStyles.body13(AppColors.textSecondary),
                        )
                      : Column(
                          children: <Widget>[
                            for (final HandymanJobRequest request in list) ...<Widget>[
                              _RequestCard(
                                request: request,
                                onAccept: () => _respond(request.id, true),
                                onDecline: () => _respond(request.id, false),
                              ),
                              AppSpacing.h12,
                            ],
                          ],
                        ),
                ),
                AppSpacing.h20,
                Text(l10n.t('handymanWork'), style: AppTextStyles.h3(AppColors.textPrimary)),
                AppSpacing.h12,
                for (final HandymanWork work in me.work)
                  HandymanWorkTile(work: work, tradeId: me.tradeId),
                Text(
                  l10n.t('handymanProviderWorkNote'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.handyman});

  final Handyman handyman;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return AppCard(
      child: Row(
        children: <Widget>[
          HandymanAvatar(handyman: handyman, size: 56),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(handyman.name, style: AppTextStyles.h3(AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text(
                  l10n.t(handymanTradeKey(handyman.tradeId)),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h6,
                HandymanStars(rating: handyman.rating, jobsDone: handyman.jobsDone),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.onAccept,
    required this.onDecline,
  });

  final HandymanJobRequest request;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final bool pending = request.pending;
    final String status = pending
        ? l10n.t('handymanPendingStatus')
        : request.accepted == true
            ? l10n.t('handymanAcceptedStatus')
            : l10n.t('handymanDeclinedStatus');
    final Color statusColor = pending
        ? AppColors.warning
        : request.accepted == true
            ? AppColors.success
            : AppColors.textSecondary;

    return AppCard(
      key: ValueKey<String>('handyman-request-${request.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  request.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
              ),
              AppSpacing.w8,
              Text(status, style: AppTextStyles.caption11(statusColor)),
            ],
          ),
          AppSpacing.h8,
          Text(
            '${request.address} • ${request.whenLabel}',
            maxLines: 2,
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          if (request.budget != null) ...<Widget>[
            AppSpacing.h6,
            Text(
              l10n.t('handymanRequestBudgetShown', <String, Object?>{
                'amount': Money.label(request.budget!),
              }),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
          if (pending) ...<Widget>[
            AppSpacing.h12,
            Row(
              children: <Widget>[
                Expanded(
                  child: SecondaryButton(
                    label: l10n.t('handymanProviderDecline'),
                    expand: true,
                    onPressed: onDecline,
                  ),
                ),
                AppSpacing.w12,
                Expanded(
                  child: PrimaryButton(
                    label: l10n.t('handymanProviderAccept'),
                    expand: true,
                    height: 44,
                    onPressed: onAccept,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

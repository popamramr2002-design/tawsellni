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

/// The customer describes the job and names what he thinks it is worth.
///
/// His model: the price he types is a starting offer, not the order's amount —
/// «العميل فاكر الخدمة بـ200، الصنايعي يرد بـ400، والعميل يختار». So the field
/// says so out loud instead of reading like a bill.
class ArtisanRequestScreen extends ConsumerStatefulWidget {
  const ArtisanRequestScreen({super.key});

  static const String screenKey = 'artisan-request-screen';

  @override
  ConsumerState<ArtisanRequestScreen> createState() => _ArtisanRequestScreenState();
}

class _ArtisanRequestScreenState extends ConsumerState<ArtisanRequestScreen> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _description = TextEditingController();
  final TextEditingController _address = TextEditingController();
  final TextEditingController _price = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _address.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final AppLocalizations l10n = context.l10n;
    final ArtisanRequestDraft draft = ArtisanRequestDraft(
      title: _title.text,
      description: _description.text,
      address: _address.text,
      expectedPrice: double.tryParse(_price.text.trim().replaceAll(',', '.')) ?? 0,
    );
    if (!draft.isComplete) {
      showAppSnack(context, l10n.t('artisanDraftIncomplete'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(artisanRepositoryProvider).postRequest(draft);
      if (!mounted) return;
      showAppSnack(context, l10n.t('artisanRequestPosted'));
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        showAppSnack(context, l10n.t('artisanRequestFailed'), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'artisan',
      title: l10n.t('artisanRequestTitle'),
      screenKey: const ValueKey<String>(ArtisanRequestScreen.screenKey),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: <Widget>[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.t('artisanJobWhat'), style: AppTextStyles.label14(AppColors.textPrimary)),
                AppSpacing.h8,
                TextField(
                  key: const ValueKey<String>('artisan-field-title'),
                  controller: _title,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(hintText: l10n.t('artisanJobWhatHint')),
                ),
                AppSpacing.h16,
                Text(l10n.t('artisanJobDescribe'), style: AppTextStyles.label14(AppColors.textPrimary)),
                AppSpacing.h8,
                TextField(
                  key: const ValueKey<String>('artisan-field-description'),
                  controller: _description,
                  minLines: 3,
                  maxLines: 6,
                  decoration: InputDecoration(hintText: l10n.t('artisanJobDescribeHint')),
                ),
                AppSpacing.h16,
                Text(l10n.t('artisanJobAddress'), style: AppTextStyles.label14(AppColors.textPrimary)),
                AppSpacing.h8,
                TextField(
                  key: const ValueKey<String>('artisan-field-address'),
                  controller: _address,
                  decoration: InputDecoration(hintText: l10n.t('artisanJobAddressHint')),
                ),
                AppSpacing.h16,
                Text(l10n.t('artisanJobExpectedPrice'), style: AppTextStyles.label14(AppColors.textPrimary)),
                AppSpacing.h4,
                Text(
                  l10n.t('artisanJobExpectedPriceHint'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h8,
                TextField(
                  key: const ValueKey<String>('artisan-field-price'),
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(hintText: '200'),
                ),
              ],
            ),
          ),
          AppSpacing.h16,
          AppButton(
            key: const ValueKey<String>('artisan-post'),
            label: l10n.t('artisanPost'),
            loading: _busy,
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}

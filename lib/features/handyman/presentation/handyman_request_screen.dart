import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/buttons.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../data/handyman_repository.dart';
import '../domain/entities/handyman_models.dart';
import '../providers/handyman_providers.dart';

/// `/handyman/request/:id` — describe the job, say where and when, and send it.
///
/// The form asks for the three things a handyman needs to answer with a price:
/// what is wrong, where it is, and when he may come. The budget is optional on
/// purpose: a customer who does not know what a job costs should not have to
/// invent a number.
class HandymanRequestScreen extends ConsumerStatefulWidget {
  const HandymanRequestScreen({super.key, required this.handymanId});

  static const String screenKey = 'handyman-request-screen';

  final String handymanId;

  @override
  ConsumerState<HandymanRequestScreen> createState() => _HandymanRequestScreenState();
}

class _HandymanRequestScreenState extends ConsumerState<HandymanRequestScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _description = TextEditingController();
  final TextEditingController _address = TextEditingController();
  final TextEditingController _budget = TextEditingController();

  /// `today`, `tomorrow` or `anytime`.
  String _when = 'today';
  bool _sending = false;
  HandymanJobRequest? _sent;

  @override
  void dispose() {
    _description.dispose();
    _address.dispose();
    _budget.dispose();
    super.dispose();
  }

  String _whenLabel(String code, AppLocalizations l10n) => switch (code) {
        'today' => l10n.t('handymanWhenToday'),
        'tomorrow' => l10n.t('handymanWhenTomorrow'),
        _ => l10n.t('handymanWhenAnytime'),
      };

  Future<void> _submit() async {
    final AppLocalizations l10n = context.l10n;
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _sending = true);
    try {
      final HandymanJobRequest request =
          await ref.read(handymanRepositoryProvider).requestJob(
                HandymanRequestDraft(
                  handymanId: widget.handymanId,
                  description: _description.text,
                  address: _address.text,
                  whenLabel: _whenLabel(_when, l10n),
                  budget: double.tryParse(_budget.text.trim()),
                ),
              );
      if (!mounted) return;
      setState(() {
        _sent = request;
        _sending = false;
      });
      ref.invalidate(handymanRequestsProvider);
    } on HandymanException catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      AppToast.error(
        context,
        error.failure == HandymanFailure.invalidDraft
            ? l10n.t('handymanRequestRequired')
            : l10n.t('handymanRequestFailed'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final HandymanJobRequest? sent = _sent;

    return ServiceScaffold(
      serviceId: 'handyman',
      title: l10n.t('handymanRequestTitle'),
      screenKey: const ValueKey<String>(HandymanRequestScreen.screenKey),
      body: SafeArea(
        child: sent == null ? _formBody(l10n) : _sentBody(l10n, sent),
      ),
    );
  }

  Widget _formBody(AppLocalizations l10n) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s16,
        AppSpacing.s12,
        AppSpacing.s16,
        AppSpacing.s24,
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ServicePageNote(text: l10n.t('handymanRequestIntro')),
            AppTextField(
              controller: _description,
              label: l10n.t('handymanRequestProblem'),
              hint: l10n.t('handymanRequestProblemHint'),
              fieldKey: const ValueKey<String>('handyman-request-description'),
              maxLines: 4,
              minLines: 3,
              textInputAction: TextInputAction.newline,
              validator: (String? value) =>
                  (value ?? '').trim().isEmpty ? l10n.t('handymanRequestRequired') : null,
            ),
            AppSpacing.h16,
            AppTextField(
              controller: _address,
              label: l10n.t('handymanRequestAddress'),
              hint: l10n.t('handymanRequestAddressHint'),
              fieldKey: const ValueKey<String>('handyman-request-address'),
              prefixIcon: Icons.place_rounded,
              textInputAction: TextInputAction.next,
              validator: (String? value) =>
                  (value ?? '').trim().isEmpty ? l10n.t('handymanRequestRequired') : null,
            ),
            AppSpacing.h16,
            Text(l10n.t('handymanRequestWhen'), style: AppTextStyles.h4(AppColors.textPrimary)),
            AppSpacing.h8,
            Row(
              children: <Widget>[
                _WhenChip(
                  code: 'today',
                  label: l10n.t('handymanWhenToday'),
                  selected: _when == 'today',
                  onTap: () => setState(() => _when = 'today'),
                ),
                AppSpacing.w8,
                _WhenChip(
                  code: 'tomorrow',
                  label: l10n.t('handymanWhenTomorrow'),
                  selected: _when == 'tomorrow',
                  onTap: () => setState(() => _when = 'tomorrow'),
                ),
                AppSpacing.w8,
                _WhenChip(
                  code: 'anytime',
                  label: l10n.t('handymanWhenAnytime'),
                  selected: _when == 'anytime',
                  onTap: () => setState(() => _when = 'anytime'),
                ),
              ],
            ),
            AppSpacing.h16,
            AppTextField(
              controller: _budget,
              label: l10n.t('handymanRequestBudget'),
              hint: l10n.t('handymanRequestBudgetHint'),
              fieldKey: const ValueKey<String>('handyman-request-budget'),
              prefixIcon: Icons.payments_rounded,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
            ),
            AppSpacing.h24,
            PrimaryButton(
              label: l10n.t('handymanRequestSend'),
              icon: Icons.send_rounded,
              loading: _sending,
              onPressed: _sending ? null : () => _submit(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sentBody(AppLocalizations l10n, HandymanJobRequest sent) {
    return ServicePageBody(
      onRefresh: () async {},
      children: <Widget>[
        AppCard(
          key: const ValueKey<String>('handyman-request-sent'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.check_circle_rounded, size: 40, color: AppColors.success),
              AppSpacing.h12,
              Text(
                l10n.t('handymanRequestSent', <String, Object?>{'name': sent.handymanName}),
                style: AppTextStyles.h3(AppColors.textPrimary),
              ),
              AppSpacing.h8,
              Text(
                l10n.t('handymanRequestSentBody'),
                style: AppTextStyles.body13(AppColors.textSecondary),
              ),
            ],
          ),
        ),
        AppSpacing.h20,
        PrimaryButton(
          label: l10n.t('handymanRequestDone'),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.handyman);
            }
          },
        ),
      ],
    );
  }
}

class _WhenChip extends StatelessWidget {
  const _WhenChip({
    required this.code,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String code;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: ChoiceChip(
        key: ValueKey<String>('handyman-when-$code'),
        label: SizedBox(
          width: double.infinity,
          child: Text(label, textAlign: TextAlign.center),
        ),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

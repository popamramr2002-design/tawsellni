import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/router/routes.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/sign_in_required.dart';
import '../domain/entities/support_models.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../../core/l10n/locale_controller.dart';

final FutureProvider<List<Complaint>> complaintsProvider =
    FutureProvider<List<Complaint>>((ref) => ref.watch(supportRepositoryProvider).complaints());

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _subject = TextEditingController();
  final TextEditingController _body = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _sending = true);
    try {
      await ref.read(supportRepositoryProvider).createComplaint(
            subject: _subject.text.trim(),
            body: _body.text.trim(),
          );
      _subject.clear();
      _body.clear();
      ref.invalidate(complaintsProvider);
      if (mounted) showAppSnack(context, context.l10n.t('supportSentToast'));
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // «شكاويك السابقة» is behind an account; without one the list request fails
    // and the page reads as broken.
    if (ref.watch(signedOutProvider)) {
      return Scaffold(
        appBar: AppPageBar(title: context.l10n.t('supportTitle')),
        body: SignInRequired(title: context.l10n.t('signInRequiredTitle')),
      );
    }
    final AsyncValue<List<Complaint>> complaints = ref.watch(complaintsProvider);

    return Scaffold(
      appBar: AppPageBar(title: context.l10n.t('supportTitle')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.s32),
        children: <Widget>[
          AppCard(
            color: AppColors.primarySoft,
            borderColor: AppColors.primarySoft,
            child: Row(
              children: <Widget>[
                Icon(Icons.support_agent_rounded, color: AppColors.primaryDark, size: 30),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(context.l10n.t('supportTeamTitle'), style: theme.textTheme.titleSmall),
                      Text(
                        context.l10n.t('supportHours'),
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AppSpacing.h12,
          // The person's one conversation with the admin. It does not need an
          // order number, so anybody can open it and write.
          FilledButton.icon(
            key: const ValueKey<String>('support-open-chat'),
            onPressed: () => context.push(AppRoutes.supportChat),
            icon: const Icon(Icons.chat_rounded, size: 18),
            label: Text(context.l10n.t('supportChatWith')),
          ),
          AppSpacing.h16,
          Form(
            key: _formKey,
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(context.l10n.t('supportNewComplaint'), style: theme.textTheme.titleSmall),
                  AppSpacing.h12,
                  TextFormField(
                    controller: _subject,
                    decoration: InputDecoration(
                      labelText: context.l10n.t('supportSubject'),
                      prefixIcon: Icon(Icons.subject_rounded),
                    ),
                    validator: (String? value) =>
                        (value ?? '').trim().length < 4 ? context.l10n.t('supportSubjectHint') : null,
                  ),
                  AppSpacing.h12,
                  TextFormField(
                    controller: _body,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: context.l10n.t('supportDetails'),
                      alignLabelWithHint: true,
                    ),
                    validator: (String? value) =>
                        (value ?? '').trim().length < 10 ? context.l10n.t('supportDetailsHint') : null,
                  ),
                  AppSpacing.h16,
                  AppButton(
                    label: context.l10n.t('supportSubmit'),
                    icon: Icons.send_rounded,
                    loading: _sending,
                    onPressed: _submit,
                  ),
                ],
              ),
            ),
          ),
          AppSpacing.h16,
          SectionHeader(title: context.l10n.t('supportPrevious')),
          complaints.when(
            loading: () => const SkeletonList(itemCount: 2, height: 80),
            error: (Object error, StackTrace stack) => ErrorView(
              message: AppErrors.message(error),
              onRetry: () => ref.invalidate(complaintsProvider),
            ),
            data: (List<Complaint> list) {
              if (list.isEmpty) {
                return EmptyView(
                  title: context.l10n.t('supportNone'),
                  message: context.l10n.t('supportNoneBody'),
                  icon: Icons.sentiment_satisfied_alt_rounded,
                );
              }
              return Column(
                children: list
                    .map(
                      (Complaint complaint) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Expanded(child: Text(complaint.subject, style: theme.textTheme.titleSmall)),
                                  StatusBadge(
                                    label: complaint.statusLabel,
                                    color: complaint.status == 'resolved'
                                        ? AppColors.accent
                                        : AppColors.warning,
                                  ),
                                ],
                              ),
                              AppSpacing.h8,
                              Text(complaint.body, style: theme.textTheme.bodySmall),
                              if (complaint.adminReply != null) ...<Widget>[
                                AppSpacing.h8,
                                Container(
                                  padding: const EdgeInsets.all(AppSpacing.sm),
                                  decoration: BoxDecoration(
                                    color: AppColors.primarySoft,
                                    borderRadius: AppRadius.smAll,
                                  ),
                                  child: Text(
                                    context.l10n.t('supportReply', <String, Object?>{'reply': complaint.adminReply}),
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ],
                              AppSpacing.h8,
                              Text(Dates.full(complaint.createdAt), style: theme.textTheme.labelSmall),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

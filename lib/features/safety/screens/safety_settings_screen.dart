import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/safety_toggle_row.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../data/safety_exception.dart';
import '../data/safety_settings.dart';
import '../providers/safety_providers.dart';
import '../widgets/female_captain_gate.dart';
import '../widgets/female_only_preference_card.dart';

/// `/settings/safety` — الأمان والخصوصية.
///
/// Ten switches in three sections (5 + 3 + 2) plus the trusted contacts. Every
/// change saves on its own (optimistic + 500 ms debounce); the sticky button
/// flushes the pending write and confirms with a snackbar. The eleventh column
/// (`sos_on_route_deviation`) is a backend rule, not a switch — it travels in
/// [SafetySettings.getSnapshot] only.
class SafetySettingsScreen extends ConsumerWidget {
  const SafetySettingsScreen({super.key});

  static const String screenKey = 'safety-settings-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<String?>(safetySaveErrorProvider, (String? previous, String? next) {
      if (next == null) return;
      ref.read(safetySaveErrorProvider.notifier).state = null;
      showAppSnack(context, next, error: true);
    });

    final AsyncValue<SafetySettings> async = ref.watch(safetySettingsProvider);
    final bool saving = ref.watch(safetySavingProvider);

    return Scaffold(
      key: const ValueKey<String>(screenKey),
      appBar: AppBar(title: Text(context.l10n.t('safetyAndPrivacy'))),
      body: async.when(
        loading: () => StateViews.loading(label: 'جارٍ تحميل إعدادات الأمان…'),
        error: (Object error, _) => Center(
          child: ErrorView(
            message: error is SafetyException ? error.message : SafetyException.load(error).message,
            onRetry: () => ref.invalidate(safetySettingsProvider),
          ),
        ),
        data: (SafetySettings loaded) => _Body(
          settings: ref.watch(safetyControllerProvider),
          gender: ref.watch(currentUserProvider)?.gender,
          genderVerified: ref.watch(currentUserProvider)?.genderVerified == true,
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.s16, AppSpacing.s8, AppSpacing.s16, AppSpacing.s12),
          child: AppButton(
            key: const ValueKey<String>('safety-save-button'),
            label: 'حفظ الإعدادات',
            icon: Icons.verified_user_rounded,
            loading: saving,
            onPressed: () async {
              await ref.read(safetyControllerProvider.notifier).saveNow();
              if (!context.mounted) return;
              if (ref.read(safetySaveErrorProvider) == null) {
                showAppSnack(context, 'تم حفظ الإعدادات');
              }
            },
          ),
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.settings, required this.gender, this.genderVerified = false});

  final SafetySettings settings;

  /// `users.gender` of the signed-in account; `null` = not filled yet.
  final String? gender;

  /// True after an admin approves the national-ID verification.
  final bool genderVerified;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SafetyController controller = ref.read(safetyControllerProvider.notifier);
    const List<SafetySection> sections = <SafetySection>[
      SafetySection.personal,
      SafetySection.sharing,
      SafetySection.emergency,
    ];

    return ListView(
      padding: AppSpacing.pageWide,
      children: <Widget>[
        const _Intro(),
        for (final SafetySection section in sections) ...<Widget>[
          AppSpacing.h16,
          SectionHeader(
            key: ValueKey<String>('safety-section-${section.name}'),
            title: section.title,
            subtitle: _subtitle(section, settings),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16, vertical: AppSpacing.s4),
            child: Column(
              children: <Widget>[
                for (final SafetyToggle toggle in SafetyToggle.visibleFor(gender,
                        femalePreferenceStoredOn: settings.isOn(SafetyToggle.femaleDriverOnly),)
                    .where((SafetyToggle t) => t.section == section)) ...<Widget>[
                  SafetyToggleRow(
                    id: toggle.dbColumn,
                    icon: SafetyToggleMeta.of(toggle).icon,
                    title: SafetyToggleMeta.of(toggle).label,
                    description: SafetyToggleMeta.of(toggle).description,
                    value: settings.isOn(toggle),
                    onChanged: (bool next) async {
                      // «سائقات فقط» is the one switch that needs a verified
                      // gender (his words, 2026-12-25): it does not move until
                      // the account is a verified female, and the message says
                      // why and carries the upload. Turning it off is always
                      // allowed — that is the way out.
                      if (toggle == SafetyToggle.femaleDriverOnly && next) {
                        final bool allowed = await ensureFemaleCaptainAllowed(context, ref);
                        if (!allowed) return;
                      }
                      controller.toggle(toggle);
                    },
                  ),
                  // Stored on for an account that is not a verified female: the
                  // database still reads the switch, so it cannot be silent about
                  // the missing verification.
                  if (toggle == SafetyToggle.femaleDriverOnly &&
                      settings.isOn(toggle) &&
                      !(gender == 'female' && genderVerified))
                    FemaleCaptainLockedNote(
                      onVerify: () => ensureFemaleCaptainAllowed(context, ref),
                    ),
                  if (toggle == SafetyToggle.femaleDriverOnly &&
                      SafetyToggle.needsFemaleOnlyNote(gender))
                    Padding(
                      padding: const EdgeInsets.only(left: 46, bottom: AppSpacing.s8),
                      child: Text(
                        'متاح فقط للنساء — أكمل ملفك الشخصي لتأكيد الجنس.',
                        key: const ValueKey<String>('safety-female-only-note'),
                        style: AppTextStyles.caption11(AppColors.warning),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (section == SafetySection.personal) ...<Widget>[
            // 0076: the on/off toggle above stays the switch; this card adds the
            // window ("only from 21:00") and writes both in one row update.
            FemaleOnlyPreferenceCard(
              gender: gender,
              genderVerified: genderVerified,
              enabled: settings.isOn(SafetyToggle.femaleDriverOnly),
            ),
          ],
          if (section == SafetySection.emergency) ...<Widget>[
            AppSpacing.h12,
            _ContactsCard(settings: settings),
          ],
        ],
        AppSpacing.h24,
      ],
    );
  }

  String _subtitle(SafetySection section, SafetySettings settings) => switch (section) {
        SafetySection.personal => 'تظهر لك فقط ولا يراها الكابتن',
        SafetySection.sharing => 'ما تشاركه مع من تثق به',
        SafetySection.emergency => 'الرقم السري والطوارئ',
        SafetySection.automatic => 'قاعدة تلقائية',
      };
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.primarySoft,
      borderColor: AppColors.primary.withValues(alpha: 0.18),
      child: Row(
        children: <Widget>[
          Icon(Icons.shield_rounded, color: AppColors.primary),
          AppSpacing.w12,
          Expanded(
            child: Text(
              'إعداداتك محفوظة لحظة تغييرها، وتُنسخ مع كل رحلة عند الحجز حتى لا تتغيّر بعدها.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactsCard extends StatelessWidget {
  const _ContactsCard({required this.settings});

  final SafetySettings settings;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.contacts_rounded, size: 18, color: AppColors.primary),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  'جهات الاتصال الموثوقة (${settings.contacts.length}/${SafetySettings.maxContacts})',
                  style: AppTextStyles.h4(AppColors.textPrimary),
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          if (settings.contacts.isEmpty)
            Text('لم تُضف جهات اتصال بعد.', style: theme.textTheme.bodySmall)
          else
            for (int i = 0; i < settings.contacts.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.s4),
                child: Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: AppColors.primarySoft,
                      child: Text(
                        '${i + 1}',
                        style: AppTextStyles.caption11(AppColors.primaryDark),
                      ),
                    ),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(
                        '${settings.contacts[i].name} • ${settings.contacts[i].relation}',
                        style: AppTextStyles.body13(),
                      ),
                    ),
                    Text(
                      settings.contacts[i].phone,
                      textDirection: TextDirection.ltr,
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
          AppSpacing.h8,
          TextButton.icon(
            key: const ValueKey<String>('safety-edit-contacts'),
            onPressed: () => context.push(AppRoutes.emergencySettings),
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: const Text('تعديل جهات الاتصال'),
          ),
        ],
      ),
    );
  }
}

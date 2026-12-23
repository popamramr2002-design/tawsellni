import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import '../l10n/locale_controller.dart';
import '../theme/design_rules.dart';
import '../observability/app_logger.dart';
import '../theme/app_colors.dart';
import '../widgets/state_views.dart';
import 'routes.dart';

/// What a person sees when a link points at a screen this build does not have.
///
/// Before this existed the router had no `errorBuilder`, so GoRouter drew its
/// own debug page: the exception class, the raw location and an English button,
/// at a size that overflowed a phone screen. An old WhatsApp link was enough to
/// put that in a customer's face.
///
/// The screen says what happened in Arabic, offers one way forward, and keeps
/// the path out of the UI: it goes to the log, where support can read it.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key, this.location});

  /// The location that did not resolve. Logged, never shown.
  final String? location;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    AppLogger.instance.warning(
      'router: no route for location',
      data: <String, Object?>{'location': location ?? ''},
    );
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            // Prose, so it holds the reading measure rather than the whole
            // content width: at 1600 the sentence wrapped into two long lines
            // with a short tail.
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: DesignRules.maxMeasure),
              child: EmptyState(
                icon: Icons.link_off_rounded,
                title: l10n.t('notFoundTitle'),
                message: l10n.t('notFoundBody'),
                actionLabel: l10n.t('notFoundHome'),
                onAction: () => context.go(AppRoutes.home),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

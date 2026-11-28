import 'package:material_ui/material_ui.dart';

import '../../core/l10n/locale_controller.dart';
import '../../core/widgets/app_toast.dart';
import '../navigation/widgets/service_scaffold.dart';

/// `/courses` — placeholder until the courses backend ships (Part I).
///
/// Deliberately not a dead end: the drawer keeps every other service reachable,
/// and «إشعارني عند الإطلاق» records the intent locally without pretending a
/// subscription exists.
class CoursesHomeScreen extends StatelessWidget {
  const CoursesHomeScreen({super.key});

  static const String screenKey = 'courses-home-screen';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'courses',
      title: l10n.t('drawer_courses'),
      screenKey: const ValueKey<String>(CoursesHomeScreen.screenKey),
      body: ComingSoonBody(
        title: l10n.t('courses_coming_soon'),
        message: l10n.t('courses_desc'),
        icon: Icons.school_outlined,
        actionLabel: l10n.t('notify_me'),
        onAction: () => AppToast.success(context, l10n.t('notify_me_done')),
      ),
    );
  }
}

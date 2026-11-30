import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/locale_controller.dart';
import '../../core/router/routes.dart';
import '../../core/widgets/app_toast.dart';
import '../auth/presentation/providers/auth_controller.dart';
import '../navigation/widgets/service_scaffold.dart';

/// `/handyman` — placeholder until the home-services backend ships (Part I).
///
/// Handyman is rider-only while it is under development: a captain who reaches
/// the route (an old deep link, a bookmark) is sent straight to their dashboard
/// instead of seeing a service they cannot use.
class HandymanHomeScreen extends ConsumerStatefulWidget {
  const HandymanHomeScreen({super.key});

  static const String screenKey = 'handyman-home-screen';

  @override
  ConsumerState<HandymanHomeScreen> createState() => _HandymanHomeScreenState();
}

class _HandymanHomeScreenState extends ConsumerState<HandymanHomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _leaveIfCaptain());
  }

  void _leaveIfCaptain() {
    if (!mounted) return;
    if (ref.read(currentUserProvider)?.isCaptain ?? false) {
      context.go(AppRoutes.captainDashboard);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watch too, so an account that becomes a captain while the screen is open
    // is moved on the next frame as well.
    if (ref.watch(currentUserProvider)?.isCaptain ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _leaveIfCaptain());
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'handyman',
      title: l10n.t('drawer_handyman'),
      screenKey: const ValueKey<String>(HandymanHomeScreen.screenKey),
      body: ComingSoonBody(
        title: l10n.t('handyman_coming_soon'),
        message: l10n.t('handyman_desc'),
        icon: Icons.handyman_rounded,
        actionLabel: l10n.t('notify_me'),
        onAction: () => AppToast.success(context, l10n.t('notify_me_done')),
      ),
    );
  }
}

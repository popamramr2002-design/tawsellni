import 'package:material_ui/material_ui.dart';

import '../../core/l10n/locale_controller.dart';
import '../../core/widgets/app_toast.dart';
import '../navigation/widgets/service_scaffold.dart';

/// `/handyman` — placeholder until the home-services backend ships (Part I).
class HandymanHomeScreen extends StatelessWidget {
  const HandymanHomeScreen({super.key});

  static const String screenKey = 'handyman-home-screen';

  @override
  Widget build(BuildContext context) {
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

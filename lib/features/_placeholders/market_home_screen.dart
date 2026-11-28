import 'package:material_ui/material_ui.dart';

import '../../core/l10n/locale_controller.dart';
import '../../core/widgets/app_toast.dart';
import '../navigation/widgets/service_scaffold.dart';

/// `/market` fallback used only when طازة is not enabled in the build.
///
/// The real catalogue is [MarketScreen]; the router keeps this placeholder for
/// the flag-off case so the drawer row never opens a blank route.
class MarketHomeScreen extends StatelessWidget {
  const MarketHomeScreen({super.key});

  static const String screenKey = 'market-home-screen';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'market',
      title: l10n.t('drawer_market'),
      screenKey: const ValueKey<String>(MarketHomeScreen.screenKey),
      body: ComingSoonBody(
        title: l10n.t('market_coming_soon'),
        message: l10n.t('market_coming_desc'),
        icon: Icons.storefront_rounded,
        actionLabel: l10n.t('notify_me'),
        onAction: () => AppToast.success(context, l10n.t('notify_me_done')),
      ),
    );
  }
}

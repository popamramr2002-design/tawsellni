import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import 'captain_ride_requests_screen.dart';

/// `/captain/ship-requests` — shipping only.
///
/// There is no captain-side shipment feed in the backend yet: shipments are
/// assigned by operations and the app only ever reads one by id. The screen
/// therefore states that honestly instead of inventing demo rows a captain
/// could never accept. DEBT-058 tracks the feed.
class CaptainShipRequestsScreen extends ConsumerStatefulWidget {
  const CaptainShipRequestsScreen({super.key});

  static const String screenKey = 'captain-ship-requests-screen';

  @override
  ConsumerState<CaptainShipRequestsScreen> createState() => _CaptainShipRequestsScreenState();
}

class _CaptainShipRequestsScreenState extends ConsumerState<CaptainShipRequestsScreen> {
  RideRequestFilter _filter = RideRequestFilter.pending;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return ServiceScaffold(
      serviceId: 'ship_requests',
      isCaptain: true,
      title: l10n.t('captain_ship_requests_title'),
      screenKey: const ValueKey<String>(CaptainShipRequestsScreen.screenKey),
      body: Column(
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s12, AppSpacing.md, 0),
            child: Row(
              children: <Widget>[
                for (final RideRequestFilter value in RideRequestFilter.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                    child: ChoiceChip(
                      key: ValueKey<String>('captain-ship-filter-${value.id}'),
                      label: Text(value.label(l10n)),
                      selected: _filter == value,
                      onSelected: (_) => setState(() => _filter = value),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: StateViews.empty(
              title: l10n.t('captain_ship_empty'),
              message: l10n.t('captain_ship_empty_hint'),
              icon: Icons.local_shipping_outlined,
            ),
          ),
        ],
      ),
    );
  }
}

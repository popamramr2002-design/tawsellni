import 'package:material_ui/material_ui.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../_placeholders/placeholder_screen.dart';
import '../widgets/safety_settings_panel.dart';

/// `/ride` entry point.
///
/// With `safety_panel_enabled` off this is byte-for-byte the Step 2 placeholder,
/// so nothing changes for a user until the flag is turned on. With it on the
/// shared [SafetySettingsPanel] sits at the top; the booking flow itself is
/// still a Step 6/7 task and is intentionally not built here.
class RideSafetyEntryScreen extends StatelessWidget {
  const RideSafetyEntryScreen({super.key, this.referenceId = ''});

  static const String screenKey = 'ride-safety-entry';

  final String referenceId;

  @override
  Widget build(BuildContext context) {
    if (!FeatureFlags.safetyPanelEnabled) {
      return PlaceholderScreen(
        title: 'اطلب مشوار',
        referenceId: referenceId,
        icon: Icons.local_taxi_rounded,
      );
    }

    return Scaffold(
      key: const ValueKey<String>(screenKey),
      appBar: AppBar(title: const Text('اطلب مشوار')),
      body: ListView(
        padding: AppSpacing.pageWide,
        children: <Widget>[
          const SafetySettingsPanel(),
          AppSpacing.h24,
          Center(
            child: Column(
              children: <Widget>[
                Icon(Icons.route_rounded, size: 34, color: AppColors.primary),
                AppSpacing.h8,
                Text(
                  'شاشة الحجز تُبنى في Step 6',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (referenceId.isNotEmpty)
                  Text(
                    'المعرّف: $referenceId',
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

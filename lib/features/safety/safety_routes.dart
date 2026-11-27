import 'package:go_router/go_router.dart';

import '../../core/router/routes.dart';
import 'screens/emergency_contacts_screen.dart';
import 'screens/safety_settings_screen.dart';

/// The two safety screens. Registered before `step2PlaceholderRoutes()` so the
/// real screens replace the placeholders those routes used to open.
List<RouteBase> safetyRoutes() => <RouteBase>[
      GoRoute(
        path: AppRoutes.safetySettings,
        builder: (_, __) => const SafetySettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.emergencySettings,
        builder: (_, __) => const EmergencyContactsScreen(),
      ),
    ];

import 'package:supabase_flutter/supabase_flutter.dart';

import '../router/routes.dart';
import 'app_config.dart';

/// Remote switches kept in `app_settings` (one row per flag, value = bool or
/// `{ "enabled": true }`). Every flag defaults to the current, already shipped
/// behaviour, so an empty/offline database never changes the app.
class FeatureFlags {
  const FeatureFlags._();

  /// `true` switches the app from the six-tab shells to the four-tab shells
  /// (Rider / Captain / Parent / Admin). Off until the admin turns it on.
  static const String useNewShellsKey = 'use_new_shells';

  /// `true` shows the shared [SafetySettingsPanel] on the ride entry screen.
  /// The full Safety screen is always reachable; only the panel is gated.
  static const String safetyPanelEnabledKey = 'safety_panel_enabled';

  /// Step 5 switches. All three stay off: they exist so the new logic can ship
  /// dark and be enabled per environment while its screens arrive in Step 6.
  static const String tierLogicEnabledKey = 'tier_logic_enabled';
  static const String paymentSelectorEnabledKey = 'payment_selector_enabled';
  static const String fontCustomizationEnabledKey = 'font_customization_enabled';

  /// Step 6 switches. The four screens ship dark: with the flag off the route
  /// keeps whatever it showed before Step 6 (the Safety entry screen for
  /// `/ride`, the Step 2 placeholder for the other three).
  static const String rideBookingEnabledKey = 'ride_booking_enabled';
  static const String rideTrackingEnabledKey = 'ride_tracking_enabled';
  static const String rideChatEnabledKey = 'ride_chat_enabled';
  static const String rideRatingEnabledKey = 'ride_rating_enabled';

  /// Step 7 switches. The two shipping screens ship dark exactly like Step 6:
  /// with the flag off the route keeps the Step 2 placeholder.
  static const String shipBookingEnabledKey = 'ship_booking_enabled';
  static const String shipTrackingEnabledKey = 'ship_tracking_enabled';

  /// Step 8 switch. One flag for the four grocery routes (`/grocery`,
  /// `/grocery/product/:id`, `/cart`, `/checkout`): with it off each keeps its
  /// Step 2 placeholder, so the whole flow ships dark as one unit.
  static const String groceryEnabledKey = 'grocery_enabled';

  /// Step 8 follow-up (Phase 12): the order tracking screen
  /// (`/grocery/order/:id`). Off by default, like the rest of the grocery flow.
  static const String groceryTrackingEnabledKey = 'grocery_tracking_enabled';

  /// Step 9 switches. The parent screens, the live student view and the captain
  /// school-trip screen ship dark and independently: `/school` falls back to the
  /// existing subscription screen, the rest to their Step 2 placeholders.
  static const String schoolParentEnabledKey = 'school_parent_enabled';
  static const String schoolTrackingEnabledKey = 'school_tracking_enabled';
  static const String schoolCaptainEnabledKey = 'school_captain_enabled';

  /// Step 10 switches. All six ship dark. `captain_pin_enabled` gates the ride
  /// PIN screen and the gate before "بدأت الرحلة"; `captain_trip_enabled` gates
  /// the two Step 10 additions on the existing trip screen (the PIN gate and the
  /// fare/commission summary) rather than the screen itself, because that screen
  /// already shipped and switching it back to a placeholder would remove
  /// working behaviour.
  static const String captainPinEnabledKey = 'captain_pin_enabled';
  static const String captainTripEnabledKey = 'captain_trip_enabled';
  static const String captainVehicleEnabledKey = 'captain_vehicle_enabled';
  static const String captainStatsEnabledKey = 'captain_stats_enabled';
  static const String captainWithdrawEnabledKey = 'captain_withdraw_enabled';
  static const String captainDashboardEnabledKey = 'captain_dashboard_enabled';

  /// `true` = Supabase realtime streams; `false` = 3-second polling fallback.
  /// Unlike the screen flags this one is **on** by default: realtime is the
  /// primary path the tables and RLS were built for.
  static const String realtimeEnabledKey = 'realtime_enabled';

  static bool _useNewShells = false;
  static bool _safetyPanelEnabled = false;
  static bool _tierLogicEnabled = false;
  static bool _paymentSelectorEnabled = false;
  static bool _fontCustomizationEnabled = false;
  static bool _rideBookingEnabled = false;
  static bool _rideTrackingEnabled = false;
  static bool _rideChatEnabled = false;
  static bool _rideRatingEnabled = false;
  static bool _shipBookingEnabled = false;
  static bool _shipTrackingEnabled = false;
  static bool _groceryEnabled = false;
  static bool _groceryTrackingEnabled = false;
  static bool _schoolParentEnabled = false;
  static bool _schoolTrackingEnabled = false;
  static bool _schoolCaptainEnabled = false;
  static bool _captainPinEnabled = false;
  static bool _captainTripEnabled = false;
  static bool _captainVehicleEnabled = false;
  static bool _captainStatsEnabled = false;
  static bool _captainWithdrawEnabled = false;
  static bool _captainDashboardEnabled = false;
  static bool _realtimeEnabled = true;

  static bool get useNewShells => _useNewShells;

  static bool get safetyPanelEnabled => _safetyPanelEnabled;

  static bool get tierLogicEnabled => _tierLogicEnabled;

  static bool get paymentSelectorEnabled => _paymentSelectorEnabled;

  static bool get fontCustomizationEnabled => _fontCustomizationEnabled;

  static bool get rideBookingEnabled => _rideBookingEnabled;

  static bool get rideTrackingEnabled => _rideTrackingEnabled;

  static bool get rideChatEnabled => _rideChatEnabled;

  static bool get rideRatingEnabled => _rideRatingEnabled;

  static bool get shipBookingEnabled => _shipBookingEnabled;

  static bool get shipTrackingEnabled => _shipTrackingEnabled;

  static bool get groceryEnabled => _groceryEnabled;

  static bool get groceryTrackingEnabled => _groceryTrackingEnabled;

  static bool get schoolParentEnabled => _schoolParentEnabled;

  static bool get schoolTrackingEnabled => _schoolTrackingEnabled;

  static bool get schoolCaptainEnabled => _schoolCaptainEnabled;

  static bool get captainPinEnabled => _captainPinEnabled;

  static bool get captainTripEnabled => _captainTripEnabled;

  static bool get captainVehicleEnabled => _captainVehicleEnabled;

  static bool get captainStatsEnabled => _captainStatsEnabled;

  static bool get captainWithdrawEnabled => _captainWithdrawEnabled;

  static bool get captainDashboardEnabled => _captainDashboardEnabled;

  static bool get realtimeEnabled => _realtimeEnabled;

  /// Test/preview overrides; production changes go through the admin rows.
  static void setUseNewShells(bool value) => _useNewShells = value;

  static void setSafetyPanelEnabled(bool value) => _safetyPanelEnabled = value;

  static void setTierLogicEnabled(bool value) => _tierLogicEnabled = value;

  static void setPaymentSelectorEnabled(bool value) => _paymentSelectorEnabled = value;

  static void setFontCustomizationEnabled(bool value) => _fontCustomizationEnabled = value;

  static void setRideBookingEnabled(bool value) => _rideBookingEnabled = value;

  static void setRideTrackingEnabled(bool value) => _rideTrackingEnabled = value;

  static void setRideChatEnabled(bool value) => _rideChatEnabled = value;

  static void setRideRatingEnabled(bool value) => _rideRatingEnabled = value;

  static void setShipBookingEnabled(bool value) => _shipBookingEnabled = value;

  static void setShipTrackingEnabled(bool value) => _shipTrackingEnabled = value;

  static void setGroceryEnabled(bool value) => _groceryEnabled = value;

  static void setGroceryTrackingEnabled(bool value) => _groceryTrackingEnabled = value;

  static void setSchoolParentEnabled(bool value) => _schoolParentEnabled = value;

  static void setSchoolTrackingEnabled(bool value) => _schoolTrackingEnabled = value;

  static void setSchoolCaptainEnabled(bool value) => _schoolCaptainEnabled = value;

  static void setCaptainPinEnabled(bool value) => _captainPinEnabled = value;

  static void setCaptainTripEnabled(bool value) => _captainTripEnabled = value;

  static void setCaptainVehicleEnabled(bool value) => _captainVehicleEnabled = value;

  static void setCaptainStatsEnabled(bool value) => _captainStatsEnabled = value;

  static void setCaptainWithdrawEnabled(bool value) => _captainWithdrawEnabled = value;

  static void setCaptainDashboardEnabled(bool value) => _captainDashboardEnabled = value;

  static void setRealtimeEnabled(bool value) => _realtimeEnabled = value;

  /// Re-reads the flag rows at startup. Any failure keeps the last value.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final List<dynamic> rows = await client
          .from('app_settings')
          .select('key, value')
          .inFilter('key', <String>[
            useNewShellsKey,
            safetyPanelEnabledKey,
            tierLogicEnabledKey,
            paymentSelectorEnabledKey,
            fontCustomizationEnabledKey,
            rideBookingEnabledKey,
            rideTrackingEnabledKey,
            rideChatEnabledKey,
            rideRatingEnabledKey,
            shipBookingEnabledKey,
            shipTrackingEnabledKey,
            groceryEnabledKey,
            groceryTrackingEnabledKey,
            schoolParentEnabledKey,
            schoolTrackingEnabledKey,
            schoolCaptainEnabledKey,
            captainPinEnabledKey,
            captainTripEnabledKey,
            captainVehicleEnabledKey,
            captainStatsEnabledKey,
            captainWithdrawEnabledKey,
            captainDashboardEnabledKey,
            realtimeEnabledKey,
          ]);
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final bool? parsed = _readBool(raw['value']);
        if (parsed == null) continue;
        switch (raw['key']) {
          case useNewShellsKey:
            _useNewShells = parsed;
          case safetyPanelEnabledKey:
            _safetyPanelEnabled = parsed;
          case tierLogicEnabledKey:
            _tierLogicEnabled = parsed;
          case paymentSelectorEnabledKey:
            _paymentSelectorEnabled = parsed;
          case fontCustomizationEnabledKey:
            _fontCustomizationEnabled = parsed;
          case rideBookingEnabledKey:
            _rideBookingEnabled = parsed;
          case rideTrackingEnabledKey:
            _rideTrackingEnabled = parsed;
          case rideChatEnabledKey:
            _rideChatEnabled = parsed;
          case rideRatingEnabledKey:
            _rideRatingEnabled = parsed;
          case shipBookingEnabledKey:
            _shipBookingEnabled = parsed;
          case shipTrackingEnabledKey:
            _shipTrackingEnabled = parsed;
          case groceryEnabledKey:
            _groceryEnabled = parsed;
          case groceryTrackingEnabledKey:
            _groceryTrackingEnabled = parsed;
          case schoolParentEnabledKey:
            _schoolParentEnabled = parsed;
          case schoolTrackingEnabledKey:
            _schoolTrackingEnabled = parsed;
          case schoolCaptainEnabledKey:
            _schoolCaptainEnabled = parsed;
          case captainPinEnabledKey:
            _captainPinEnabled = parsed;
          case captainTripEnabledKey:
            _captainTripEnabled = parsed;
          case captainVehicleEnabledKey:
            _captainVehicleEnabled = parsed;
          case captainStatsEnabledKey:
            _captainStatsEnabled = parsed;
          case captainWithdrawEnabledKey:
            _captainWithdrawEnabled = parsed;
          case captainDashboardEnabledKey:
            _captainDashboardEnabled = parsed;
          case realtimeEnabledKey:
            _realtimeEnabled = parsed;
        }
      }
    } catch (_) {
      // A missing table or offline device must never block startup.
    }
  }

  static bool? _readBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is Map) {
      final Object? enabled = value['enabled'] ?? value['value'];
      if (enabled is bool) return enabled;
    }
    if (value is String) return value.toLowerCase() == 'true';
    return null;
  }

  /// First screen of a signed-in user: the four-tab shell when the flag is on,
  /// otherwise the existing home screen.
  static String landingLocation({required bool captain, bool? newShells}) {
    final bool fresh = newShells ?? _useNewShells;
    if (fresh) {
      return captain ? AppRoutes.captainShellDashboard : AppRoutes.riderShellHome;
    }
    return captain ? AppRoutes.captainHome : AppRoutes.home;
  }

  /// Maps a legacy shell URL (e.g. `/home`) onto the matching branch of the new
  /// four-tab shell. Returns `null` when the flag is off (no redirect) or when
  /// the location has no four-tab equivalent, so every old path keeps working.
  static String? shellRedirectFor(
    String location, {
    required bool captain,
    bool? newShells,
  }) {
    if (!(newShells ?? _useNewShells)) return null;
    switch (location) {
      case AppRoutes.home:
        return AppRoutes.riderShellHome;
      case AppRoutes.deliveries:
        return AppRoutes.riderShellOrders;
      case AppRoutes.wallet:
        return captain ? AppRoutes.captainShellWallet : AppRoutes.riderShellWallet;
      case AppRoutes.account:
        return AppRoutes.riderShellProfile;
      case AppRoutes.captainHome:
        return AppRoutes.captainShellDashboard;
      case AppRoutes.captainScheduled:
        return AppRoutes.captainShellTrips;
      case AppRoutes.captainProfile:
        return AppRoutes.captainShellProfile;
      default:
        return null;
    }
  }
}

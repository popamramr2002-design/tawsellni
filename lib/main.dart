import 'dart:async';

import 'package:intl/date_symbol_data_local.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/app_config.dart';
import 'core/config/environment.dart';
import 'core/config/feature_flags.dart';
import 'core/config/roles_offered.dart';
import 'core/config/project_config_store.dart';
import 'core/deeplink/deep_link_handler.dart';
import 'core/deeplink/deep_link_provider.dart';
import 'core/di/app_generation.dart';
import 'core/l10n/app_localizations.dart';
import 'core/l10n/locale_controller.dart';
import 'features/auth/data/guest_preference.dart';
import 'features/auth/domain/entities/app_user.dart';
import 'features/auth/presentation/providers/auth_controller.dart';
import 'core/observability/app_logger.dart';
import 'core/settings/service_fees.dart';
import 'core/observability/error_boundary.dart';
import 'core/observability/sentry_config.dart';
import 'core/router/app_router.dart';
import 'core/widgets/content_frame.dart';
import 'core/services/notification_service.dart';
import 'core/services/payment_preference.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'core/theme/theme_settings.dart';
import 'core/theme/theme_tokens.dart';
import 'core/settings/drawer_fold.dart';
import 'core/theme/theme_providers.dart';
import 'core/theme/tier_palette.dart';
import 'features/market/data/market_zones.dart';
import 'features/rides/data/ride_zone_settings.dart';
import 'features/rider_orders/data/booking_rules.dart';
import 'features/rider_orders/data/negotiation_settings.dart';
import 'features/rider_orders/data/platform_services.dart';
import 'features/rider_orders/data/service_art_settings.dart';
import 'features/rider_orders/data/service_fares.dart';
import 'features/rider_orders/data/vehicle_details.dart';
import 'features/rider_orders/data/vehicle_options.dart';
import 'features/rider_orders/domain/entities/service_art_catalog.dart';
import 'features/shipping/data/shipment_addons_settings.dart';
import 'features/support/presentation/notification_center.dart';
import 'core/debug/unknown_values_banner.dart';
import 'core/format/numbers.dart';
import 'features/order_call/presentation/incoming_call_host.dart';


/// One boot step with a floor under it.
///
/// Nothing paints until every await in [main] returns, so a step that never
/// answers leaves the user looking at the shell's "taking longer" notice and a
/// reload button - a blank app. Each step gets its own limit and says which one
/// it was, because "the app was slow" is not actionable and "theme settings did
/// not answer in 4s" is.
///
/// A step that answers in time takes exactly the path it took before: same
/// value, same order, same side effects. Only a step that never answers at all
/// changes what happens, and then it changes it to the value the app already
/// ships with. A step that throws is not caught here: that was a real error
/// before this existed and it stays one.
Future<T?> _bootStep<T>(
  String name,
  Future<T> Function() run, {
  Duration limit = const Duration(seconds: 6),
}) async {
  final Stopwatch watch = Stopwatch()..start();
  try {
    final T value = await run().timeout(limit);
    if (watch.elapsedMilliseconds >= limit.inMilliseconds ~/ 2) {
      AppLogger.instance.warning(
        'boot_step_slow',
        data: <String, Object?>{'step': name, 'ms': watch.elapsedMilliseconds},
      );
    }
    return value;
  } on TimeoutException {
    AppLogger.instance.warning(
      'boot_step_timeout',
      data: <String, Object?>{'step': name, 'limit_ms': limit.inMilliseconds},
    );
    return null;
  }
}

Future<void> main() async {
  // `--dart-define=ENV=staging|production`; demo is the default.
  await runZonedGuarded(() async {
    EnvironmentConfig.initialize();
  WidgetsFlutterBinding.ensureInitialized();
  // A build crash shows an Arabic fallback instead of the grey/blank box, and
  // the error is logged with PII scrubbed. No DSN yet, so the transport is a
  // no-op (DEBT-037).
  // Falls back to the no-op transport, which is what a build without a DSN
  // already gets.
  final SentryTransport transport =
      await _bootStep('sentry', initSentry, limit: const Duration(seconds: 4)) ??
          const NoopSentryTransport();
  AppErrorBoundary.install(transport: transport);
  AppLogger.instance.info(
    'app_boot',
    data: <String, Object?>{'demo': AppConfig.demoMode},
  );
  // Orientation locking is a mobile-only concern: the web engine never answers
  // it.
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations(
      <DeviceOrientation>[DeviceOrientation.portraitUp],
    );
  }
  // Language, appearance and the preferred payment method are device-local and
  // default to Arabic / light / cash.
  // Device-local; a timeout leaves the in-memory defaults (Arabic, light,
  // cash) that these classes already start from.
  await _bootStep('locale_preference', LocalePreference.load, limit: const Duration(seconds: 3));
  await _bootStep('guest_preference', GuestPreference.load, limit: const Duration(seconds: 3));
  await _bootStep('appearance_preference', AppearancePreference.load, limit: const Duration(seconds: 3));
  await _bootStep('text_scale_preference', TextScalePreference.load, limit: const Duration(seconds: 3));
  // Which drawer groups are open. Read here, with the other preferences, so the
  // drawer's first frame is the state she left it in.
  await _bootStep('drawer_fold', DrawerFold.load, limit: const Duration(seconds: 3));
  await _bootStep('payment_preference', PaymentPreference.load, limit: const Duration(seconds: 3));

  // A project linked from the in-app `/connect` screen wins over --dart-define.
  // A timeout means no stored project, so the build's own --dart-define config
  // is used - the same answer as a device that never linked one.
  final ProjectConfig? stored = await _bootStep<ProjectConfig?>(
    'project_config',
    () => const ProjectConfigStore().read(),
    limit: const Duration(seconds: 4),
  );
  if (stored != null) {
    AppConfig.applyRuntime(url: stored.url, anonKey: stored.anonKey);
  }

  if (AppConfig.hasSupabase) {
    try {
      await _bootStep('supabase_init', () => Supabase.initialize(
        url: AppConfig.supabaseUrl,
        publishableKey: AppConfig.supabaseAnonKey,
        // On the web the app shares an origin with the admin panel, and both
        // Supabase clients default to `sb-<project-ref>-auth-token`. Signing in
        // here as a driver would then overwrite the panel's session, so the web
        // build keeps its own key. Mobile is untouched: a phone has its own
        // storage and the default key is fine there.
        authOptions: kIsWeb
            ? FlutterAuthClientOptions(
                localStorage: SharedPreferencesLocalStorage(
                  persistSessionKey: 'amhom-app-auth',
                ),
              )
            : const FlutterAuthClientOptions(),
      ), limit: const Duration(seconds: 12));
    } catch (error) {
      // A stored project that no longer answers must not brick the boot: fall
      // back to demo mode and let the user re-link from `/connect`.
      AppConfig.clearRuntime();
      AppLogger.instance.error('Supabase init failed', error: error);
    }
  }

  // The tab/vehicle hierarchy comes from the file the admin dashboard imports,
  // so both sides use the same keys; missing artwork falls back to the built-in
  // palette and vector illustrations.
  await _bootStep('service_art', ServiceArtCatalog.load);
  // Every step below reads one published setting and waits on the network.
  // None of them reads another's answer, so awaiting them one after another
  // spent a full round trip per setting before the first frame could be built:
  // measured on a phone profile (Fast 3G, 150ms round trip, 4x CPU throttle)
  // the serial chain was 18 requests over 10.3s. Started together they finish
  // in about the time of the slowest one.
  //
  // Same reads, same per-step limit, same fallback: a setting that does not
  // answer still leaves exactly what it left before. The only thing that
  // changes is that they overlap.
  // Remote switches (e.g. `use_new_shells`); defaults keep the current UI.
  // Every flag keeps the local default it ships with, so a timeout leaves the
  // UI on the values the build was tested with.
  final Future<bool?> themeRead =
      _bootStep('theme_settings', ThemeSettings.applyRemote);
  // `intl`'s date symbols, before any screen asks for a month name. Without
  // this the data arrives only when the localization delegate finishes loading,
  // and a date that renders a frame earlier throws instead of printing.
  // Falls back to `intl`'s own default symbols rather than to nothing.
  await Future.wait(<Future<void>>[
    _bootStep('feature_flags', FeatureFlags.applyRemote),
    // Which roles the picker offers, as the operator set them in the panel.
    _bootStep('roles_offered', RolesOffered.applyRemote),
    themeRead,
    _bootStep('theme_fonts', ThemeSettings.applyRemoteFonts),
    // The numeral system the admin published: one reader for every number the
    // app prints, before the first screen is built.
    // Falls back to the numeral system the device already holds (Latin).
    _bootStep('numeral_system', Numbers.applyRemote),
    _bootStep('date_formatting_ar', () => initializeDateFormatting('ar', null),
        limit: const Duration(seconds: 4)),
    _bootStep('date_formatting_en', () => initializeDateFormatting('en_US', null),
        limit: const Duration(seconds: 4)),
    // Each of these keeps its shipped defaults when it does not answer.
    _bootStep('tier_colors', TierColorSettings.applyRemote),
    _bootStep('service_art_settings', ServiceArtSettings.applyRemote),
    _bootStep('vehicle_options', VehicleOptionsSettings.applyRemote),
    _bootStep('negotiation_settings', NegotiationSettings.applyRemote),
    _bootStep('platform_services', PlatformServicesCatalog.applyRemote),
    _bootStep('vehicle_details', VehicleDetailsSettings.applyRemote),
    _bootStep('service_fees', ServiceFees.applyRemote),
    _bootStep('service_fares', ServiceFares.applyRemote),
    _bootStep('shipment_addons', ShipmentAddOns.applyRemote),
    _bootStep('booking_rules', BookingRules.applyRemote),
    _bootStep('ride_zones', RideZoneSettings.applyRemote),
    _bootStep('market_zones', MarketZones.applyRemote),
  ]);
  // The published theme wins over the device default: adopt it before the
  // providers are created, or the device value overwrites it on the first build.
  // The read above has already finished by now, so this await costs nothing.
  final bool themeApplied = (await themeRead) ?? false;
  if (themeApplied && ThemeSettings.themeId != null) {
    await AppearancePreference.adoptRemoteTheme(ThemeSettings.themeId!);
  }

  // The person's own appearance, which beats the published default above.
  //
  // Two states, and they are not the same thing:
  //  * a choice this device made that never reached the account — a guest, or a
  //    write that failed — is pushed once now that a session may exist, so a
  //    theme picked while offline lands instead of being lost;
  //  * otherwise the account's own row is adopted, because that is what follows
  //    him to his next phone.
  //
  // This sits after the published read on purpose: it is the last word on which
  // theme the first frame paints, and it costs one request that the parallel
  // block above cannot carry because it depends on the published answer.
  if (AppearancePreference.localOnly) {
    final AppearanceSave pushed = (await _bootStep<AppearanceSave>(
          'appearance_account_push',
          () => ThemeSettings.saveToAccount(
            AppearancePreference.themeId,
            AppearancePreference.mode,
          ),
        )) ??
        AppearanceSave.unreachable;
    if (pushed == AppearanceSave.saved) {
      await AppearancePreference.markLocalOnly(false);
    }
  } else {
    final AccountAppearance? own = await _bootStep<AccountAppearance?>(
      'appearance_account',
      ThemeSettings.readOwn,
      limit: const Duration(seconds: 4),
    );
    if (own != null) {
      await AppearancePreference.markLocalOnly(false);
      await AppearancePreference.adoptRemoteTheme(own.themeId);
      await AppearancePreference.saveMode(own.mode);
    }
  }

  // Notifications are best-effort: a missing Firebase config must never block
  // startup.
  unawaited(NotificationService().initialise());

  // Request the device permissions the app needs up front, so later screens do
  // not stall on a permission dialog mid-task. Best-effort and mobile-only.
  if (!kIsWeb) {
    unawaited(_requestStartupPermissions());
  }

  // `FlutterError.onError` covers build/layout errors; this zone covers the
  // futures nobody awaited. Both reach the same scrubbed logger and reporter.
  runApp(const ProviderScope(child: TawsellniApp()));
  }, AppErrorBoundary.reportAsync);
}

/// Best-effort permission requests at startup: location and contacts. Failures
/// are ignored so a denied permission never blocks the app from booting.
Future<void> _requestStartupPermissions() async {
  try {
    final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (serviceEnabled) {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
    }
  } catch (_) {
    // Ignore: location is requested lazily by the screens that need it.
  }
  try {
    await FlutterContacts.requestPermission(readonly: true);
  } catch (_) {
    // Ignore: contacts are requested lazily by the phonebook picker.
  }
}

/// Reads the signed-in person's appearance and applies it to the running app.
///
/// Called once per sign-in, after the session exists. A failure here is not
/// worth a message to the person: the device keeps whatever it was showing, and
/// the next launch reads the row again.
Future<void> _adoptAccountAppearance(WidgetRef ref, BuildContext context) async {
  final AccountAppearance? own = await ThemeSettings.readOwn();
  if (own == null || !context.mounted) return;
  await adoptAccountAppearance(
    ref,
    own,
    platformBrightness: MediaQuery.platformBrightnessOf(context),
  );
}

class TawsellniApp extends ConsumerWidget {
  const TawsellniApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode themeMode = ref.watch(themeModeProvider);
    // Which of the four themes. The picker writes this; the admin row can publish
    // a default for a fresh install.
    final ThemeSpec themeSpec = ThemeRegistry.byId(ref.watch(themeIdProvider));
    ThemeRegistry.select(themeSpec.id);
    final double textScale = ref.watch(textScaleProvider);
    final ThemePreferences typography = ref.watch(themePreferencesProvider);
    final router = ref.watch(routerProvider);
    final Locale locale = ref.watch(localeProvider);
    // Digits are baked into strings at build time, so a toggle must rebuild the
    // whole tree — hence part of the MaterialApp key below.
    final bool arabicNumerals = ref.watch(arabicNumeralsProvider);
    // A sign-in that happens after boot has to bring the account's appearance
    // with it: the boot read ran before there was a session, so without this a
    // person who signs in on a fresh install keeps the default until he picks a
    // theme again. Only a different person triggers it, not a rebuild.
    ref.listen<AppUser?>(currentUserProvider, (AppUser? previous, AppUser? next) {
      if (next == null || next.id == previous?.id) return;
      unawaited(_adoptAccountAppearance(ref, context));
    });
    // `tawsila://ride/<id>` / `tawsila://order/<id>`; a foreign scheme never
    // reaches the router (DeepLinkHandler.parse).
    ref.listen<AsyncValue<DeepLinkTarget>>(deepLinkStreamProvider, (
      AsyncValue<DeepLinkTarget>? _,
      AsyncValue<DeepLinkTarget> next,
    ) {
      final DeepLinkTarget? target = next.value;
      if (target != null) router.go(target.route);
    });

    final GlobalKey<ScaffoldMessengerState> messengerKey = rootMessengerKey;
    return MaterialApp.router(
      // Rebuilt from scratch when a project is linked or unlinked.
      key: ValueKey<String>('${ref.watch(appGenerationProvider)}-$arabicNumerals'),
      title: 'عمهم',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      routerConfig: router,
      themeMode: themeMode,
      // Both themes come straight from the registry, so neither depends on the
      // mutable [AppColors] state that the two of them share.
      theme: AppTheme.light(
        textScale: textScale,
        fontFamily: typography.fontFamily,
        fontScale: typography.safeScale,
        tokens: themeSpec.light,
      ),
      darkTheme: AppTheme.dark(
        textScale: textScale,
        fontFamily: typography.fontFamily,
        fontScale: typography.safeScale,
        tokens: themeSpec.dark,
      ),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (BuildContext context, Widget? child) {
        // The resolved brightness is the one that is actually painted, so it is
        // the final word on the palette [AppColors] hands out (a
        // `ThemeMode.system` device can differ from the toggle). Children build
        // after this, so every screen below paints the matching tokens.
        AppColors.applyTheme(
          ThemeRegistry.tokensFor(Theme.of(context).brightness),
        );
        final MediaQueryData media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(textScale.clamp(1, 1.6)),
          ),
          // One frame for the whole app: past the max content width the content
          // is centred and the page colour fills the rest, so a laptop sees the
          // phone layout with room around it instead of 1,480px cards.
          child: ContentFrame(
            child: NotificationHost(
              messengerKey: messengerKey,
              onOpen: () => router.push(AppRoutes.notifications),
              child: Directionality(
                textDirection: AppLocalizations.directionOf(locale),
                // Debug builds put a strip above everything when the app met a
                // value it could not parse; release builds return `child` as is.
                // Above every screen: a call rings wherever the person is,
                // not only on the order they happen to have open.
                child: IncomingCallHost(
                  child: UnknownValuesBanner(child: child ?? const SizedBox.shrink()),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

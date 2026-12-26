import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../observability/app_logger.dart';
import 'app_colors.dart';
import 'theme_tokens.dart';

/// The appearance stored on a person's account: which theme, and light / dark /
/// system. One row per person in `public.user_appearance` (20270303).
@immutable
class AccountAppearance {
  const AccountAppearance({required this.themeId, required this.mode});

  final String themeId;
  final ThemeMode mode;
}

/// What a write to the account actually did.
///
/// Four answers, because the four have four different things to say to the
/// person, and one sentence for all of them is how this said «تحقق من الاتصال»
/// about a row that row level security was refusing: nothing about that tap was
/// a connection problem. [refused] means the database answered and said no;
/// [unreachable] means it never answered.
enum AppearanceSave {
  /// The row is in the account.
  saved,

  /// Nobody is signed in, so there is no row to write. The device keeps the
  /// choice; signing in is the fix, not a better signal.
  notSignedIn,

  /// The database answered and refused the write (a policy, a missing row it
  /// depends on, a value it does not accept).
  refused,

  /// The write never got an answer: offline, timeout, or a build with no
  /// backend configured.
  unreachable,
}

/// Reads the admin-managed theme row (`app_settings` where key = 'theme').
///
/// The table is readable by everyone and writable only by admins (see
/// `supabase/migrations/0012_app_settings.sql`), so the app can apply the brand
/// before sign-in. Any failure keeps the built-in defaults.
///
/// This row is the **default for everybody**, not one person's choice. A theme
/// somebody picks in the app is written to `public.user_appearance` (20270303)
/// and read back from there, because the write policy on this row refuses
/// everybody but an admin — which is why a picked theme used to stay on the
/// device it was picked on.
///
/// The row now carries `theme_id` — one of [ThemeRegistry.all] — instead of the
/// eight loose colours it used to hold. A row written before the theme system
/// has no `theme_id`, so it resolves to [ThemeRegistry.defaultId] and the app
/// keeps working; the old eight-colour editor is superseded by the picker.
/// What the last read of the published theme actually did.
///
/// The read used to fail quietly and leave the default in place, which is
/// indistinguishable from "the admin never published a theme" — that is how a
/// saved theme went missing for a day. Every outcome is recorded here so the
/// settings screen can say so out loud.
enum ThemeReadOutcome {
  /// No Supabase project configured (demo mode).
  unconfigured,

  /// The read worked and a known theme was selected.
  applied,

  /// No `theme` row at all.
  noRow,

  /// The row exists but carries no usable `theme_id`.
  noValue,

  /// `theme_id` names a theme this build does not have.
  unknownId,

  /// The request threw (network, RLS, timeout).
  error,
}

class ThemeSettings {
  const ThemeSettings._();

  /// Result of the last [applyRemote], for the screen that reports it.
  static ThemeReadOutcome lastOutcome = ThemeReadOutcome.unconfigured;
  static String? lastError;

  static const String rowKey = 'theme';

  /// Bounds for `app_settings.font_scale` (ThemeController clamps to these).
  static const double minFontScale = 0.85;
  static const double maxFontScale = 1.35;

  /// The theme id the admin published, or `null` when the row predates themes.
  static String? themeId;

  /// Typography read from the same `theme` row (columns added in migration 0023).
  /// `null` keeps the bundled defaults.
  static String? fontFamily;
  static double? fontScale;

  /// Reads `theme_id` from the row's jsonb value and selects it in the registry.
  /// Returns whether a known theme was published.
  static Future<bool> applyRemote() async {
    lastError = null;
    if (!AppConfig.hasSupabase) {
      lastOutcome = ThemeReadOutcome.unconfigured;
      return false;
    }
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      if (row == null) {
        lastOutcome = ThemeReadOutcome.noRow;
        return false;
      }
      final Object? value = row['value'];
      if (value is! Map) {
        lastOutcome = ThemeReadOutcome.noValue;
        return false;
      }
      final Object? stored = value['theme_id'];
      if (stored is! String || stored.trim().isEmpty) {
        lastOutcome = ThemeReadOutcome.noValue;
        return false;
      }
      themeId = stored.trim();
      final bool known = ThemeRegistry.select(themeId);
      lastOutcome = known ? ThemeReadOutcome.applied : ThemeReadOutcome.unknownId;
      return known;
    } catch (error) {
      // A missing table or an offline device must never block startup, but the
      // reason is kept so the settings screen can show it instead of pretending
      // the admin never chose a theme.
      lastOutcome = ThemeReadOutcome.error;
      lastError = '$error';
      return false;
    }
  }

  /// The table the person's own choice lives in (20270303).
  static const String ownTable = 'user_appearance';

  /// What the last write to the account did, for the screen that reports it.
  /// Kept beside [lastError] so a failed save can be told from a failed read.
  static String? lastSaveError;

  /// The signed-in person, or `null` for a guest and for a build with no
  /// backend. A guest has no account row to write, which is why the app keeps
  /// saying the choice stayed on the device in that case.
  static User? get _user {
    if (!AppConfig.hasSupabase) return null;
    try {
      return Supabase.instance.client.auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  /// Reads the appearance stored on the account.
  ///
  /// `null` means "this account has not chosen one", "nobody is signed in", or
  /// "the row cannot be read" (offline, or a database without 20270303). In
  /// every one of those cases the caller keeps what it already has: the
  /// published default or the device's own copy. It never throws at boot.
  static Future<AccountAppearance?> readOwn() async {
    lastError = null;
    final User? user = _user;
    if (user == null) return null;
    try {
      final Map<String, dynamic>? row = await Supabase.instance.client
          .from(ownTable)
          .select('theme_id, theme_mode')
          .eq('user_id', user.id)
          .maybeSingle();
      if (row == null) return null;
      final Object? stored = row['theme_id'];
      if (stored is! String || stored.trim().isEmpty) return null;
      final String id = stored.trim();
      // An id this build does not have is not a reason to fail a boot: the
      // registry falls back to the default, exactly as it does for the
      // published row.
      final ThemeMode mode = switch (row['theme_mode']) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      };
      return AccountAppearance(themeId: id, mode: mode);
    } catch (error) {
      lastError = '$error';
      return null;
    }
  }

  /// Writes the choice to the person's own row, and only to that row.
  ///
  /// This used to write into `app_settings`, the row the admin panel publishes,
  /// whose write policy is admin-only — so every tap by a rider or a captain
  /// was refused by row level security (42501) and the app said so. One person
  /// picking موكا must not repaint the app for everybody either, which is the
  /// second reason this is a row of its own.
  ///
  /// Returns what the account did, not just whether it worked: the caller has
  /// already applied the theme locally, and the sentence it shows depends on
  /// which of the four answers came back. [lastSaveError] carries the server's
  /// own words for the log.
  static Future<AppearanceSave> saveToAccount(String id, ThemeMode mode) async {
    lastSaveError = null;
    if (!ThemeRegistry.all.any((ThemeSpec spec) => spec.id == id)) {
      lastSaveError = 'unknown_theme_id:$id';
      return AppearanceSave.refused;
    }
    if (!AppConfig.hasSupabase) return AppearanceSave.unreachable;
    final User? user = _user;
    if (user == null) {
      // Not a failure: a guest has no row, and the screen says so in its own
      // sentence instead of blaming the connection.
      lastSaveError = 'no_session';
      return AppearanceSave.notSignedIn;
    }
    try {
      await Supabase.instance.client.from(ownTable).upsert(
        <String, dynamic>{
          'user_id': user.id,
          'theme_id': id,
          'theme_mode': switch (mode) {
            ThemeMode.dark => 'dark',
            ThemeMode.light => 'light',
            ThemeMode.system => 'system',
          },
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'user_id',
      );
      themeId = id;
      lastOutcome = ThemeReadOutcome.applied;
      return AppearanceSave.saved;
    } on PostgrestException catch (error, stack) {
      // The server answered and said no. Its code is the whole diagnosis:
      // 42501 is a policy, 23503 a row the insert depends on, 23514 a value it
      // will not take. Recorded rather than guessed at.
      lastSaveError = '${error.code} ${error.message}';
      _logSaveFailure(id, AppearanceSave.refused, error: error, stack: stack);
      return AppearanceSave.refused;
    } catch (error, stack) {
      lastSaveError = '$error';
      _logSaveFailure(id, AppearanceSave.unreachable, error: error, stack: stack);
      return AppearanceSave.unreachable;
    }
  }

  /// Records a failed write where it can be read later, with the table, the
  /// value and the server's own answer. The screen can only say one sentence;
  /// this is what tells us which sentence was true.
  static void _logSaveFailure(
    String id,
    AppearanceSave outcome, {
    required Object error,
    required StackTrace stack,
  }) {
    AppLogger.instance.error(
      'appearance_save_failed',
      data: <String, Object?>{
        'table': ownTable,
        'theme_id': id,
        'outcome': outcome.name,
        'signed_in': _user != null,
        'answer': lastSaveError,
      },
      error: error,
      stack: stack,
    );
  }

  /// Reads `font_family` / `font_scale` from the admin-managed theme row.
  /// Applied whenever Supabase is configured so the dashboard's font choice
  /// («إعدادات متقدمة») takes effect without a separate feature flag.
  static Future<void> applyRemoteFonts() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('font_family, font_scale')
          .eq('key', rowKey)
          .maybeSingle();
      if (row == null) return;
      final Object? family = row['font_family'];
      if (family is String && family.trim().isNotEmpty) fontFamily = family.trim();
      final Object? scale = row['font_scale'];
      if (scale is num) {
        fontScale = scale.toDouble().clamp(minFontScale, maxFontScale);
      }
    } catch (_) {
      // Offline or a database without 0023: keep the bundled typography.
    }
  }

  /// The eight-key view of the active palette, kept for the screens that still
  /// ask for an [AppPalette].
  static AppPalette get palette => AppColors.palette;
}

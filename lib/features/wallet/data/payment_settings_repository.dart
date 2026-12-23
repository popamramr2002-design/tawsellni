import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/utils/json_utils.dart';

/// Which payment methods the platform currently accepts, and where the answer
/// came from.
///
/// Two sources exist (see `tech_debt.md` DEBT-003):
///  * the 15 `payment_<code>` boolean columns added in 0028 — the new source;
///  * `app_settings.payments.enabled` (JSONB array) — what the shipped wallet
///    screens still read.
///
/// This repository prefers the columns and silently falls back to the JSONB
/// array when the columns do not exist yet (a database that has not run 0028).
/// Nothing consumes it in Step 4: existing payment code is untouched.
@immutable
class PaymentMethodsSnapshot {
  const PaymentMethodsSnapshot({required this.enabled, required this.source});

  /// Codes that are switched on, in catalogue order.
  final Set<String> enabled;

  /// `app_settings_columns` | `app_settings_json` | `demo`.
  final String source;

  bool isEnabled(String code) => enabled.contains(code);

  /// The fifteen codes, in the order 0028 seeds them.
  static const List<String> codes = <String>[
    'vodafone',
    'orange',
    'etisalat',
    'we',
    'instapay',
    'fawry',
    'visa',
    'mastercard',
    'meeza',
    'apple',
    'google',
    'cash',
    'wallet',
    'valu',
    'points',
  ];

  static const PaymentMethodsSnapshot all = PaymentMethodsSnapshot(
    enabled: <String>{
      'vodafone',
      'orange',
      'etisalat',
      'we',
      'instapay',
      'fawry',
      'visa',
      'mastercard',
      'meeza',
      'apple',
      'google',
      'cash',
      'wallet',
      'valu',
      'points',
    },
    source: 'demo',
  );
}

/// A five-minute snapshot cache.
///
/// The payment list changes only when an admin saves it, so re-reading it for
/// every booking form is wasteful. Keeping the cache in one small object makes
/// the TTL explicit and testable without a Supabase client.
class PaymentMethodsCache {
  PaymentMethodsCache(this._clock);

  static const Duration ttl = Duration(minutes: 5);

  final DateTime Function() _clock;
  PaymentMethodsSnapshot? _snapshot;
  DateTime? _storedAt;

  /// The cached snapshot, or `null` once it is five minutes old.
  PaymentMethodsSnapshot? read() {
    final PaymentMethodsSnapshot? snapshot = _snapshot;
    final DateTime? storedAt = _storedAt;
    if (snapshot == null || storedAt == null) return null;
    if (_clock().difference(storedAt) >= ttl) return null;
    return snapshot;
  }

  void write(PaymentMethodsSnapshot snapshot) {
    _snapshot = snapshot;
    _storedAt = _clock();
  }

  void clear() {
    _snapshot = null;
    _storedAt = null;
  }
}

/// Reads the enabled payment methods from the new columns, falling back to the
/// legacy JSONB row. Read-only by design: the dashboard owns the writes.
class PaymentSettingsRepository {
  PaymentSettingsRepository({
    required SupabaseClient? client,
    required bool demo,
    DateTime Function()? clock,
  })  : _client = client,
        _demo = demo,
        _clock = clock ?? DateTime.now {
    _cache = PaymentMethodsCache(_clock);
  }

  final SupabaseClient? _client;
  final bool _demo;
  final DateTime Function() _clock;
  late final PaymentMethodsCache _cache;

  /// Reads the snapshot, reusing one younger than [PaymentMethodsCache.ttl].
  /// Pass `forceRefresh: true` after an admin edit to skip the cache.
  Future<PaymentMethodsSnapshot> load({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final PaymentMethodsSnapshot? cached = _cache.read();
      if (cached != null) return cached;
    }

    final PaymentMethodsSnapshot snapshot = await _fetch();
    _cache.write(snapshot);
    return snapshot;
  }

  Future<PaymentMethodsSnapshot> _fetch() async {
    if (_demo || _client == null) return PaymentMethodsSnapshot.all;

    final Set<String>? fromColumns = await _readColumns();
    if (fromColumns != null) {
      return PaymentMethodsSnapshot(enabled: fromColumns, source: 'app_settings_columns');
    }

    final Set<String>? fromJson = await _readJson();
    if (fromJson != null) {
      return PaymentMethodsSnapshot(enabled: fromJson, source: 'app_settings_json');
    }

    throw const AppException(
      'تعذّر تحميل طرق الدفع المتاحة.',
      code: 'payment_settings_unavailable',
    );
  }

  /// Parses a row that carries the `payment_*` columns. `null` when the row is
  /// missing or has none of them (a database still on 0018).
  @visibleForTesting
  static Set<String>? parseColumnsRow(Map<String, dynamic> row) {
    if (row.isEmpty) return null;
    if (!PaymentMethodsSnapshot.codes.any((String code) => row.containsKey('payment_$code'))) {
      return null;
    }
    return <String>{
      for (final String code in PaymentMethodsSnapshot.codes)
        if (Json.boolean(row['payment_$code'], true)) code,
    };
  }

  /// Parses the legacy `app_settings.payments.value` object (`enabled` array).
  @visibleForTesting
  static Set<String>? parseJsonRow(Map<String, dynamic> row) {
    final Map<String, dynamic> value = Json.map(row['value']);
    final List<String> raw = Json.strings(value['enabled']);
    if (raw.isEmpty) return null;
    return raw
        .map((String code) => code.replaceAll('_cash', ''))
        .where(PaymentMethodsSnapshot.codes.contains)
        .toSet();
  }

  /// True when the error is "that column (or table) is not there", which is a
  /// database that has not run the migration, not a failure.
  static bool _missingColumn(Object error) {
    final String text = error.toString();
    return text.contains('42703') ||
        text.contains('42P01') ||
        text.contains('PGRST204') ||
        text.contains('does not exist');
  }

  /// `null` means "the columns are not there", so the caller falls back.
  Future<Set<String>?> _readColumns() async {
    try {
      final Map<String, dynamic> row = Json.map(
        await _client!
            .from('app_settings')
            .select(<String>[
              'value',
              for (final String code in PaymentMethodsSnapshot.codes) 'payment_$code',
            ].join(','))
            .eq('key', 'payments')
            .maybeSingle(),
      );
      return parseColumnsRow(row);
    } catch (error, stack) {
      // "That column is not there" is a migration state the caller falls back
      // from. Anything else is a failure, and answering `null` made "we could
      // not read" indistinguishable from "the row is missing".
      if (_missingColumn(error)) return null;
      throw AppException.from(error, stack: stack, operation: 'payment_methods_read');
    }
  }

  /// `null` means the legacy row is missing or malformed.
  Future<Set<String>?> _readJson() async {
    try {
      final Map<String, dynamic> row = Json.map(
        await _client!.from('app_settings').select('value').eq('key', 'payments').maybeSingle(),
      );
      return parseJsonRow(row);
    } catch (error, stack) {
      if (_missingColumn(error)) return null;
      throw AppException.from(error, stack: stack, operation: 'payment_methods_read');
    }
  }
}

final Provider<PaymentSettingsRepository> paymentSettingsRepositoryProvider =
    Provider<PaymentSettingsRepository>((ref) {
  return PaymentSettingsRepository(
    client: ref.watch(supabaseClientProvider),
    demo: AppConfig.demoMode,
  );
});

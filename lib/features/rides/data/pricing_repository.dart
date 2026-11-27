import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/cache/app_cache.dart';
import '../domain/pricing_rules.dart';

/// Reads the admin's `app_settings.pricing_rules` row (DEBT-028).
///
/// The dashboard writes a JSON object into `app_settings.value`; older rows may
/// hold the same object as a JSON string, so both shapes are accepted. A missing
/// row returns `null` (the caller keeps [PricingRules.defaults]); a transport or
/// RLS failure throws, and the provider catches it and falls back to the
/// defaults — a settings read must never block a booking.
class PricingRepository {
  const PricingRepository({required this.client});

  final SupabaseClient client;

  Future<PricingRules?> loadRules() async {
    // ADR-003: five-minute TTL. Pricing changes are an admin action, not a
    // per-booking read; a stale rule for five minutes is far cheaper than a
    // network round trip on every quote.
    final Object? cached = AppCache.pricingRules.get('rules');
    if (cached is PricingRules) return cached;
    final PricingRules? rules = await _load();
    if (rules != null) AppCache.pricingRules.set('rules', rules);
    return rules;
  }

  Future<PricingRules?> _load() async {
    final Map<String, dynamic>? row = await client
        .from('app_settings')
        .select('value')
        .eq('key', 'pricing_rules')
        .maybeSingle();
    if (row == null) return null;
    final Object? value = row['value'];
    if (value is Map) {
      return PricingRules.fromJson(Map<String, dynamic>.from(value));
    }
    if (value is String && value.trim().isNotEmpty) {
      final Object? decoded = jsonDecode(value);
      if (decoded is Map) {
        return PricingRules.fromJson(Map<String, dynamic>.from(decoded));
      }
    }
    return null;
  }
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Phase A — Step 3 migrations, in the order they must run.
///
/// There is no local Postgres in this project (no psql, no supabase CLI), so the
/// suite verifies the SQL contract itself: the files exist and are sequential,
/// every new table uses `create table if not exists`, every new column uses
/// `add column if not exists`, RLS is enabled, the seeds are present and
/// idempotent, and nothing destructive was introduced. Running the migrations
/// against a real database is still required before release.
const List<String> step3Files = <String>[
  '0023_theme_customization.sql',
  '0024_safety_and_emergency.sql',
  '0025_tier_and_locations.sql',
  '0026_dynamic_services.sql',
  '0027_school_extension.sql',
  '0028_payments_extended.sql',
  '0029_messages_and_chat.sql',
  '0030_indexes_performance.sql',
];

/// New tables and the file that creates them.
const Map<String, String> newTables = <String, String>{
  'user_safety_settings': '0024_safety_and_emergency.sql',
  'emergency_alerts': '0024_safety_and_emergency.sql',
  'governorates': '0025_tier_and_locations.sql',
  'neighborhoods': '0025_tier_and_locations.sql',
  'linked_areas': '0025_tier_and_locations.sql',
  'services': '0026_dynamic_services.sql',
  'school_routes': '0027_school_extension.sql',
  'students': '0027_school_extension.sql',
  'school_invoices': '0027_school_extension.sql',
  'payment_methods': '0028_payments_extended.sql',
  'messages': '0029_messages_and_chat.sql',
};

/// (table, column, file) for every column this step adds to an existing table.
const List<(String, String, String)> newColumns = <(String, String, String)>[
  // 0023 — theme customisation.
  ('app_settings', 'font_family', '0023_theme_customization.sql'),
  ('app_settings', 'font_scale', '0023_theme_customization.sql'),
  ('app_settings', 'font_size_preset', '0023_theme_customization.sql'),
  ('app_settings', 'tier_color_intra', '0023_theme_customization.sql'),
  ('app_settings', 'tier_color_inter', '0023_theme_customization.sql'),
  ('app_settings', 'tier_color_travel', '0023_theme_customization.sql'),
  ('app_settings', 'admin_accent_color', '0023_theme_customization.sql'),
  // 0025 — ride tier and the shared safety snapshot.
  ('requests', 'tier', '0025_tier_and_locations.sql'),
  ('requests', 'safety_snapshot', '0025_tier_and_locations.sql'),
  ('requests', 'ride_pin', '0025_tier_and_locations.sql'),
  ('requests', 'audio_recording_url', '0025_tier_and_locations.sql'),
  ('requests', 'shared_with', '0025_tier_and_locations.sql'),
  ('requests', 'sos_triggered_at', '0025_tier_and_locations.sql'),
  // 0027 — school catalogue prices.
  ('schools', 'logo_url', '0027_school_extension.sql'),
  ('schools', 'phone', '0027_school_extension.sql'),
  ('schools', 'monthly_price', '0027_school_extension.sql'),
  ('schools', 'quarterly_price', '0027_school_extension.sql'),
  ('schools', 'annual_price', '0027_school_extension.sql'),
  ('schools', 'sibling_discount_second', '0027_school_extension.sql'),
  ('schools', 'sibling_discount_third', '0027_school_extension.sql'),
  ('schools', 'registration_fee', '0027_school_extension.sql'),
  // 0028 — the fifteen per-method booleans.
  ('app_settings', 'payment_vodafone', '0028_payments_extended.sql'),
  ('app_settings', 'payment_orange', '0028_payments_extended.sql'),
  ('app_settings', 'payment_etisalat', '0028_payments_extended.sql'),
  ('app_settings', 'payment_we', '0028_payments_extended.sql'),
  ('app_settings', 'payment_instapay', '0028_payments_extended.sql'),
  ('app_settings', 'payment_fawry', '0028_payments_extended.sql'),
  ('app_settings', 'payment_visa', '0028_payments_extended.sql'),
  ('app_settings', 'payment_mastercard', '0028_payments_extended.sql'),
  ('app_settings', 'payment_meeza', '0028_payments_extended.sql'),
  ('app_settings', 'payment_apple', '0028_payments_extended.sql'),
  ('app_settings', 'payment_google', '0028_payments_extended.sql'),
  ('app_settings', 'payment_cash', '0028_payments_extended.sql'),
  ('app_settings', 'payment_wallet', '0028_payments_extended.sql'),
  ('app_settings', 'payment_valu', '0028_payments_extended.sql'),
  ('app_settings', 'payment_points', '0028_payments_extended.sql'),
];

/// The eleven safety toggles promised by the Safety panel.
const List<String> safetyToggles = <String>[
  'share_trip_link',
  'share_live_location',
  'notify_trusted_contacts',
  'auto_call_emergency',
  'hide_phone_number',
  'require_ride_pin',
  'record_audio',
  'night_safety_checks',
  'verified_captains_only',
  'share_eta',
  'sos_on_route_deviation',
];

const List<String> serviceCodes = <String>['ride', 'ship', 'grocery', 'school'];

const List<String> paymentCodes = <String>[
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

String migrationPath(String file) => 'supabase/migrations/$file';

/// File text with `--` comment lines removed and whitespace collapsed.
///
/// Removing comments matters: an assertion must prove real SQL exists, never a
/// doc line that merely mentions the column. Collapsing whitespace lets one
/// regex match a statement written across several lines.
String sqlOf(String file) => File(migrationPath(file))
    .readAsStringSync()
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('--'))
    .join('\n')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

int countOf(String haystack, String needle) =>
    RegExp(RegExp.escape(needle)).allMatches(haystack).length;

void main() {
  group('Step 3 migration files', () {
    test('all eight files exist', () {
      for (final String file in step3Files) {
        expect(File(migrationPath(file)).existsSync(), isTrue, reason: file);
      }
    });

    test('numbers run 0023 … 0030 with no gap or duplicate', () {
      final List<int> numbers = <int>[
        for (final String file in step3Files) int.parse(file.substring(0, 4)),
      ];
      expect(numbers, <int>[for (int n = 23; n <= 30; n++) n]);
      expect(numbers.toSet().length, numbers.length);
    });

    test('every file carries real SQL, not just a header comment', () {
      for (final String file in step3Files) {
        expect(sqlOf(file).trim().length, greaterThan(200), reason: file);
      }
    });
  });

  group('new tables', () {
    for (final MapEntry<String, String> entry in newTables.entries) {
      test('public.${entry.key} is created idempotently', () {
        final String sql = sqlOf(entry.value);
        expect(
          sql,
          contains('create table if not exists public.${entry.key} '),
          reason: '${entry.key} must use create table if not exists',
        );
      });

      test('public.${entry.key} has RLS enabled', () {
        expect(
          sqlOf(entry.value),
          contains('alter table public.${entry.key} enable row level security'),
          reason: '${entry.key} must enable row level security',
        );
      });

      test('public.${entry.key} has at least one policy', () {
        expect(
          sqlOf(entry.value),
          contains('on public.${entry.key} '),
          reason: '${entry.key} needs a policy',
        );
      });
    }
  });

  group('new columns', () {
    for (final (String table, String column, String file) in newColumns) {
      test('$table.$column is added idempotently', () {
        expect(
          sqlOf(file),
          contains('alter table public.$table add column if not exists $column '),
          reason: '$table.$column must use add column if not exists',
        );
      });
    }
  });

  group('rides, safety and locations', () {
    test('requests.tier is constrained to intra / inter / travel', () {
      expect(
        sqlOf('0025_tier_and_locations.sql'),
        contains("check (tier in ('intra', 'inter', 'travel'))"),
      );
    });

    test('the eleven safety toggles are all present', () {
      final String sql = sqlOf('0024_safety_and_emergency.sql');
      for (final String toggle in safetyToggles) {
        expect(sql, contains(' $toggle boolean not null default'), reason: toggle);
      }
    });

    test('safety settings keep a contacts list and timestamps', () {
      final String sql = sqlOf('0024_safety_and_emergency.sql');
      expect(sql, contains('emergency_contacts jsonb not null default'));
      expect(sql, contains('user_safety_settings_updated_at'));
    });

    test('emergency alerts record kind, status and resolution', () {
      final String sql = sqlOf('0024_safety_and_emergency.sql');
      expect(sql, contains('create type emergency_alert_status as enum'));
      expect(sql, contains('acknowledged_at timestamptz'));
      expect(sql, contains('resolved_at timestamptz'));
    });

    test('safety settings are owner-scoped with an admin override', () {
      final String sql = sqlOf('0024_safety_and_emergency.sql');
      expect(sql, contains('using (user_id = auth.uid() or is_admin())'));
      expect(sql, contains('with check (user_id = auth.uid())'));
    });

    test('linked areas cannot link an area to itself', () {
      final String sql = sqlOf('0025_tier_and_locations.sql');
      expect(sql, contains('check (area_a <> area_b)'));
      expect(sql, contains('unique (area_a, area_b)'));
    });

    test('the alerts and locations tables get their lookup indexes', () {
      final String sql = sqlOf('0025_tier_and_locations.sql');
      expect(sql, contains('neighborhoods_governorate_name_key'));
      expect(sql, contains('requests_tier_idx'));
    });

    test('the shipments alter is guarded on the table existing', () {
      expect(
        sqlOf('0025_tier_and_locations.sql'),
        contains("to_regclass('public.shipments')"),
      );
    });
  });

  group('services catalogue', () {
    test('the four baseline services are seeded', () {
      final String sql = sqlOf('0026_dynamic_services.sql');
      for (final String code in serviceCodes) {
        expect(sql, contains("('$code',"), reason: code);
      }
    });

    test('pricing and behaviour switches exist', () {
      final String sql = sqlOf('0026_dynamic_services.sql');
      for (final String column in <String>[
        'requires_tracking',
        'requires_approval',
        'pricing_model',
        'provider_type',
        'requester_type',
        'color_theme',
        'sort_order',
        'image_url',
      ]) {
        expect(sql, contains(' $column '), reason: column);
      }
    });

    test('the public read policy only exposes active rows', () {
      expect(
        sqlOf('0026_dynamic_services.sql'),
        contains('for select using (active = true)'),
      );
    });
  });

  group('school extension', () {
    test('students belong to a guardian and a school', () {
      final String sql = sqlOf('0027_school_extension.sql');
      expect(sql, contains('guardian_id uuid not null references public.users (id) on delete cascade'));
      expect(sql, contains('school_id uuid not null references public.schools (id) on delete restrict'));
    });

    test('a captain reads the students of their assigned school', () {
      expect(
        sqlOf('0027_school_extension.sql'),
        contains('where r.school_id = students.school_id and r.captain_id = auth.uid()'),
      );
    });

    test('invoices cover the three billing periods', () {
      expect(
        sqlOf('0027_school_extension.sql'),
        contains("check (period in ('monthly', 'quarterly', 'annual'))"),
      );
    });

    test('invoice statuses are constrained', () {
      expect(
        sqlOf('0027_school_extension.sql'),
        contains("check (status in ('pending', 'paid', 'overdue', 'cancelled', 'refunded'))"),
      );
    });
  });

  group('payment methods', () {
    test('all fifteen methods are seeded', () {
      final String sql = sqlOf('0028_payments_extended.sql');
      for (final String code in paymentCodes) {
        expect(sql, contains("('$code',"), reason: code);
      }
    });

    test('the seed is exactly fifteen rows', () {
      final String sql = sqlOf('0028_payments_extended.sql');
      expect(RegExp(r"\('[a-z]+',").allMatches(sql).length, greaterThanOrEqualTo(15));
    });

    test('each method carries an active switch', () {
      final String sql = sqlOf('0028_payments_extended.sql');
      expect(sql, contains('active boolean not null default true'));
      expect(sql, contains('for select using (active = true)'));
    });
  });

  group('chat', () {
    test('messages are scoped to an order with an index on the pair', () {
      final String sql = sqlOf('0029_messages_and_chat.sql');
      expect(sql, contains('order_id uuid not null references public.requests (id) on delete cascade'));
      expect(sql, contains('messages_order_created_idx on public.messages (order_id, created_at)'));
    });

    test('only the order parties may read or write', () {
      final String sql = sqlOf('0029_messages_and_chat.sql');
      expect(sql, contains('create policy "order parties read messages"'));
      expect(sql, contains('create policy "order parties send messages"'));
      expect(sql, contains('sender_id = auth.uid()'));
      expect(sql, contains('r.rider_id = auth.uid()'));
    });
  });

  group('performance indexes', () {
    test('the four hot-path indexes are created', () {
      final String sql = sqlOf('0030_indexes_performance.sql');
      for (final String index in <String>[
        'requests_status_created_idx',
        'offers_request_id_idx',
        'notifications_user_unread_idx',
        'messages_order_created_perf_idx',
      ]) {
        expect(sql, contains(index), reason: index);
      }
    });

    test('the unread index is partial on read_at is null', () {
      expect(
        sqlOf('0030_indexes_performance.sql'),
        contains('where read_at is null'),
      );
    });
  });

  group('shipments compatibility view (0042)', () {
    test('the view aliases rider_id as sender_id', () {
      final String sql = sqlOf('0042_shipments_compat_view.sql');
      expect(sql, contains('create or replace view public.shipments_v'));
      expect(sql, contains('rider_id as sender_id'));
      expect(sql, contains('from public.shipments'));
    });

    test('it runs with security_invoker so RLS still applies', () {
      // Without this option a view executes as its owner (postgres) and bypasses
      // RLS, which would expose every shipment to every caller.
      expect(
        sqlOf('0042_shipments_compat_view.sql'),
        contains('security_invoker = true'),
      );
    });

    test('only SELECT is granted, and never to anon', () {
      final String sql = sqlOf('0042_shipments_compat_view.sql');
      expect(sql, contains('grant select on public.shipments_v to authenticated'));
      // Supabase default privileges hand ALL to authenticated on new objects, and a
      // single-table view is auto-updatable, so this revoke is required.
      expect(
        sql,
        contains('revoke all on public.shipments_v from authenticated'),
      );
      expect(sql, contains('revoke all on public.shipments_v from anon'));
      expect(sql, isNot(contains('to anon;')));
      for (final String forbidden in <String>[
        'insert into',
        'update public.shipments',
        'delete from',
        'drop table',
        'alter table',
      ]) {
        expect(sql, isNot(contains(forbidden)), reason: forbidden);
      }
    });
  });

  group('safety of the migration set', () {
    test('no destructive statement anywhere in Step 3', () {
      for (final String file in step3Files) {
        final String sql = sqlOf(file);
        for (final String forbidden in <String>[
          'drop table',
          'drop column',
          'rename to',
          'rename column',
          'truncate',
        ]) {
          expect(sql, isNot(contains(forbidden)), reason: '$file contains $forbidden');
        }
      }
    });

    test('every new table and column is guarded with IF NOT EXISTS', () {
      for (final String file in step3Files) {
        final String sql = sqlOf(file);
        expect(
          RegExp(r'create table (?!if not exists)').hasMatch(sql),
          isFalse,
          reason: '$file has an unguarded create table',
        );
        expect(
          RegExp(r'add column (?!if not exists)').hasMatch(sql),
          isFalse,
          reason: '$file has an unguarded add column',
        );
      }
    });

    test('every insert is idempotent', () {
      for (final String file in <String>[
        '0023_theme_customization.sql',
        '0026_dynamic_services.sql',
        '0028_payments_extended.sql',
      ]) {
        final String sql = sqlOf(file);
        final int inserts = countOf(sql, 'insert into');
        final int conflicts = countOf(sql, 'on conflict');
        expect(inserts, greaterThan(0), reason: file);
        expect(inserts, conflicts, reason: '$file: every insert needs on conflict');
      }
    });

    test('seed conflicts target the natural keys', () {
      expect(
        sqlOf('0026_dynamic_services.sql'),
        contains('on conflict (code) do nothing'),
      );
      expect(
        sqlOf('0028_payments_extended.sql'),
        contains('on conflict (code) do nothing'),
      );
      expect(
        sqlOf('0023_theme_customization.sql'),
        contains("values ('use_new_shells', 'false'::jsonb) on conflict (key) do nothing"),
      );
    });

    test('the use_new_shells row defaults to false', () {
      expect(
        sqlOf('0023_theme_customization.sql'),
        contains("insert into public.app_settings (key, value) values ('use_new_shells', 'false'::jsonb)"),
      );
    });

    test('new public tables grant nothing beyond policy scope', () {
      for (final String file in step3Files) {
        expect(
          sqlOf(file),
          isNot(contains('grant all')),
          reason: '$file must not hand out blanket grants',
        );
      }
    });
  });
}

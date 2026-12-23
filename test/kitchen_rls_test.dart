import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The cook's scoping, asserted on the SQL itself.
///
/// There is no Postgres in this project's test environment (see
/// `migrations_test.dart` for the same constraint), so the contract is checked
/// where it is written: the policy text. Every assertion here is one that would
/// otherwise fail silently and be discovered by a cook reading another cook's
/// orders.
void main() {
  final String enumFile =
      File('supabase/migrations/20270109_kitchen_cook_role.sql').readAsStringSync();
  final String scoping =
      File('supabase/migrations/20270110_kitchen_cook_scoping.sql').readAsStringSync();
  final String dispatch =
      File('supabase/migrations/20270108_kitchen_dispatch.sql').readAsStringSync();
  final String base = File('supabase/migrations/20270107_kitchens.sql').readAsStringSync();

  group('the enum value is added the safe way', () {
    test('guarded, so a second run is a no-op', () {
      expect(enumFile, contains("alter type public.user_role add value if not exists 'cook'"));
      expect(enumFile, contains('exception when duplicate_object then null'));
    });

    test('the file that adds the value never uses it', () {
      // Postgres refuses to use a new enum value in the transaction that adds
      // it, and a migration file is one transaction. This is the test that
      // caught the first draft, which inserted a user_roles row in the same
      // file and would have failed on the real database.
      final Iterable<String> uses = enumFile
          .split('\n')
          .where((String line) => line.contains("'cook'"))
          .where((String line) => !line.trimLeft().startsWith('--'))
          .where((String line) => !line.contains('add value if not exists'));
      expect(uses, isEmpty, reason: uses.join('\n'));
    });

    test('the scoping file is the one that may name it', () {
      expect(scoping, contains("'cook'"));
    });
  });

  group('RLS is on everywhere a cook could reach', () {
    for (final String table in <String>[
      'kitchen_members',
      'kitchen_orders',
      'kitchen_dishes',
      'kitchens',
      'kitchen_pickup',
      'kitchen_applications',
    ]) {
      test(table, () {
        final String source = table == 'kitchen_members' ? scoping : base;
        expect(
          source,
          contains('alter table public.$table enable row level security'),
          reason: '$table must have RLS enabled',
        );
      });
    }
  });

  group('a cook reads her own kitchen and nothing else', () {
    test('orders are scoped by membership, not by role', () {
      expect(scoping, contains('"a cook reads her kitchen orders" on public.kitchen_orders'));
      expect(scoping, contains('is_kitchen_member(kitchen_id)'));
    });

    test('the membership check is definer and closed to anon', () {
      expect(scoping, contains('function public.is_kitchen_member(p_kitchen_id uuid)'));
      expect(scoping, contains('security definer'));
      expect(scoping, contains('revoke all on function public.is_kitchen_member(uuid) from public, anon'));
    });

    test('no direct UPDATE policy on orders: status moves through the function', () {
      final bool cookUpdate = RegExp(
        r'create policy[^;]*on public\.kitchen_orders\s+for update',
        multiLine: true,
      ).hasMatch(scoping);
      expect(cookUpdate, isFalse);
      expect(scoping, contains('function public.set_kitchen_order_status(p_order_id uuid, p_status text)'));
    });

    test('no policy hands a cook the pickup address', () {
      final Iterable<String> policies = scoping
          .split('\n')
          .where((String line) => line.contains('create policy') && line.contains('kitchen_pickup'));
      expect(policies, isEmpty);
    });

    test('no policy lets a cook rewrite the commission on her kitchen row', () {
      final Iterable<String> policies = scoping
          .split('\n')
          .where((String line) => line.contains('create policy') && line.contains('on public.kitchens'));
      expect(policies, isEmpty);
      expect(scoping, contains('function public.set_kitchen_open(p_kitchen_id uuid, p_open boolean)'));
    });
  });

  group('every definer function that touches a kitchen checks membership', () {
    for (final String name in <String>[
      'dispatch_kitchen_order',
      'set_kitchen_open',
      'set_kitchen_order_status',
    ]) {
      test(name, () {
        final int start = scoping.indexOf('function public.$name(');
        expect(start, greaterThan(-1), reason: '$name is missing');
        final String body = scoping.substring(start, scoping.indexOf(r'end $$;', start));
        expect(body, contains('is_kitchen_member'));
        expect(body, contains('is_admin()'));
      });
    }

    test('the operator copy in 20270108 still exists, so a fresh database has it once', () {
      expect(dispatch, contains('function public.dispatch_kitchen_order('));
      expect(dispatch, contains('if not is_admin() then'));
    });
  });

  group('the transition table refuses a jump', () {
    test('it names the states and the error', () {
      expect(scoping, contains("'pending' then p_status in ('accepted', 'rejected', 'cancelled')"));
      expect(scoping, contains("'on_the_way' then p_status in ('delivered')"));
      expect(scoping, contains("'invalid_transition'"));
    });

    test('nothing jumps straight to delivered except a dispatch in flight', () {
      expect(scoping, isNot(contains("'pending' then p_status in ('delivered')")));
      expect(scoping, isNot(contains("'preparing' then p_status in ('delivered')")));
    });
  });

  group('the operator is still the one who attaches an account', () {
    test('linking a cook is admin-only and matches the phone', () {
      final int start = scoping.indexOf('function public.link_kitchen_member(');
      final String body = scoping.substring(start, scoping.indexOf(r'end $$;', start));
      expect(body, contains('if not is_admin() then'));
      expect(body, contains('user_not_found'));
      expect(body, contains('insert into public.user_roles'));
    });

    test('and it is revoked from anon', () {
      expect(
        scoping,
        contains('revoke all on function public.link_kitchen_member(uuid, text, boolean) from public, anon'),
      );
    });
  });

  group('the stalled push needs no dashboard step', () {
    final String fn = File('supabase/functions/notify-dispatch-stalled/index.ts').readAsStringSync();
    final String config = File('supabase/config.toml').readAsStringSync();

    test('the trigger is created only where pg_net exists', () {
      expect(dispatch, contains("extname = 'pg_net'"));
      expect(dispatch, contains('create trigger kitchen_dispatch_alerts_push'));
      // The trigger must sit inside the guard, not before it.
      final int guard = dispatch.indexOf("extname = 'pg_net'");
      final int trigger = dispatch.indexOf('create trigger kitchen_dispatch_alerts_push');
      expect(trigger, greaterThan(guard));
    });

    test('the URL is a setting, not a literal inside the function body', () {
      expect(dispatch, contains("'kitchen_dispatch_hook_url'"));
      final int start = dispatch.indexOf('function public.kitchen_dispatch_alert_push(');
      final String body = dispatch.substring(start, dispatch.indexOf(r'end $$;', start));
      expect(body, contains("key = 'kitchen_dispatch_hook_url'"));
    });

    test('the secret comes from the locked table and travels in the header', () {
      final int start = dispatch.indexOf('function public.kitchen_dispatch_alert_push(');
      final String body = dispatch.substring(start, dispatch.indexOf(r'end $$;', start));
      expect(body, contains('from public.admin_push_secrets'));
      expect(body, contains("'x-webhook-secret', v_secret"));
      expect(body, contains('security definer'));
      // A definer function that echoes its arguments could be used to read the
      // secret; this one only ever returns the row it was given.
      expect(body, contains('return new;'));
    });

    test('and the trigger function is not callable by a client', () {
      expect(
        dispatch,
        contains('revoke all on function public.kitchen_dispatch_alert_push() from public, anon, authenticated'),
      );
    });

    test('the payload is the shape the function parses', () {
      expect(dispatch, contains("'table', 'kitchen_dispatch_alerts'"));
      expect(dispatch, contains("'record', to_jsonb(new)"));
      expect(fn, contains('event?.record'));
      expect(fn, contains("event.table !== 'kitchen_dispatch_alerts'"));
    });

    test('every field the notification prints is a column of the alert row', () {
      for (final String field in <String>['order_id', 'kitchen_id', 'minutes_waiting', 'created_at']) {
        expect(fn, contains('record.$field'), reason: '$field is read by the function');
        expect(dispatch, contains(RegExp('^\\s+$field ', multiLine: true)), reason: '$field must be a column');
      }
    });

    test('the function is deployed without a JWT, because a trigger has none', () {
      expect(config, contains('[functions.notify-dispatch-stalled]'));
      final int at = config.indexOf('[functions.notify-dispatch-stalled]');
      expect(config.substring(at, at + 120), contains('verify_jwt = false'));
    });
  });

  group('a cook may upload her own dish photos and nobody else\'s', () {
    final String photos =
        File('supabase/migrations/20270111_kitchen_cook_photos.sql').readAsStringSync();

    test('the path carries the kitchen, and the policy reads it', () {
      expect(photos, contains("(storage.foldername(name))[1] = 'kitchens'"));
      // The DB owner's file asks the definer function rather than a subquery, so
      // the policy does not depend on `kitchen_members`' own SELECT policy. The
      // call is cast to uuid because that is the only overload production has:
      // `is_kitchen_member(p_kitchen_id uuid)`, confirmed against the live
      // database's pg_proc and the two storage policies on kitchen-photos.
      expect(
        photos,
        contains('public.is_kitchen_member(((storage.foldername(name))[2])::uuid)'),
      );
    });

    test('membership is the check, not the role', () {
      // The membership query and the definer body live in 20270110, which is the
      // file that creates the table and the function; 20270111 only calls it.
      // Asserting them against the photos file failed for a reason that had
      // nothing to do with the rule.
      expect(scoping, contains('from public.kitchen_members m'));
      expect(scoping, contains('m.user_id = auth.uid()'));
      expect(scoping, contains('security definer'));
      expect(photos, contains('m.user_id = auth.uid()'));
    });

    test('it does not open the applications folder or the whole bucket', () {
      expect(photos, isNot(contains("(storage.foldername(name))[1] = 'applications'")));
      // The revoke lives in 20270110, against the uuid signature — the only one
      // production has. A revoke of a `text` overload would name a function that
      // does not exist here, and asserting it made this guard fail forever for a
      // design that was never applied.
      expect(photos, isNot(contains('is_kitchen_member(text)')));
      expect(scoping, contains('revoke all on function public.is_kitchen_member(uuid)'));
    });

    test('delete follows the same rule, so replacing a photo works', () {
      final int deletes = 'for delete'.allMatches(photos).length;
      expect(deletes, 1);
    });
  });
}

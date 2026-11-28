import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_notifications_screen.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

/// Part J (J2.3) — the captain's own notification list.
void main() {
  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    useTallCaptainScreen(tester, height: 2000);
    await tester.pumpWidget(captainDrawerApp(const CaptainNotificationsScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('lists notifications with an unread marker', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      notifications: <AppNotification>[
        AppNotification(
          id: 'n-1',
          title: 'طلب جديد قريب منك',
          body: 'المعادي ← مدينة نصر',
          createdAt: DateTime(2026, 1, 3),
        ),
        AppNotification(
          id: 'n-2',
          title: 'تقييم جديد',
          body: '٥ نجوم',
          createdAt: DateTime(2026, 1, 2),
          readAt: DateTime(2026, 1, 2),
        ),
      ],
    );
    await pump(tester, container);

    expect(find.byKey(const ValueKey<String>('captain-notification-n-1')), findsOneWidget);
    expect(find.byIcon(Icons.mark_email_unread_rounded), findsOneWidget);
    // The already-read row keeps the read icon.
    expect(find.byIcon(Icons.mark_email_read_rounded), findsOneWidget);
  });

  testWidgets('tapping a row marks it read, and an empty list says so',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      notifications: <AppNotification>[
        AppNotification(
          id: 'n-3',
          title: 'تنبيه',
          body: 'تم اعتماد وثائقك',
          createdAt: DateTime(2026, 1, 4),
        ),
      ],
    );
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('captain-notification-n-3')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mark_email_read_rounded), findsOneWidget);

    await pump(tester, captainDrawerContainer());
    expect(find.text(testL10n.t('captain_notifications_empty')), findsOneWidget);
  });
}

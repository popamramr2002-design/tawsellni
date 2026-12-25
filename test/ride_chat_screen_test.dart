import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/order_chat/data/demo_order_chat_repository.dart';
import 'package:tawsellni/features/order_chat/data/order_chat_repository.dart';
import 'package:tawsellni/features/order_chat/presentation/order_chat_screen.dart';
import 'package:tawsellni/features/order_chat/providers/order_chat_providers.dart';
import 'package:tawsellni/features/rides/presentation/ride_chat_screen.dart';

/// `/ride/chat/:id` is the order conversation, pointed at the ride.
///
/// It used to be its own screen on its own table, which is why a ride had two
/// conversations and the operator could read neither the one the app used. The
/// test that matters now is that the ride route really is the shared screen,
/// and that the shared screen behaves: the other side is named rather than left
/// as a stranger, and a message sent from it lands in the thread.
void main() {
  const String myId = 'demo-me';
  const String rideId = 'ride-1';

  Widget app(Widget home, OrderChatRepository repo) => ProviderScope(
        overrides: <Override>[
          orderChatRepositoryProvider.overrideWithValue(repo),
          orderChatMyIdProvider.overrideWithValue(myId),
        ],
        child: MaterialApp(
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: home,
        ),
      );

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(const RideChatScreen(rideId: rideId), DemoOrderChatRepository(userId: myId)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('the ride chat is the order conversation for that ride',
      (WidgetTester tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey<String>(OrderChatScreen.screenKey)), findsOneWidget);
    expect(find.textContaining('أم خالد'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a message sent from the ride chat lands in the thread',
      (WidgetTester tester) async {
    await pump(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('order-chat-input')),
      'أنا عند البوابة',
    );
    await tester.tap(find.byKey(const ValueKey<String>('order-chat-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('أنا عند البوابة'), findsOneWidget);
  });
}

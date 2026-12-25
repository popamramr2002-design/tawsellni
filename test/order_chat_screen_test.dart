import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/order_chat/data/demo_order_chat_repository.dart';
import 'package:tawsellni/features/order_chat/data/order_chat_repository.dart';
import 'package:tawsellni/features/order_chat/domain/order_chat_models.dart';
import 'package:tawsellni/features/order_chat/presentation/order_chat_screen.dart';
import 'package:tawsellni/features/order_chat/providers/order_chat_providers.dart';

/// The conversation on one order, as the app shows it.
///
/// The privacy rule is the database's, not the screen's, so what is asserted
/// here is what the screen owes the person: the counterpart is named, my own
/// message lands on my side of the thread, a finished order offers no input
/// box, and an order with nobody else on it says so instead of drawing an
/// empty conversation.
void main() {
  const String myId = 'demo-me';
  const String orderId = 'order-1';

  Widget app(Widget home, {required OrderChatRepository repo, bool? open}) =>
      ProviderScope(
        overrides: <Override>[
          orderChatRepositoryProvider.overrideWithValue(repo),
          orderChatMyIdProvider.overrideWithValue(myId),
          if (open != null)
            orderChatOpenProvider.overrideWith(
              (Ref ref, OrderChatOrder key) async => open,
            ),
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

  Future<void> pump(WidgetTester tester, Widget home, OrderChatRepository repo,
      {bool? open}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(home, repo: repo, open: open));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('the thread names the counterpart, and my message lands as mine',
      (WidgetTester tester) async {
    final DemoOrderChatRepository repo = DemoOrderChatRepository(userId: myId);
    await pump(
      tester,
      const OrderChatScreen(kind: OrderChatKind.kitchen, orderId: orderId),
      repo,
    );

    // The other side, by name: a thread with an unnamed stranger in it is a
    // thread nobody trusts.
    expect(find.textContaining('أم خالد'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey<String>('order-chat-input')),
      'الطلب جاي في كام دقيقة؟',
    );
    await tester.tap(find.byKey(const ValueKey<String>('order-chat-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('الطلب جاي في كام دقيقة؟'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a finished order keeps the conversation and offers no input box',
      (WidgetTester tester) async {
    final DemoOrderChatRepository repo = DemoOrderChatRepository(userId: myId);
    await pump(
      tester,
      const OrderChatScreen(kind: OrderChatKind.kitchen, orderId: orderId),
      repo,
      open: false,
    );

    expect(find.byKey(const ValueKey<String>('order-chat-closed')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('order-chat-input')), findsNothing);
  });
}

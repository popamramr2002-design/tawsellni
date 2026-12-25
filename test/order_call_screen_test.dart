import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/order_call/data/call_engine.dart';
import 'package:tawsellni/features/order_call/data/demo_order_call_repository.dart';
import 'package:tawsellni/features/order_call/presentation/order_call_screen.dart';
import 'package:tawsellni/features/order_call/providers/order_call_providers.dart';
import 'package:tawsellni/features/order_chat/domain/order_chat_models.dart';
import 'package:tawsellni/features/order_chat/providers/order_chat_providers.dart';

/// The call screen's promise, tested at the point that matters most: a call
/// that cannot connect must say so and offer the conversation. Silence that
/// looks like a ringing call is the failure mode this screen exists to avoid.
void main() {
  const String myId = 'demo-me';

  Widget app({String? failWith}) => ProviderScope(
        overrides: <Override>[
          orderChatMyIdProvider.overrideWithValue(myId),
          orderCallRepositoryProvider.overrideWithValue(
            DemoOrderCallRepository(userId: myId),
          ),
          callEngineFactoryProvider.overrideWithValue(
            () => DemoCallEngine(failWith: failWith),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: OrderCallScreen(
            kind: OrderChatKind.kitchen,
            orderId: 'order-1',
            peerId: 'cook-1',
            peerName: 'أم خالد',
          ),
        ),
      );

  Future<void> pump(WidgetTester tester, {String? failWith}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(failWith: failWith));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('a call that cannot connect says so and offers the conversation',
      (WidgetTester tester) async {
    await pump(tester, failWith: 'callFailureNetwork');
    // The sentence is the ARB's, not a literal in the engine: the data layer
    // returns a key and the screen resolves it.
    expect(find.text('الشبكة مش سامحة بالمكالمة دلوقتي. كمّل في المحادثة.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('order-call-to-chat')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a ringing call offers one way out and no chat button',
      (WidgetTester tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey<String>('order-call-hangup')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('order-call-to-chat')), findsNothing);
    expect(find.text('بيرن…'), findsOneWidget);
  });
}

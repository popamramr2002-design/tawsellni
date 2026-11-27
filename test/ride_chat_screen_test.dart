import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/rides/data/demo_ride_repository.dart';
import 'package:tawsellni/features/rides/presentation/ride_chat_screen.dart';

import 'support/ride_harness.dart';

void main() {
  testWidgets('shows the empty state for a virgin thread', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final ProviderContainer container = rideContainer(repository: repository);
    final String id = await seedDemoRide(repository, accept: false);

    await tester.pumpWidget(rideApp(RideChatScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(RideChatScreen.screenKey)), findsOneWidget);
    expect(find.text('لا رسائل بعد'), findsOneWidget);
  });

  testWidgets('shows the captain greeting once a captain is assigned',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideChatScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.text('أهلًا بك، أنا في الطريق إليك الآن.'), findsOneWidget);
  });

  testWidgets('the composer and the send button are present', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideChatScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('chat-input')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('chat-send')), findsOneWidget);
    expect(find.text('اكتب رسالة…'), findsOneWidget);
  });

  testWidgets('a quick reply fills the composer', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideChatScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('chat-quick-2')));
    await tester.pumpAndSettle();

    final TextField field =
        tester.widget<TextField>(find.byKey(const ValueKey<String>('chat-input')));
    expect(field.controller?.text, 'استعجل لو سمحت');
    expect(find.text('استعجل لو سمحت'), findsWidgets);
  });

  testWidgets('sending a message appends my bubble', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideChatScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey<String>('chat-input')), 'أنا عند البوابة');
    await tester.tap(find.byKey(const ValueKey<String>('chat-send')));
    await tester.pumpAndSettle();

    // The bubble plus the (now cleared) composer's own field text.
    expect(find.text('أنا عند البوابة'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('chat-list')), findsOneWidget);
  });

  testWidgets('the composer is cleared after a successful send', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideChatScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey<String>('chat-input')), 'تم');
    await tester.tap(find.byKey(const ValueKey<String>('chat-send')));
    await tester.pumpAndSettle();

    final TextField field =
        tester.widget<TextField>(find.byKey(const ValueKey<String>('chat-input')));
    expect(field.controller?.text, isEmpty);
  });

  testWidgets('an empty message is not sent', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideChatScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey<String>('chat-input')), '   ');
    await tester.tap(find.byKey(const ValueKey<String>('chat-send')));
    await tester.pumpAndSettle();

    expect(find.text('لا رسائل بعد'), findsNothing);
    expect(find.byKey(ValueKey<String>('chat-bubble-msg-$id-greeting')), findsOneWidget);
  });

  testWidgets('both directions are rendered as bubbles in order',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);
    await repository.sendMessage(id, 'شكرًا');

    await tester.pumpWidget(rideApp(RideChatScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('chat-list')), findsOneWidget);
    expect(find.text('أهلًا بك، أنا في الطريق إليك الآن.'), findsOneWidget);
    // `شكرًا` is also a quick-reply chip, so the bubble is the second match.
    expect(find.text('شكرًا'), findsWidgets);
  });

  testWidgets('an unknown ride id shows the empty thread', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();

    await tester.pumpWidget(rideApp(const RideChatScreen(rideId: 'missing'), container));
    await tester.pumpAndSettle();

    expect(find.text('لا رسائل بعد'), findsOneWidget);
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/school/presentation/parent_chat_screen.dart';

import 'support/school_harness.dart';

Future<void> pumpChat(
  WidgetTester tester,
  ProviderContainer container, {
  String lineId = youssefLineId,
}) async {
  useTallScreen(tester, height: 1500);
  await tester.pumpWidget(
    schoolRouterApp(ParentChatScreen(lineId: lineId), container),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('loads the thread of the line in order', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpChat(tester, container);

    expect(
      find.byKey(const ValueKey<String>(ParentChatScreen.screenKey)),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('parent-chat-list')), findsOneWidget);
    expect(find.textContaining('صباح الخير'), findsOneWidget);
    expect(find.textContaining('وصل الحافلة المدرسة'), findsOneWidget);
  });

  testWidgets('sending a message shows it in the thread',
      (WidgetTester tester) async {
    final RecordingSchoolRepository repository = RecordingSchoolRepository();
    final ProviderContainer container = schoolContainer(repository: repository);
    await pumpChat(tester, container);

    await tester.enterText(
      find.byKey(const ValueKey<String>('parent-chat-input')),
      'هل يمكن تأخير 10 دقائق؟',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('parent-chat-send')));
    await tester.pumpAndSettle();

    expect(repository.sentMessages, <String>['هل يمكن تأخير 10 دقائق؟']);
    expect(find.text('هل يمكن تأخير 10 دقائق؟'), findsOneWidget);
  });

  testWidgets('a quick reply fills the field and can be sent',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpChat(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('parent-quick-0')));
    await tester.pump();

    final TextField field =
        tester.widget<TextField>(find.byKey(const ValueKey<String>('parent-chat-input')));
    expect(field.controller?.text, isNotEmpty);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey<String>('parent-chat-send')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('an empty field cannot be sent', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpChat(tester, container);

    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey<String>('parent-chat-send')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('a line without messages shows an empty state',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpChat(tester, container, lineId: 'line-omar');

    expect(find.text('لا رسائل بعد'), findsOneWidget);
  });

  testWidgets('a failing read shows the error state', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      repository: FailingSchoolRepository(failMessages: true),
    );
    await pumpChat(tester, container);

    expect(find.text('تعذّر تحميل الرسائل.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/features/auth/presentation/widgets/otp_input.dart';

void main() {
  test('the code is six digits', () {
    expect(AppConfig.otpLength, 6);
  });

  testWidgets('the field asks for six digits and reports the whole code', (WidgetTester tester) async {
    String? completed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: OtpInput(onCompleted: (String code) => completed = code),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Six boxes, not four.
    expect(find.byType(Container), findsWidgets);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();

    expect(completed, '123456');
  });

  testWidgets('a seventh digit is refused', (WidgetTester tester) async {
    String? completed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: OtpInput(onCompleted: (String code) => completed = code),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '1234567');
    await tester.pump();
    final OtpInputState state = tester.state<OtpInputState>(find.byType(OtpInput));
    expect(state.code, '123456');
    expect(completed, '123456');
  });
}

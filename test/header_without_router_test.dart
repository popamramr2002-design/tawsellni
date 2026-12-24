import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/widgets/page_bar.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/navigation/widgets/service_scaffold.dart';

/// A screen's header must build without a router above it.
///
/// Every widget test in this suite pumps one screen on its own, and the header
/// asked the ambient context for a GoRouter - which asserts one exists. The
/// absence of this test is what let a bar that only works inside the app reach
/// CI and break 81 tests at once. A component that reads the ambient context
/// needs a test that runs without it.
void main() {
  testWidgets('ServiceScaffold builds with no router above it', (WidgetTester tester) async {
    // A scope, because the drawer button asks whose menu this is: the role in
    // force names it, and the account is fixed here so the question is answered
    // without the auth backend. What this test is about is still the router.
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          currentUserProvider.overrideWithValue(
            const AppUser(
              id: 'rider-test',
              phone: '201000000000',
              role: UserRole.rider,
              name: 'راكب',
              roleSelected: true,
            ),
          ),
        ],
        child: const MaterialApp(
          home: ServiceScaffold(
            serviceId: 'wallet',
            title: 'المحفظة',
            body: Text('wallet-body'),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('المحفظة'), findsOneWidget);
    // Nothing to pop, so the drawer button is the leading control.
    expect(find.byKey(const ValueKey<String>('drawer-btn-wallet')), findsOneWidget);
  });

  testWidgets('ServiceScaffold shows a back arrow when there is something to pop',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          currentUserProvider.overrideWithValue(
            const AppUser(
              id: 'rider-test',
              phone: '201000000000',
              role: UserRole.rider,
              name: 'راكب',
              roleSelected: true,
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ServiceScaffold(
                      serviceId: 'market',
                      title: 'السوق',
                      body: Text('market-body'),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('back-market')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('drawer-btn-market')), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('back-market')));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('AppPageBar builds with no router above it', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          appBar: AppPageBar(title: 'تفاصيل', showHome: false),
          body: Text('body'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('تفاصيل'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
  });
}

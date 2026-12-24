import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/presentation/widgets/ship_status_badge.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: child)),
    );

void main() {
  testWidgets('renders the Arabic label of the status', (WidgetTester tester) async {
    await tester.pumpWidget(_wrap(const ShipStatusBadge(ShipmentStatus.pending)));
    await tester.pumpAndSettle();
    expect(find.text('بانتظار الناقل'), findsOneWidget);
  });

  testWidgets('renders the delivered label', (WidgetTester tester) async {
    await tester.pumpWidget(_wrap(const ShipStatusBadge(ShipmentStatus.delivered)));
    await tester.pumpAndSettle();
    expect(find.text('تم التسليم'), findsOneWidget);
  });

  testWidgets('renders the cancelled label', (WidgetTester tester) async {
    await tester.pumpWidget(_wrap(const ShipStatusBadge(ShipmentStatus.cancelled)));
    await tester.pumpAndSettle();
    expect(find.text('ملغية'), findsOneWidget);
  });

  testWidgets('uses one stable widget key', (WidgetTester tester) async {
    await tester.pumpWidget(_wrap(const ShipStatusBadge(ShipmentStatus.inTransit)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>(ShipStatusBadge.widgetKey)), findsOneWidget);
  });

  testWidgets('exposes the status to screen readers', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(_wrap(const ShipStatusBadge(ShipmentStatus.outForDelivery)));
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel('حالة الشحنة: قربت من المستلم'),
      findsOneWidget,
    );
    // Must be released inside the test body: the tester verifies open handles
    // before tearDown callbacks run.
    handle.dispose();
  });

  testWidgets('compact mode still shows the label', (WidgetTester tester) async {
    await tester.pumpWidget(_wrap(const ShipStatusBadge(ShipmentStatus.pickedUp, compact: true)));
    await tester.pumpAndSettle();
    expect(find.text('تم استلام الشحنة'), findsOneWidget);
  });

  testWidgets('every status renders without an exception', (WidgetTester tester) async {
    for (final ShipmentStatus status in ShipmentStatus.values) {
      await tester.pumpWidget(_wrap(ShipStatusBadge(status)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(status.label), findsOneWidget);
    }
  });

  testWidgets('a parcel on the road carries its own label', (WidgetTester tester) async {
    await tester.pumpWidget(_wrap(const ShipStatusBadge(ShipmentStatus.inTransit)));
    await tester.pumpAndSettle();
    expect(find.text('في الطريق إلى المستلم'), findsOneWidget);
    expect(find.byIcon(Icons.local_shipping_rounded), findsOneWidget);
  });
}

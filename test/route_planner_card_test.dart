import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rider_orders/presentation/widgets/route_planner_card.dart';

/// The route card has to stay usable on the narrowest phones in the market
/// (320 px) and must not overflow when the rider adds several stops with long
/// Arabic addresses, so it is rendered at real device widths here.
void main() {
  Future<void> pumpCard(
    WidgetTester tester, {
    required double width,
    String? dropoff = 'شارع عبد العزيز، وسط البلد، القاهرة',
    List<GeoPoint> stops = const <GeoPoint>[],
    VoidCallback? onAddStop,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('ar', 'EG'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: RoutePlannerCard(
                pickup: 'فرع ماركت طازة — وسط البلد، القاهرة',
                dropoff: dropoff,
                stops: stops,
                onPickup: () {},
                onDropoff: () {},
                onEditStop: (_) {},
                onRemoveStop: (_) {},
                onAddStop: onAddStop ?? () {},
                onClearDropoff: () {},
                onFavourite: () {},
                favourite: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('320 px: only the launch and hand-over points are shown', (WidgetTester tester) async {
    await pumpCard(tester, width: 320);

    expect(tester.takeException(), isNull);
    expect(find.text('نقطة الانطلاق'), findsOneWidget);
    expect(find.text('نقطة التسليم'), findsOneWidget);
    expect(find.text('المحطة الثالثة'), findsNothing);
    expect(find.text('إضافة وجهة أخرى'), findsOneWidget);
  });

  testWidgets('280 px with two extra stops does not overflow', (WidgetTester tester) async {
    await pumpCard(
      tester,
      width: 280,
      stops: const <GeoPoint>[
        GeoPoint(lat: 30.0626, lng: 31.2497, address: 'العتبة، القاهرة — أمام محطة المترو'),
        GeoPoint(lat: 30.0815, lng: 31.2876, address: 'مصر الجديدة، القاهرة — شارع الحجاز'),
      ],
    );

    expect(tester.takeException(), isNull);
    expect(find.text('المحطة الثالثة'), findsOneWidget);
    expect(find.text('المحطة الرابعة'), findsOneWidget);
    expect(find.text('4 نقاط'), findsOneWidget);
  });

  testWidgets('add button stays disabled until the hand-over point exists', (WidgetTester tester) async {
    await pumpCard(tester, width: 320, dropoff: null);

    expect(tester.takeException(), isNull);
    expect(find.text('اختر نقطة التسليم'), findsOneWidget);
    expect(find.text('حدّد نقطة التسليم أولًا لتتمكن من إضافة توقفات.'), findsOneWidget);

    final OutlinedButton button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('add button asks for the next stop when a hand-over point exists', (WidgetTester tester) async {
    int taps = 0;
    await pumpCard(tester, width: 320, onAddStop: () => taps++);

    final OutlinedButton button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    expect(button.onPressed, isNotNull);
    expect(find.text('تُضاف كتوقف الثالثة في نفس الرحلة.'), findsOneWidget);

    await tester.tap(find.byType(OutlinedButton));
    await tester.pump();
    expect(taps, 1);
  });
}

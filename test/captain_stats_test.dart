import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_stats.dart';
import 'package:tawsellni/features/captain/presentation/captain_stats_screen.dart';

import 'support/captain_harness.dart';

Future<void> pumpStats(WidgetTester tester, ProviderContainer container) async {
  useTallCaptainScreen(tester);
  await tester.pumpWidget(captainRouterApp(const CaptainStatsScreen(), container));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('opens on the weekly window with the three selectors',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStats(tester, container);

    expect(find.byKey(const ValueKey<String>(CaptainStatsScreen.screenKey)), findsOneWidget);
    for (final CaptainPeriod period in CaptainPeriod.values) {
      expect(find.byKey(ValueKey<String>('stats-period-${period.name}')), findsOneWidget);
    }
    expect(find.text('اليوم'), findsOneWidget);
    expect(find.text('آخر 7 أيام'), findsOneWidget);
    expect(find.text('آخر 30 يومًا'), findsOneWidget);
  });

  testWidgets('the repository is asked for the selected window only',
      (WidgetTester tester) async {
    final RecordingCaptainRepository repository = RecordingCaptainRepository();
    final ProviderContainer container = captainContainer(captain: repository);
    await pumpStats(tester, container);

    expect(repository.periods.first, CaptainPeriod.week);

    await tester.tap(find.byKey(const ValueKey<String>('stats-period-today')));
    await tester.pump();
    await tester.pump();

    expect(repository.periods, contains(CaptainPeriod.today));
  });

  testWidgets('the month selector asks for the 30-day window',
      (WidgetTester tester) async {
    final RecordingCaptainRepository repository = RecordingCaptainRepository();
    final ProviderContainer container = captainContainer(captain: repository);
    await pumpStats(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('stats-period-month')));
    await tester.pump();
    await tester.pump();

    expect(repository.periods.last, CaptainPeriod.month);
  });

  testWidgets('net earnings are rendered from the aggregate', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStats(tester, container);

    expect(find.byKey(const ValueKey<String>('stats-net')), findsOneWidget);
    expect(find.text('صافي الأرباح'), findsOneWidget);
    expect(find.textContaining('عمولة'), findsWidgets);
  });

  testWidgets('the four metric tiles are present', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStats(tester, container);

    expect(find.byKey(const ValueKey<String>('stats-trips')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('stats-acceptance')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('stats-distance')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('stats-rating')), findsOneWidget);
  });

  testWidgets('the heatmap draws one bar per hour of the day',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStats(tester, container);

    expect(find.byKey(const ValueKey<String>('stats-hour-0')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('stats-hour-12')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('stats-hour-23')), findsOneWidget);
  });

  testWidgets('a non-empty window names its peak hour', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStats(tester, container);

    expect(find.byKey(const ValueKey<String>('stats-peak')), findsOneWidget);
    expect(find.textContaining('ذروتك حول الساعة'), findsOneWidget);
  });

  testWidgets('recent ratings are listed with their stars', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStats(tester, container);

    expect(find.text('آخر التقييمات'), findsOneWidget);
    expect(find.textContaining('وصل بسرعة'), findsOneWidget);
  });

  testWidgets('an empty aggregate shows the empty state', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      captain: RecordingCaptainRepository(
        statsOverride: const CaptainStats(period: CaptainPeriod.week),
      ),
    );
    await pumpStats(tester, container);

    expect(find.text('لا توجد بيانات في هذه الفترة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('stats-net')), findsNothing);
  });

  testWidgets('a failing aggregate shows the error and a retry', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      captain: RecordingCaptainRepository(failStats: true),
    );
    await pumpStats(tester, container);

    expect(find.textContaining('تعذّر تحميل إحصائياتك'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
  });

  group('CaptainStats model', () {
    test('net subtracts the commission and rounds to two decimals', () {
      const CaptainStats stats = CaptainStats(
        period: CaptainPeriod.week,
        trips: 3,
        gross: 300.555,
        commission: 30.055,
      );
      expect(stats.net, 270.5);
    });

    test('acceptance is exposed as a rounded percentage', () {
      const CaptainStats stats = CaptainStats(
        period: CaptainPeriod.week,
        acceptanceRate: 2 / 3,
      );
      expect(stats.acceptancePercent, 66.67);
    });

    test('average fare is zero without trips', () {
      const CaptainStats stats = CaptainStats(period: CaptainPeriod.today);
      expect(stats.averageFare, 0);
      expect(stats.isEmpty, isTrue);
    });

    test('peakHour picks the busiest bucket and ignores empty ones', () {
      final CaptainStats stats = CaptainStats(
        period: CaptainPeriod.today,
        trips: 3,
        gross: 100,
        hourlyTrips: CaptainStats.hourlyFrom(<DateTime?>[
          DateTime(2026, 11, 23, 8, 10),
          DateTime(2026, 11, 23, 8, 40),
          DateTime(2026, 11, 23, 17, 5),
        ]),
      );
      expect(stats.peakHour, 8);
      expect(stats.maxHourly, 2);
    });

    test('hourlyFrom keeps 24 buckets and skips null timestamps', () {
      final List<int> hours = CaptainStats.hourlyFrom(<DateTime?>[null, DateTime(2026, 11, 23, 23)]);
      expect(hours, hasLength(24));
      expect(hours[23], 1);
      expect(hours.reduce((int a, int b) => a + b), 1);
    });

    test('today starts at midnight; the other windows are inclusive days', () {
      final DateTime now = DateTime(2026, 11, 23, 15, 30);
      expect(CaptainPeriod.today.from(now), DateTime(2026, 11, 23));
      expect(CaptainPeriod.week.from(now), DateTime(2026, 11, 17));
      expect(CaptainPeriod.month.from(now), DateTime(2026, 10, 25));
    });
  });
}

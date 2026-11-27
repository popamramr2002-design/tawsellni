import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/rides/data/demo_ride_repository.dart';
import 'package:tawsellni/features/rides/presentation/ride_rating_screen.dart';

import 'support/ride_harness.dart';

bool _submitEnabled(WidgetTester tester) {
  final Finder button = find.byKey(const ValueKey<String>('rating-submit'));
  final PrimaryButtonProbeFinder probe = PrimaryButtonProbeFinder(button);
  return probe.enabled(tester);
}

/// Small wrapper so the assertions read as one line; reads the `PrimaryButton`
/// the rating screen renders under the `rating-submit` key.
class PrimaryButtonProbeFinder {
  const PrimaryButtonProbeFinder(this.finder);

  final Finder finder;

  bool enabled(WidgetTester tester) {
    final FilledButton button = tester.widget<FilledButton>(
      find.descendant(of: finder, matching: find.byType(FilledButton)),
    );
    return button.onPressed != null;
  }
}

void main() {
  testWidgets('renders the hero, the captain and the receipt', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(RideRatingScreen.screenKey)), findsOneWidget);
    expect(find.text('كيف كانت رحلتك؟'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('rating-receipt')), findsOneWidget);
    expect(find.text('أجرة الرحلة'), findsOneWidget);
    expect(find.text('رسوم الخدمة'), findsOneWidget);
  });

  testWidgets('the submit button is disabled until a star is picked',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(_submitEnabled(tester), isFalse);
    expect(find.text('اختر عدد النجوم أولًا'), findsOneWidget);
  });

  testWidgets('picking four stars shows its label', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('rating-star-4')));
    await tester.pumpAndSettle();

    expect(find.text('جيد جدًا'), findsOneWidget);
    expect(_submitEnabled(tester), isTrue);
  });

  testWidgets('a tip is added to the total', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    final String before = tester
        .widget<Text>(find.byKey(const ValueKey<String>('rating-total')))
        .data!;
    await tester.tap(find.byKey(const ValueKey<String>('rating-tip-10')));
    await tester.pumpAndSettle();
    final String after =
        tester.widget<Text>(find.byKey(const ValueKey<String>('rating-total'))).data!;

    expect(before, isNot(after));
  });

  testWidgets('the tip chip stays selected after picking stars',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('rating-tip-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('rating-star-5')));
    await tester.pumpAndSettle();

    final ChoiceChip chip =
        tester.widget<ChoiceChip>(find.byKey(const ValueKey<String>('rating-tip-5')));
    expect(chip.selected, isTrue);
  });

  testWidgets('tags are multi-select', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('rating-tag-نظيفة')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('rating-tag-آمن')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FilterChip>(find.byKey(const ValueKey<String>('rating-tag-نظيفة')))
          .selected,
      isTrue,
    );
    expect(
      tester.widget<FilterChip>(find.byKey(const ValueKey<String>('rating-tag-آمن'))).selected,
      isTrue,
    );
  });

  testWidgets('a tag can be deselected again', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    final Finder chip = find.byKey(const ValueKey<String>('rating-tag-سريع'));
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(tester.widget<FilterChip>(chip).selected, isFalse);
  });

  testWidgets('the comment field accepts text', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('rating-comment')),
      'رحلة مريحة',
    );
    await tester.pumpAndSettle();

    expect(find.text('رحلة مريحة'), findsOneWidget);
  });

  testWidgets('submitting stores the rating and goes home', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideRouterApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('rating-star-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('rating-submit')));
    await tester.pumpAndSettle();

    expect(repository.rideById(id)?.ratingSubmitted, isTrue);
    expect(find.text('home-marker'), findsOneWidget);
  });

  testWidgets('the receipt total equals fare plus tip plus service fee',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, complete: true);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideRatingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    // Seeded ride: fare 82 + service fee 3, no tip yet.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('rating-total'))).data,
      '85 ج',
    );
  });
}

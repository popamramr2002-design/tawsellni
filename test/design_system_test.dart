import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/format/numbers.dart';
import 'package:tawsellni/core/widgets/app_bottom_sheet.dart';
import 'package:tawsellni/core/widgets/app_card.dart';
import 'package:tawsellni/core/widgets/app_dropdown.dart';
import 'package:tawsellni/core/widgets/app_text_field.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/core/widgets/confirmation_dialog.dart';
import 'package:tawsellni/core/widgets/payment_method_row.dart';
import 'package:tawsellni/core/widgets/people_cards.dart';
import 'package:tawsellni/core/widgets/pin_display.dart';
import 'package:tawsellni/core/widgets/quantity_stepper.dart';
import 'package:tawsellni/core/widgets/rating_stars.dart';
import 'package:tawsellni/core/widgets/safety_toggle_row.dart';
import 'package:tawsellni/core/widgets/service_cards.dart';
import 'package:tawsellni/core/widgets/state_views.dart';
import 'package:tawsellni/core/widgets/tier_badge.dart';
import 'package:tawsellni/core/widgets/trip_timeline.dart';

/// Step 1 follow-up: unit/widget coverage for the new design-system pieces.
void main() {
  group('Numbers', () {
    tearDown(() => Numbers.setSystem(NumeralSystem.latin));

    test('latin is the default and the app prints 1,234.50', () {
      Numbers.setSystem(NumeralSystem.latin);
      expect(Numbers.number(1234), '1,234');
      expect(Numbers.number(1234567), '1,234,567');
      expect(Numbers.number(12.5, decimals: 1), '12.5');
      expect(Numbers.money(1500.5), '1,500.50 ج.م');
    });

    test('the same values in Arabic-Indic when the panel says arabic', () {
      Numbers.setSystem(NumeralSystem.arabic);
      expect(Numbers.number(1234), '١,٢٣٤');
      expect(Numbers.number(12.5, decimals: 1), '١٢.٥');
    });

    test('a published value can be switched back and forth', () {
      Numbers.setSystem(NumeralSystem.arabic);
      expect(Numbers.number(7), '٧');
      Numbers.setSystem(NumeralSystem.latin);
      expect(Numbers.number(7), '7');
    });

    test('input normalisation stays Latin whatever the display system is', () {
      Numbers.setSystem(NumeralSystem.arabic);
      expect(Numbers.western('١٢٣'), '123');
      expect(Numbers.normalisePhone('٠١٠١٢٣٤٥٦٧٨'), '01012345678');
    });
  });

  group('TierBadge', () {
    testWidgets('TierBadge.intra يستخدم لون intraBg', (WidgetTester tester) async {
      await tester.pumpWidget(_wrap(TierBadge.intra(animate: false)));

      final Container container = tester.widget<Container>(
        find
            .descendant(of: find.byType(TierBadge), matching: find.byType(Container))
            .first,
      );
      final BoxDecoration decoration = container.decoration! as BoxDecoration;

      expect(decoration.color, AppColors.intraBg);
      // The word is the panel's (`ride_zones.intra_label`), not the widget's.
      expect(find.text(TierLabels.intra), findsOneWidget);
    });

    testWidgets('ألوان المستويات الثلاثة ثابتة', (WidgetTester tester) async {
      expect(
        TierBadge.inter(animate: false).background,
        AppColors.interBg,
      );
      expect(
        TierBadge.travel(animate: false).background,
        AppColors.travelBg,
      );
    });
  });

  group('AppPalette legacy fallback', () {
    test('صف الثيم القديم يُكتشف', () {
      expect(AppPalette.looksLegacy(<String, dynamic>{'primary': '#12A5DC'}), isTrue);
      expect(AppPalette.looksLegacy(<String, dynamic>{'font_family': 'Cairo'}), isTrue);
      expect(AppPalette.looksLegacy(<String, dynamic>{'primary': '#1B3A5C'}), isFalse);
      expect(AppPalette.looksLegacy(<String, dynamic>{}), isFalse);
    });
  });

  group('كل widget جديد يقبل Key ويطبقه على الجذر', () {
    final Map<String, Widget Function(Key)> builders = <String, Widget Function(Key)>{
      'AppCard': (Key key) => AppCard(key: key, child: const Text('بطاقة')),
      'AppTextField': (Key key) => AppTextField(key: key, label: 'الاسم'),
      'AppDropdown': (Key key) => AppDropdown<int>(
            key: key,
            items: const <int>[1, 2],
            labelOf: (int value) => '$value',
            onChanged: (_) {},
          ),
      'PrimaryButton': (Key key) => PrimaryButton(key: key, label: 'تأكيد', onPressed: () {}),
      'SecondaryButton': (Key key) => SecondaryButton(key: key, label: 'إلغاء', onPressed: () {}),
      'GhostButton': (Key key) => GhostButton(key: key, label: 'تخطي', onPressed: () {}),
      'EmptyState': (Key key) => EmptyState(key: key, title: 'لا يوجد شيء'),
      'LoadingSkeleton': (Key key) => LoadingSkeleton(key: key),
      'ErrorState': (Key key) => ErrorState(key: key, message: 'خطأ'),
      'RetryButton': (Key key) => RetryButton(key: key, onRetry: () {}),
      'AppBottomSheet': (Key key) => AppBottomSheet(key: key, title: 'ورقة', child: const Text('محتوى')),
      'ConfirmationDialog': (Key key) => ConfirmationDialog(key: key, title: 'تأكيد', message: 'هل تريد؟'),
      'PinDisplay': (Key key) => PinDisplay(key: key, pin: '1234'),
      'RatingStars': (Key key) => RatingStars(key: key, rating: 4),
      'QuantityStepper': (Key key) => QuantityStepper(key: key, value: 2, onChanged: (_) {}),
      'PaymentMethodRow': (Key key) => PaymentMethodRow(key: key, label: 'كاش', icon: Icons.payments_rounded),
      'SafetyToggleRow': (Key key) => SafetyToggleRow(
            key: key,
            icon: Icons.shield_rounded,
            title: 'مشاركة الرحلة',
            description: 'شارك تفاصيل الرحلة',
            value: true,
            onChanged: (_) {},
          ),
      'TripTimeline': (Key key) => TripTimeline(
            key: key,
            steps: const <TripTimelineStep>[TripTimelineStep(label: 'تم القبول')],
          ),
      'TierBadge': (Key key) => TierBadge.intra(key: key, animate: false),
      'ServiceCard': (Key key) => ServiceCard(key: key, title: 'مشوار', icon: Icons.local_taxi_rounded),
      'PriceCard': (Key key) => PriceCard(key: key, label: 'الإجمالي', amount: 120),
      'CaptainDriverCard': (Key key) => CaptainDriverCard(
            key: key,
            name: 'أحمد',
            rating: 4.8,
            vehicle: 'تويوتا',
            plate: 'أ ب ج ٤٥٦',
          ),
      'ChildStatusCard': (Key key) => ChildStatusCard(
            key: key,
            childName: 'سارة',
            statusLabel: 'في الأتوبيس',
            statusColor: AppColors.success,
          ),
      'StudentRow': (Key key) => StudentRow(key: key, name: 'سارة', grade: 'الثاني'),
    };

    for (final MapEntry<String, Widget Function(Key)> entry in builders.entries) {
      testWidgets('${entry.key} يقبل Key', (WidgetTester tester) async {
        final Key key = UniqueKey();
        await tester.pumpWidget(_wrap(entry.value(key)));
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(key), findsOneWidget);
      });
    }
  });
}

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 340,
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    );

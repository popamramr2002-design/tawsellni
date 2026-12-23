import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_radius.dart';
import 'app_shadows.dart';
import 'app_spacing.dart';
import 'app_text_styles.dart';

/// The decisions the app had not written down.
///
/// Spacing, radii, shadows, type and colour already had tokens. What was missing
/// was which token belongs to which situation, so two screens could each be
/// internally consistent and still not match each other. This file states those
/// choices once, and the design system page renders them.
///
/// Everything here is a getter, never a `const`: the colours come from the
/// active palette, so a const widget cannot hold them. That is the same rule the
/// header hairline learned the hard way.
class DesignRules {
  const DesignRules._();

  // ---- layout ----

  /// The gutter every scrolling page uses, by width.
  ///
  /// 320 is the width that keeps turning up truncation, so it gets the smaller
  /// gutter and the difference is deliberate: a 320 screen has 288 usable pixels
  /// and needs them for text, while a 390 screen can afford the full 16 on each
  /// side. Below 320 the gutter does not shrink further - the content does.
  static double gutterFor(double width) {
    if (width < 340) return AppSpacing.s12;
    if (width < 380) return AppSpacing.s16;
    return AppSpacing.s20;
  }

  /// The widest the content is ever allowed to get.
  ///
  /// A PWA gets opened on a laptop, and a card 1,480px wide with its content
  /// hugging one edge reads as broken rather than as a wide layout. Past this
  /// width the app centres its content and paints the page colour around it -
  /// the same frame a phone would draw, with room around it. It is applied once,
  /// in `main.dart`, so it holds for every screen including the ones that build
  /// their own Scaffold.
  static const double maxContentWidth = 520;

  /// The widest a line of prose may get.
  ///
  /// The content frame caps the whole layout, but a paragraph inside it still
  /// runs the full width of that cap, and at desktop width a sentence wraps into
  /// two long lines with a short tail - which reads worse than either one line or
  /// two even ones. Prose is capped here and centred; cards, lists and controls
  /// are not, because they are scanned rather than read.
  static const double maxMeasure = 420;

  /// The gutter at the reference phone width (390).
  static double get pageGutter => AppSpacing.s16;

  /// Between a page's sections. Inside a section, one step down: [gapInline].
  static double get gapSection => AppSpacing.s24;

  /// Between two things in the same group: a label and its field, two chips.
  static double get gapInline => AppSpacing.s12;

  /// Between a title and what it introduces.
  static double get gapTitle => AppSpacing.s8;

  /// Padding inside a card, a sheet or a dialog.
  static EdgeInsets get cardPadding => const EdgeInsets.all(AppSpacing.s16);

  /// A list row: 16 across, 12 down. Taller than a card's padding would make it,
  /// because a row is touched rather than read.
  static EdgeInsets get rowPadding =>
      const EdgeInsets.symmetric(horizontal: AppSpacing.s16, vertical: AppSpacing.s12);

  // ---- shape, by surface ----

  /// Cards and anything that behaves like one. This is the corner [AppCard]
  /// already draws - the system describes the app, it does not restyle it.
  static BorderRadius get cardRadius => AppRadius.lgAll;

  /// Fields, chips-in-a-box, small controls.
  static BorderRadius get controlRadius => AppRadius.mdAll;

  /// Pills: filter chips, status badges, the «تغيير» style actions.
  static BorderRadius get pillRadius => AppRadius.pillAll;

  /// Dialogs sit above the page but are not a sheet.
  static BorderRadius get dialogRadius => AppRadius.xlAll;

  /// Bottom sheets and any panel attached to the bottom edge.
  static BorderRadius get sheetRadius => AppRadius.sheetTop;

  // ---- elevation, by surface ----

  /// A card resting on the page.
  static List<BoxShadow> get cardShadow => AppShadow.sm;

  /// Something the user can grab: a floating action, a pinned CTA.
  static List<BoxShadow> get floatingShadow => AppShadow.md;

  /// A sheet or a dialog, which covers content rather than sitting on it.
  static List<BoxShadow> get overlayShadow => AppShadow.overlay;

  /// A bar attached to the bottom edge, lit from below.
  static List<BoxShadow> get bottomBarShadow => AppShadow.bottomBar;

  // ---- state colours ----

  /// A disabled control is not a faded control: it keeps its shape and loses its
  /// claim on attention. One alpha for every disabled thing in the app.
  static const double disabledOpacity = 0.38;

  /// The wash behind a selected row or chip that is not the primary colour.
  static Color get selectedFill => AppColors.primarySoft;

  /// The border of anything focused. One colour, so a focused field and a
  /// focused chip cannot disagree.
  static Color get focusBorder => AppColors.primary;

  /// The border of anything in error, and the text beside it.
  static Color get errorBorder => AppColors.danger;

  /// The fill of a field at rest: lighter than the card it sits on, which is the
  /// one place the app goes *down* in contrast on purpose.
  static Color get fieldFill => AppColors.surfaceMuted;

  /// A hairline: dividers, the line under a header, the edge of a card.
  static Color get hairline => AppColors.border;

  // ---- sizes ----

  /// The primary action on a screen or at the bottom of a sheet.
  static const double controlHeightLarge = 54;

  /// A secondary action inside content.
  static const double controlHeightMedium = 46;

  /// A chip, a badge, a small inline action.
  static const double controlHeightSmall = 34;

  /// A text field.
  static const double fieldHeight = 52;

  /// Icons, in the four sizes the app actually uses.
  static const double iconInline = 16;
  static const double iconSmall = 18;
  static const double iconMedium = 20;
  static const double iconLarge = 24;
  static const double iconHero = 44;

  // ---- cards with a picture ----

  /// A card's state line goes **above** its photo, never on top of it.
  ///
  /// A badge laid over the picture hides the thing the picture is for, and a
  /// closed or unavailable card still has to show what it sells. This is a rule
  /// rather than a preference: every card with a hero image in the app follows
  /// it, and a card that puts a badge on the image is a defect.
  static bool get cardStateAboveImage => true;

  /// What a card may say about where the thing is: the area, and only the area.
  ///
  /// Never a distance in kilometres on a card that belongs to another person's
  /// door - a cook's, a captain's, a driver's. It reads as a location oracle for
  /// whoever is looking. The area is enough to decide whether a choice is
  /// nearby, and it is the only location fact a card may carry.
  static bool get cardLocationIsAreaOnly => true;

  // ---- the end of a list ----

  /// The load-more control is [AppButton] with the `neutral` tone - a real
  /// button at the end of the list, not a text link and not a hand-built
  /// `TextButton`. A link at the end of a list reads as a footnote, and a list
  /// that ends in a footnote is one people stop scrolling.
  static bool get loadMoreIsButton => true;

  /// While more is loading, the row that says so is `LoadingSkeleton` with one
  /// row - never a spinner. A spinner changes height when it resolves, and the
  /// whole list jumps under the reader's thumb. The placeholder holds the shape
  /// of the thing that replaces it, which is the same rule as the skeleton
  /// heights themselves.
  static int get loadingMoreRows => 1;

  /// The end-of-list line appears only when a page has arrived, nothing is
  /// still loading, and nothing failed.
  ///
  /// All three conditions are the same defect in different clothes: an
  /// «لا يوجد المزيد» under a skeleton is a lie, and under an error it is a
  /// worse one - it tells the reader the list is finished when the truth is that
  /// the list never arrived. A loading list is neither empty nor finished, and a
  /// failed one is not finished either.
  static bool showEndOfList({
    required bool isLoading,
    required bool hasError,
    required int itemCount,
  }) =>
      !isLoading && !hasError && itemCount > 0;

  // ---- the quiet action ----

  /// The quiet inline action: «تعديل», «عرض الكل», «إلغاء».
  ///
  /// The app has 85 `TextButton`s and no token behind any of them, which is why
  /// "quiet" looks different on six screens - one is grey, one is the brand
  /// colour, one is underlined, one is 40px tall and one is 28. This is the one
  /// they all migrate to: brand-coloured text, no fill at rest, a soft brand
  /// wash when pressed, and the same height as a small control so it lines up
  /// with a chip in the same row.
  static ButtonStyle get quietAction => TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        disabledForegroundColor: AppColors.textSecondary.withValues(alpha: disabledOpacity),
        minimumSize: const Size(0, controlHeightSmall),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
        textStyle: AppTextStyles.h4(AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: pillRadius),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );

  // ---- type, by role ----

  /// A screen's title, in the page bar.
  static TextStyle get titleStyle => AppTextStyles.h2(AppColors.textPrimary);

  /// The heading of a section inside a page.
  static TextStyle get sectionStyle => AppTextStyles.h3(AppColors.textPrimary);

  /// Body copy.
  static TextStyle get bodyStyle => AppTextStyles.body13(AppColors.textPrimary);

  /// The line under a title, and any secondary information.
  static TextStyle get captionStyle => AppTextStyles.caption11(AppColors.textSecondary);

  /// A number the screen is about: a price, a balance, a countdown.
  static TextStyle get numberStyle => AppTextStyles.h1(AppColors.textTitle);
}

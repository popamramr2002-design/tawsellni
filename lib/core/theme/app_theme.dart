import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'theme_tokens.dart';
import 'app_spacing.dart';
import 'app_text_styles.dart';

/// Central Material 3 theme. All screens read their colours, radii and text
/// styles from here, so changing a token repaints the app without touching a
/// single screen.
class AppTheme {
  const AppTheme._();

  static ThemeData light({
    double textScale = 1,
    String fontFamily = AppTextStyles.fontFamily,
    double fontScale = 1,
    ThemeTokens? tokens,
  }) {
    // The theme is built from the registry, never from [AppColors]: `MaterialApp`
    // builds `theme` and `darkTheme` in the same frame, so a shared mutable
    // source would paint both of them with whichever brightness won last.
    final ThemeTokens t = tokens ?? ThemeRegistry.active.light;
    return _build(
      brightness: Brightness.light,
      tokens: t,
      background: t.background,
      surface: t.surface,
      surfaceMuted: t.surfaceMuted,
      border: t.border,
      textPrimary: t.text,
      textSecondary: t.muted,
      textScale: textScale,
      fontFamily: fontFamily,
      fontScale: fontScale,
    );
  }

  /// User-facing dark mode (kept from the original app).
  ///
  /// The [AppColors] dark switch is **not** flipped here: `MaterialApp` builds
  /// both `theme` and `darkTheme` on every frame, so the last factory to run
  /// would win and a light theme could recolour itself dark. The switch is set
  /// from the *resolved* theme instead — see `TawsellniApp.builder`.
  static ThemeData dark({
    double textScale = 1,
    String fontFamily = AppTextStyles.fontFamily,
    double fontScale = 1,
    ThemeTokens? tokens,
  }) {
    final ThemeTokens t = tokens ?? ThemeRegistry.active.dark;
    return _build(
      brightness: Brightness.dark,
      tokens: t,
      fontFamily: fontFamily,
      fontScale: fontScale,
      background: t.background,
      surface: t.surface,
      surfaceMuted: t.surfaceMuted,
      border: t.border,
      textPrimary: t.text,
      textSecondary: t.muted,
      textScale: textScale,
      primaryColor: t.primary,
      seed: t.primary,
      accentColor: t.primary,
    );
  }

  /// Admin dashboard shell: navy surface with the blue accent, dark only.
  static ThemeData adminDark({
    double textScale = 1,
    String fontFamily = AppTextStyles.fontFamily,
    double fontScale = 1,
    ThemeTokens? tokens,
  }) =>
      _build(
        brightness: Brightness.dark,
        tokens: tokens ?? ThemeRegistry.active.dark,
        fontFamily: fontFamily,
        fontScale: fontScale,
        background: AppColors.adminBg,
        surface: AppColors.adminSurface,
        surfaceMuted: const Color(0xFF17233A),
        border: AppColors.adminBorder,
        textPrimary: AppColors.adminTextPrimary,
        textSecondary: AppColors.adminTextSecondary,
        textScale: textScale,
        primaryColor: AppColors.adminAccent,
        seed: AppColors.adminAccent,
        accentColor: AppColors.adminAccent,
      );

  static ThemeData _build({
    required Brightness brightness,
    required ThemeTokens tokens,
    required Color background,
    required Color surface,
    required Color surfaceMuted,
    required Color border,
    required Color textPrimary,
    required Color textSecondary,
    required double textScale,
    String fontFamily = AppTextStyles.fontFamily,
    double fontScale = 1,
    Color? primaryColor,
    Color? seed,
    Color? accentColor,
  }) {
    final bool isDark = brightness == Brightness.dark;
    final Color effectivePrimary = primaryColor ?? tokens.primary;
    final Color effectiveAccent = accentColor ?? tokens.primary;
    final Color effectiveSeed = seed ?? effectivePrimary;

    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: effectiveSeed,
      brightness: brightness,
      primary: effectivePrimary,
      secondary: effectiveAccent,
      error: tokens.danger,
      surface: surface,
    ).copyWith(
      surfaceContainerHighest: surfaceMuted,
      outlineVariant: border,
      onSurface: textPrimary,
    );

    // `fontFamily` comes from `app_settings.font_family` (bundled families only)
    // and `fontScale` from `app_settings.font_scale`; both are clamped by
    // ThemeController before they reach here.
    // Three text steps, not one: the title colour, body copy one step lighter,
    // and notes lighter again. `textBody` is derived in `ThemeTokens`, so every
    // theme and both brightnesses get it without eight more constants.
    final Color textBody = tokens.textBody;
    final TextTheme text = AppTextStyles.textTheme(
      title: textPrimary,
      body: textBody,
      note: textSecondary,
    ).apply(
      fontFamily: fontFamily,
      fontSizeFactor: fontScale,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      fontFamily: fontFamily,
      textTheme: text,
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: ZoomPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: textPrimary,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: text.titleLarge,
        systemOverlayStyle: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.lgAll,
          side: BorderSide(color: border, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceMuted,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16, vertical: 14),
        hintStyle: text.bodyMedium?.copyWith(color: textSecondary),
        labelStyle: text.bodyMedium?.copyWith(color: textSecondary),
        border: const OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: effectivePrimary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: tokens.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: tokens.danger, width: 1.4),
        ),
      ),
      // ── Buttons ─────────────────────────────────────────────────────────
      // Three roles, three shapes. The primary is a solid slab of the brand
      // colour with a shadow, so it reads as the one action on the screen. The
      // secondary is a pill outline, a different shape rather than the same
      // button in a paler fill, which is what "secondary" used to mean here.
      // Destructive lives in `AppButtons.danger` because a theme has no slot
      // for it and a screen must not invent one.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s24,
            vertical: AppSpacing.s16,
          ),
          backgroundColor: effectivePrimary,
          foregroundColor: tokens.onPrimary,
          disabledBackgroundColor: Color.lerp(border, surface, 0.6),
          disabledForegroundColor: textSecondary,
          textStyle: text.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
        ).copyWith(
          elevation: WidgetStateProperty.resolveWith<double>(
            (Set<WidgetState> states) => states.contains(WidgetState.pressed) ? 0 : 2,
          ),
          shadowColor: WidgetStatePropertyAll<Color>(
            tokens.shadowTint.withValues(alpha: 0.28),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s24,
            vertical: AppSpacing.s16,
          ),
          backgroundColor: effectivePrimary,
          foregroundColor: tokens.onPrimary,
          elevation: 2,
          shadowColor: tokens.shadowTint.withValues(alpha: 0.28),
          textStyle: text.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s24,
            vertical: AppSpacing.s16,
          ),
          foregroundColor: effectivePrimary,
          side: BorderSide(color: effectivePrimary.withValues(alpha: 0.45), width: 1.5),
          textStyle: text.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: effectivePrimary,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
          textStyle: text.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceMuted,
        selectedColor: effectivePrimary,
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: 6),
        labelStyle: text.labelMedium ?? const TextStyle(),
        secondaryLabelStyle: (text.labelMedium ?? const TextStyle()).copyWith(color: Colors.white),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetTop),
        showDragHandle: true,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.xlAll),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? surfaceMuted : tokens.text,
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.smAll),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: effectivePrimary,
        linearTrackColor: surfaceMuted,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 66,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: isDark ? surfaceMuted : tokens.tint,
        elevation: 0,
        labelTextStyle: WidgetStatePropertyAll<TextStyle?>(
          text.labelSmall?.copyWith(color: textSecondary, fontSize: 12),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: textSecondary,
        textColor: textPrimary,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.smAll),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll<Color>(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (Set<WidgetState> states) =>
              states.contains(WidgetState.selected) ? effectivePrimary : border,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: textPrimary,
          borderRadius: AppRadius.smAll,
          boxShadow: AppShadow.sm,
        ),
        textStyle: text.bodySmall?.copyWith(color: Colors.white),
      ),
    );
  }
}

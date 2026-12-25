import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/locale_controller.dart';
import '../theme/theme_providers.dart';

/// The dark-mode switch, wherever it is drawn.
///
/// It is one widget because the app grew four of them and only one saved the
/// answer: the switch in «حسابي», «المزيد» and «ملف الكابتن» repainted the app
/// and forgot it at the next launch. A control that looks like it worked until
/// you reopen the app is worse than one that is missing.
class DarkModeSwitch extends ConsumerWidget {
  const DarkModeSwitch({super.key, this.contentPadding, this.iconColor});

  final EdgeInsetsGeometry? contentPadding;
  final Color? iconColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode mode = ref.watch(themeModeProvider);
    final Brightness platform = MediaQuery.platformBrightnessOf(context);
    // What is painted, not what is stored: «حسب النظام» on a dark phone is dark.
    final bool isDark = switch (mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => platform == Brightness.dark,
    };
    return SwitchListTile(
      key: const ValueKey<String>('appearance-dark-mode'),
      contentPadding: contentPadding,
      value: isDark,
      secondary: Icon(Icons.dark_mode_outlined, color: iconColor),
      title: Text(context.l10n.t('settingsDarkMode')),
      onChanged: (bool value) => applyAppearanceMode(
        ref,
        value ? ThemeMode.dark : ThemeMode.light,
        platformBrightness: platform,
      ),
    );
  }
}

/// The text-size slider, wherever it is drawn.
///
/// Same reason as [DarkModeSwitch]: three screens offered it and none of them
/// saved it, so the size reset to 100% on every launch.
class TextScaleSlider extends ConsumerWidget {
  const TextScaleSlider({super.key, this.contentPadding, this.iconColor});

  final EdgeInsetsGeometry? contentPadding;
  final Color? iconColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double scale = ref.watch(textScaleProvider);
    return ListTile(
      key: const ValueKey<String>('appearance-text-scale'),
      contentPadding: contentPadding,
      leading: Icon(Icons.text_fields_rounded, color: iconColor),
      title: Text(context.l10n.t('fontSize')),
      subtitle: Text('${(scale * 100).round()}%'),
      trailing: SizedBox(
        width: 130,
        child: Slider(
          value: scale,
          min: TextScalePreference.min,
          max: TextScalePreference.max,
          divisions: 4,
          // Live while the finger moves, written when it lifts: a drag should
          // not hit storage on every frame.
          onChanged: (double value) =>
              ref.read(textScaleProvider.notifier).state = value,
          onChangeEnd: (double value) => unawaited(TextScalePreference.save(value)),
        ),
      ),
    );
  }
}

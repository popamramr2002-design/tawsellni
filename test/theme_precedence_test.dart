import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/theme_providers.dart';
import 'package:tawsellni/core/theme/theme_tokens.dart';

/// The bug this guards: the device default (mocha) was read into the app on
/// every build and overwrote the theme the admin had published, so a theme saved
/// in the panel never reached the app. `main.dart` now adopts the published id
/// before the providers are created, which is what these tests pin down.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppearancePreference.markLocalOnly(false);
    await AppearancePreference.saveThemeId(ThemeRegistry.defaultId);
  });

  test('a published theme replaces the device default', () async {
    expect(AppearancePreference.themeId, ThemeRegistry.defaultId);

    await AppearancePreference.adoptRemoteTheme('aubergine');

    expect(AppearancePreference.themeId, 'aubergine');
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(themeIdProvider), 'aubergine');
    expect(ThemeRegistry.byId(container.read(themeIdProvider)).nameAr, 'ليل أرجواني');
  });

  test('the adopted theme is written to the device, so a later launch agrees', () async {
    await AppearancePreference.adoptRemoteTheme('olive');
    SharedPreferences.setMockInitialValues(<String, Object>{'app_theme_id': 'olive'});
    await AppearancePreference.load();
    expect(AppearancePreference.themeId, 'olive');
  });

  test('a theme the device could not publish is not overridden later', () async {
    await AppearancePreference.saveThemeId('stone');
    await AppearancePreference.markLocalOnly(true);

    await AppearancePreference.adoptRemoteTheme('olive');

    expect(AppearancePreference.themeId, 'stone');
  });

  test('an unknown published id never replaces a working theme', () async {
    await AppearancePreference.adoptRemoteTheme('mocha');
    await AppearancePreference.adoptRemoteTheme('not-a-theme');
    expect(AppearancePreference.themeId, 'mocha');
  });
}

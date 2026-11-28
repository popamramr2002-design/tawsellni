import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';

/// Loads the ARB assets before the suite so [AppLocalizations.delegate] can
/// answer synchronously, exactly like `main()` after its first frame. Without
/// this, every widget test would need an extra pump for the async load.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await AppLocalizations.preload();
  await testMain();
}
